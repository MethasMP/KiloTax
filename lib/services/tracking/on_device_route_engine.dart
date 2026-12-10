import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';

import 'sensor_fusion_tracking_engine.dart';
import 'wgs84_geodesic_engine.dart';

/// Result of evaluating a raw GPS trace with [OnDeviceRouteEngine] (Prototype A).
class OnDeviceRouteResult {
  /// Total geodesic distance in kilometres along the filtered & simplified path.
  final double distanceKm;

  /// Straight-line WGS-84 geodesic distance in kilometres from start to end.
  final double straightLineKm;

  /// Google Encoded Polyline (1e5 precision) of the simplified path.
  final String polyline;

  /// Number of raw GPS fixes in the input trace.
  final int rawPointCount;

  /// Number of points retained after sensor-fusion filtering and RDP simplification.
  final int simplifiedPointCount;

  const OnDeviceRouteResult({
    required this.distanceKm,
    required this.straightLineKm,
    required this.polyline,
    required this.rawPointCount,
    required this.simplifiedPointCount,
  });
}

/// Prototype A: Zero-cost, 100% on-device route evaluation engine.
///
/// Pipeline:
/// 1. Accuracy gate (`<= 30m`) + [SensorFusionTrackingEngine] (reset per evaluation)
///    to suppress stationary multipath jitter and kinematic spikes.
/// 2. Ramer-Douglas-Peucker (`simplifyPoints`) in local flat-earth ENU meters
///    around the trace centroid to strip lateral GPS zigzag noise while preserving
///    road curves, detours, and round-trips.
/// 3. Exact WGS-84 Vincenty geodesic summation via [Wgs84GeodesicEngine] and
///    Google Encoded Polyline generation.
class OnDeviceRouteEngine {
  final SensorFusionTrackingEngine _sensorFusion = SensorFusionTrackingEngine();

  /// Evaluates a chronological [trace] of raw [Position] fixes on-device.
  OnDeviceRouteResult evaluateTrace(
    List<Position> trace, {
    double toleranceMeters = 5.0,
  }) {
    final rawCount = trace.length;
    if (rawCount == 0) {
      return const OnDeviceRouteResult(
        distanceKm: 0.0,
        straightLineKm: 0.0,
        polyline: '',
        rawPointCount: 0,
        simplifiedPointCount: 0,
      );
    }

    _sensorFusion.reset();
    final filtered = <Position>[];

    for (final fix in trace) {
      if (!fix.accuracy.isFinite ||
          fix.accuracy < 0.0 ||
          fix.accuracy > SensorFusionTrackingEngine.maxAcceptableAccuracyMeters) {
        continue;
      }

      final update = _sensorFusion.processFix(fix);
      if (update.isAnomalousJumpDiscarded) {
        continue;
      }

      if (filtered.isEmpty) {
        filtered.add(update.currentPosition);
      } else if (!update.isStationary) {
        filtered.add(update.currentPosition);
      }
    }

    if (filtered.isEmpty) {
      return OnDeviceRouteResult(
        distanceKm: 0.0,
        straightLineKm: 0.0,
        polyline: '',
        rawPointCount: rawCount,
        simplifiedPointCount: 0,
      );
    }

    final simplified = simplifyPoints(
      filtered,
      toleranceMeters: toleranceMeters,
    );

    double totalMeters = 0.0;
    for (int i = 1; i < simplified.length; i++) {
      final prev = simplified[i - 1];
      final curr = simplified[i];
      totalMeters += Wgs84GeodesicEngine.calculateDistanceMeters(
        lat1: prev.latitude,
        lon1: prev.longitude,
        lat2: curr.latitude,
        lon2: curr.longitude,
      );
    }

    final straightMeters = simplified.length >= 2
        ? Wgs84GeodesicEngine.calculateDistanceMeters(
            lat1: simplified.first.latitude,
            lon1: simplified.first.longitude,
            lat2: simplified.last.latitude,
            lon2: simplified.last.longitude,
          )
        : 0.0;

    return OnDeviceRouteResult(
      distanceKm: totalMeters / 1000.0,
      straightLineKm: straightMeters / 1000.0,
      polyline: encodePolyline(simplified),
      rawPointCount: rawCount,
      simplifiedPointCount: simplified.length,
    );
  }

  /// Simplifies [points] using Ramer-Douglas-Peucker in local ENU meters
  /// projected around the trace centroid.
  static List<Position> simplifyPoints(
    List<Position> points, {
    double toleranceMeters = 5.0,
  }) {
    final n = points.length;
    if (n <= 2 || toleranceMeters <= 0.0) {
      return List<Position>.from(points);
    }

    double sumLat = 0.0;
    double sumLon = 0.0;
    for (final p in points) {
      sumLat += p.latitude;
      sumLon += p.longitude;
    }
    final lat0 = sumLat / n;
    final lon0 = sumLon / n;

    const degToRad = math.pi / 180.0;
    final cosLat0 = math.cos(lat0 * degToRad);
    final xs = List<double>.filled(n, 0.0);
    final ys = List<double>.filled(n, 0.0);
    for (int i = 0; i < n; i++) {
      xs[i] = (points[i].longitude - lon0) *
          degToRad *
          Wgs84Constants.a *
          cosLat0;
      ys[i] = (points[i].latitude - lat0) * degToRad * Wgs84Constants.a;
    }

    final keep = List<bool>.filled(n, false);
    keep[0] = true;
    keep[n - 1] = true;

    final stack = <(int, int)>[(0, n - 1)];
    while (stack.isNotEmpty) {
      final (start, end) = stack.removeLast();
      if (end - start <= 1) continue;

      final dx = xs[end] - xs[start];
      final dy = ys[end] - ys[start];
      final lenSq = dx * dx + dy * dy;

      double maxDist = -1.0;
      int maxIdx = -1;

      for (int i = start + 1; i < end; i++) {
        final double dist;
        if (lenSq == 0.0) {
          dist = math.sqrt(
            (xs[i] - xs[start]) * (xs[i] - xs[start]) +
                (ys[i] - ys[start]) * (ys[i] - ys[start]),
          );
        } else {
          final px = xs[i] - xs[start];
          final py = ys[i] - ys[start];
          final t = ((px * dx + py * dy) / lenSq).clamp(0.0, 1.0);
          final projX = xs[start] + t * dx;
          final projY = ys[start] + t * dy;
          final ex = xs[i] - projX;
          final ey = ys[i] - projY;
          dist = math.sqrt(ex * ex + ey * ey);
        }

        if (dist > maxDist) {
          maxDist = dist;
          maxIdx = i;
        }
      }

      if (maxDist > toleranceMeters && maxIdx != -1) {
        keep[maxIdx] = true;
        stack.add((start, maxIdx));
        stack.add((maxIdx, end));
      }
    }

    return <Position>[
      for (int i = 0; i < n; i++)
        if (keep[i]) points[i],
    ];
  }

  /// Encodes [points] into a Google Encoded Polyline string (1e5 precision).
  static String encodePolyline(List<Position> points) {
    if (points.isEmpty) return '';
    final buffer = StringBuffer();
    int prevLat = 0;
    int prevLng = 0;

    for (final p in points) {
      final latE5 = (p.latitude * 1e5).round();
      final lngE5 = (p.longitude * 1e5).round();
      _writeEncodedSigned(buffer, latE5 - prevLat);
      _writeEncodedSigned(buffer, lngE5 - prevLng);
      prevLat = latE5;
      prevLng = lngE5;
    }
    return buffer.toString();
  }

  static void _writeEncodedSigned(StringBuffer buffer, int value) {
    int s = value < 0 ? ~(value << 1) : (value << 1);
    while (s >= 0x20) {
      buffer.writeCharCode((0x20 | (s & 0x1f)) + 63);
      s >>= 5;
    }
    buffer.writeCharCode(s + 63);
  }
}
