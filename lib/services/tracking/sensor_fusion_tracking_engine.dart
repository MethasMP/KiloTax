import 'package:geolocator/geolocator.dart';
import 'wgs84_geodesic_engine.dart';

export 'odometer_gap_reconciler.dart';

/// Sensor Fusion & Dead Reckoning Core Engine
///
/// Principles:
/// 1. WGS-84 Ellipsoidal Vincenty Geodesics (< 0.5mm geometric error).
/// 2. 1D Kalman Spatial Filter for satellite multipath noise suppression.
/// 3. Physical Sanity Checks: A vehicle cannot accelerate faster than gravity/engine traction allows.
/// 4. Anti-Drift Stationary Filter (ZUPT): While standing still, GPS jitter is discarded to 0.00 km.
class FilteredPositionUpdate {
  final double distanceDeltaKm;
  final double instantaneousSpeedKmh;
  final bool isStationary;
  final bool isAnomalousJumpDiscarded;
  final Position currentPosition;

  const FilteredPositionUpdate({
    required this.distanceDeltaKm,
    required this.instantaneousSpeedKmh,
    required this.isStationary,
    required this.isAnomalousJumpDiscarded,
    required this.currentPosition,
  });
}

class SensorFusionTrackingEngine {
  static const double maxPlausibleSpeedKmh =
      160.0; // Above 160 km/h is flagged/clamped for tradie vehicles
  static const double maxPlausibleAccelerationMs2 =
      7.0; // ~0-100 in 4s. Tradie utes do not exceed this.
  static const double minMovementThresholdMeters =
      3.5; // Discards satellite multipath jitter
  static const double maxAcceptableAccuracyMeters =
      30.0; // Discards degraded fixes
  static const double maxGapBeforeReanchorSeconds =
      30.0; // Large GPS gap (e.g. tunnel) triggers clean re-anchor
  static const int maxConsecutiveRejectsBeforeReanchor =
      3; // Prevents permanent deadlock after spatial jump

  final Wgs84GeodesicEngine _geodesic = Wgs84GeodesicEngine();
  Position? _lastValidPosition;
  Position? _lastRawPosition;
  DateTime? _lastTimestamp;
  DateTime? _lastKalmanTimestamp;
  DateTime? _stationarySince;
  double _lastValidSpeedKmh = 0.0;
  bool _hasKnownPreviousSpeed = false;
  int _consecutiveRejects = 0;

  void reset() {
    _geodesic.reset();
    _lastValidPosition = null;
    _lastRawPosition = null;
    _lastTimestamp = null;
    _lastKalmanTimestamp = null;
    _stationarySince = null;
    _lastValidSpeedKmh = 0.0;
    _hasKnownPreviousSpeed = false;
    _consecutiveRejects = 0;
  }

  /// Resets spatial/temporal anchor and Kalman filter state so the next valid
  /// GPS fix begins a fresh segment without triggering false jump rejections
  /// (e.g. after resuming from a manual pause).
  void resetAnchor() {
    _geodesic.reset();
    _lastValidPosition = null;
    _lastRawPosition = null;
    _lastTimestamp = null;
    _lastKalmanTimestamp = null;
    _stationarySince = null;
    _lastValidSpeedKmh = 0.0;
    _hasKnownPreviousSpeed = false;
    _consecutiveRejects = 0;
  }

  void _reanchor(Position fix, DateTime now) {
    _geodesic.reset();
    _geodesic.filterPosition(
      lat: fix.latitude,
      lon: fix.longitude,
      accuracyMeters: fix.accuracy,
      timeDeltaMilliseconds: 0,
    );
    _lastValidPosition = fix;
    _lastRawPosition = fix;
    _lastTimestamp = now;
    _lastKalmanTimestamp = now;
    _stationarySince = null;
    _hasKnownPreviousSpeed = fix.speed >= 0.0;
    _lastValidSpeedKmh = fix.speed > 0.8 ? (fix.speed * 3.6) : 0.0;
    _consecutiveRejects = 0;
  }

  /// Ingests a raw GPS fix, applies Sensor Fusion, Kalman & WGS-84 Geodesic filters,
  /// and outputs high-fidelity audited distance delta.
  FilteredPositionUpdate processFix(Position newFix, {bool allowMockLocations = false}) {
    if (newFix.isMocked && !allowMockLocations) {
      return FilteredPositionUpdate(
        distanceDeltaKm: 0.0,
        instantaneousSpeedKmh: 0.0,
        isStationary: true,
        isAnomalousJumpDiscarded: true,
        currentPosition: _lastValidPosition ?? newFix,
      );
    }

    final now = newFix.timestamp;

    if (_lastValidPosition == null || _lastTimestamp == null) {
      _reanchor(newFix, now);

      return FilteredPositionUpdate(
        distanceDeltaKm: 0.0,
        instantaneousSpeedKmh: _lastValidSpeedKmh,
        isStationary: _lastValidSpeedKmh < 3.0,
        isAnomalousJumpDiscarded: false,
        currentPosition: newFix,
      );
    }

    final rawDtMs = now.difference(_lastTimestamp!).inMilliseconds;
    // Unclamped upper bound so long tunnels / GPS gaps compute real average speed
    // instead of dividing multi-kilometre travel by a 60s ceiling.
    final rawDtSeconds = rawDtMs > 0 ? (rawDtMs / 1000.0) : 0.05;
    final dtSeconds = rawDtSeconds < 0.05 ? 0.05 : rawDtSeconds;
    final kalmanDtMs = (_lastKalmanTimestamp != null
            ? now.difference(_lastKalmanTimestamp!).inMilliseconds
            : rawDtMs)
        .clamp(50, 3600000);

    final kinematicOrigin = _lastRawPosition ?? _lastValidPosition!;
    final rawMeters = Wgs84GeodesicEngine.calculateDistanceMeters(
      lat1: kinematicOrigin.latitude,
      lon1: kinematicOrigin.longitude,
      lat2: newFix.latitude,
      lon2: newFix.longitude,
    );

    final calculatedSpeedMs = rawMeters / dtSeconds;
    final calculatedSpeedKmh = calculatedSpeedMs * 3.6;

    if (newFix.accuracy > maxAcceptableAccuracyMeters) {
      _lastValidSpeedKmh *= 0.95;
      return FilteredPositionUpdate(
        distanceDeltaKm: 0.0,
        instantaneousSpeedKmh: _lastValidSpeedKmh,
        isStationary: _lastValidSpeedKmh < 3.0,
        isAnomalousJumpDiscarded: true,
        currentPosition: _lastValidPosition!,
      );
    }

    final bool isLargeGpsGap = rawDtSeconds > maxGapBeforeReanchorSeconds;

    if (calculatedSpeedKmh > maxPlausibleSpeedKmh) {
      _consecutiveRejects++;
      if (isLargeGpsGap ||
          _consecutiveRejects >= maxConsecutiveRejectsBeforeReanchor) {
        _reanchor(newFix, now);
      }
      return FilteredPositionUpdate(
        distanceDeltaKm: 0.0,
        instantaneousSpeedKmh: _lastValidSpeedKmh,
        isStationary: false,
        isAnomalousJumpDiscarded: true,
        currentPosition: _lastValidPosition!,
      );
    }

    final prevSpeedMs = _lastValidSpeedKmh / 3.6;
    final accelerationMs2 = (calculatedSpeedMs - prevSpeedMs).abs() / dtSeconds;
    if (_hasKnownPreviousSpeed &&
        dtSeconds >= 0.5 &&
        accelerationMs2 > maxPlausibleAccelerationMs2 &&
        calculatedSpeedKmh > 25.0) {
      _consecutiveRejects++;
      if (isLargeGpsGap ||
          _consecutiveRejects >= maxConsecutiveRejectsBeforeReanchor) {
        _reanchor(newFix, now);
      }
      return FilteredPositionUpdate(
        distanceDeltaKm: 0.0,
        instantaneousSpeedKmh: _lastValidSpeedKmh,
        isStationary: false,
        isAnomalousJumpDiscarded: true,
        currentPosition: _lastValidPosition!,
      );
    }

    final bool hasValidHardwareSpeed = newFix.speed > 0.3;
    final bool hardwareReportsStationary =
        newFix.speed >= 0.0 && newFix.speed <= 0.3;
    final double effectiveSpeedKmh =
        hasValidHardwareSpeed ? (newFix.speed * 3.6) : calculatedSpeedKmh;

    final bool isStationary;
    if (hardwareReportsStationary) {
      isStationary = calculatedSpeedKmh < 1.5 || rawMeters < 5.0;
    } else if (!hasValidHardwareSpeed) {
      // Unknown hardware speed (e.g. -1.0 on iOS/Android): rely on geodesic kinematics.
      isStationary =
          calculatedSpeedKmh < 1.5 || rawMeters < minMovementThresholdMeters;
    } else {
      isStationary =
          effectiveSpeedKmh < 2.0 && rawMeters < minMovementThresholdMeters;
    }

    if (isStationary) {
      _consecutiveRejects = 0;
      if (isLargeGpsGap) {
        _reanchor(newFix, now);
        _stationarySince = now;
        _lastValidSpeedKmh = 0.0;
        _hasKnownPreviousSpeed = true;
      } else {
        _stationarySince ??= now;
        _lastTimestamp = now;
        _lastValidSpeedKmh = 0.0;
        _hasKnownPreviousSpeed = true;
      }
      return FilteredPositionUpdate(
        distanceDeltaKm: 0.0,
        instantaneousSpeedKmh: 0.0,
        isStationary: true,
        isAnomalousJumpDiscarded: false,
        currentPosition: _lastValidPosition!,
      );
    }

    // After a large GPS gap (e.g. >30s tunnel) with a plausible speed and valid
    // accuracy, reset the Kalman filter to the new fix so it does not lag
    // behind the pre-tunnel anchor, while still crediting the plausible distance.
    if (isLargeGpsGap) {
      _geodesic.reset();
      _geodesic.filterPosition(
        lat: newFix.latitude,
        lon: newFix.longitude,
        accuracyMeters: newFix.accuracy,
        timeDeltaMilliseconds: 0,
      );
      _stationarySince = null;
      _lastValidPosition = newFix;
      _lastRawPosition = newFix;
      _lastTimestamp = now;
      _lastKalmanTimestamp = now;
      _lastValidSpeedKmh = effectiveSpeedKmh;
      _hasKnownPreviousSpeed = true;
      _consecutiveRejects = 0;

      return FilteredPositionUpdate(
        distanceDeltaKm: rawMeters / 1000.0,
        instantaneousSpeedKmh: _lastValidSpeedKmh,
        isStationary: false,
        isAnomalousJumpDiscarded: false,
        currentPosition: newFix,
      );
    }

    final (filteredLat, filteredLon) = _geodesic.filterPosition(
      lat: newFix.latitude,
      lon: newFix.longitude,
      accuracyMeters: newFix.accuracy,
      timeDeltaMilliseconds: kalmanDtMs,
    );

    final filteredMeters = Wgs84GeodesicEngine.calculateDistanceMeters(
      lat1: _lastValidPosition!.latitude,
      lon1: _lastValidPosition!.longitude,
      lat2: filteredLat,
      lon2: filteredLon,
    );

    final smoothedFix = Position(
      longitude: filteredLon,
      latitude: filteredLat,
      timestamp: newFix.timestamp,
      accuracy: newFix.accuracy,
      altitude: newFix.altitude,
      altitudeAccuracy: newFix.altitudeAccuracy,
      heading: newFix.heading,
      headingAccuracy: newFix.headingAccuracy,
      speed: newFix.speed,
      speedAccuracy: newFix.speedAccuracy,
      floor: newFix.floor,
      isMocked: newFix.isMocked,
    );

    _stationarySince = null;
    _lastValidPosition = smoothedFix;
    _lastRawPosition = newFix;
    _lastTimestamp = now;
    _lastKalmanTimestamp = now;
    _lastValidSpeedKmh = effectiveSpeedKmh;
    _hasKnownPreviousSpeed = true;
    _consecutiveRejects = 0;

    final acceptedDistanceKm = filteredMeters / 1000.0;

    return FilteredPositionUpdate(
      distanceDeltaKm: acceptedDistanceKm,
      instantaneousSpeedKmh: _lastValidSpeedKmh,
      isStationary: false,
      isAnomalousJumpDiscarded: false,
      currentPosition: smoothedFix,
    );
  }
}
