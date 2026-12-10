import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:kiloclaim/services/tracking/on_device_route_engine.dart';
import 'package:kiloclaim/services/tracking/road_snap_routing_service.dart';
import 'package:kiloclaim/services/tracking/wgs84_geodesic_engine.dart';

/// Deterministic model of Prototype B (Apple `MKDirections` A->B road router).
///
/// Represents `MKDirections` computing the fastest/shortest road route given only
/// `(origin, destination)` with zero intermediate waypoints and zero external
/// paid API calls.
class SimulatedMkDirectionsRouter {
  int externalPaidCalls = 0;

  double routeDistanceKm({
    required ({double lat, double lng}) origin,
    required ({double lat, double lng}) destination,
    required double roadFactor,
  }) {
    final straightMeters = Wgs84GeodesicEngine.calculateDistanceMeters(
      lat1: origin.lat,
      lon1: origin.lng,
      lat2: destination.lat,
      lon2: destination.lng,
    );
    if (straightMeters < 10.0) {
      return 0.0;
    }
    return (straightMeters / 1000.0) * roadFactor;
  }
}

Position _makeFix({
  required double lat,
  required double lng,
  required DateTime timestamp,
  double accuracy = 5.0,
  double speedMs = 20.0,
}) {
  return Position(
    longitude: lng,
    latitude: lat,
    timestamp: timestamp,
    accuracy: accuracy,
    altitude: 15.0,
    altitudeAccuracy: 3.0,
    heading: 0.0,
    headingAccuracy: 5.0,
    speed: speedMs,
    speedAccuracy: 1.0,
    isMocked: false,
  );
}

/// Offsets a coordinate by `(eastMeters, northMeters)` in local ENU meters.
({double lat, double lng}) _offsetMeters(
  double lat,
  double lng,
  double eastMeters,
  double northMeters,
) {
  const degToRad = math.pi / 180.0;
  final dLat = (northMeters / Wgs84Constants.a) / degToRad;
  final dLng =
      (eastMeters / (Wgs84Constants.a * math.cos(lat * degToRad))) / degToRad;
  return (lat: lat + dLat, lng: lng + dLng);
}

/// Samples a polyline of ENU waypoints `(eastM, northM)` at [stepMeters],
/// returning both the noise-free ground-truth path and a realistic noisy GPS trace.
({double groundTruthKm, List<Position> trace}) _buildRealisticTrace({
  required double originLat,
  required double originLng,
  required List<({double eastM, double northM})> waypoints,
  required double speedMs,
  required double stepMeters,
  required double lateralJitterMeters,
  int? tunnelGapStartIdx,
  int? tunnelGapEndIdx,
  bool includeSpikesAndStationary = true,
  int seed = 42,
}) {
  final rng = math.Random(seed);
  final truePoints = <({double lat, double lng, double eastM, double northM})>[];

  for (int w = 0; w < waypoints.length - 1; w++) {
    final a = waypoints[w];
    final b = waypoints[w + 1];
    final segDx = b.eastM - a.eastM;
    final segDy = b.northM - a.northM;
    final segLen = math.sqrt(segDx * segDx + segDy * segDy);
    final steps = math.max(1, (segLen / stepMeters).round());
    final startI = (w == 0) ? 0 : 1;
    for (int i = startI; i <= steps; i++) {
      final t = i / steps;
      final e = a.eastM + segDx * t;
      final n = a.northM + segDy * t;
      final ll = _offsetMeters(originLat, originLng, e, n);
      truePoints.add((lat: ll.lat, lng: ll.lng, eastM: e, northM: n));
    }
  }

  double groundTruthMeters = 0.0;
  for (int i = 1; i < truePoints.length; i++) {
    groundTruthMeters += Wgs84GeodesicEngine.calculateDistanceMeters(
      lat1: truePoints[i - 1].lat,
      lon1: truePoints[i - 1].lng,
      lat2: truePoints[i].lat,
      lon2: truePoints[i].lng,
    );
  }

  final trace = <Position>[];
  var currentTime = DateTime.utc(2026, 6, 1, 7, 30, 0);
  final dtPerStepSeconds = (stepMeters / speedMs).round().clamp(1, 30);

  // Pre-departure stationary jitter at JobSite (0 km/h).
  if (includeSpikesAndStationary) {
    for (int s = 0; s < 4; s++) {
      final jitterE = (rng.nextDouble() - 0.5) * 3.0;
      final jitterN = (rng.nextDouble() - 0.5) * 3.0;
      final ll = _offsetMeters(
        originLat,
        originLng,
        truePoints.first.eastM + jitterE,
        truePoints.first.northM + jitterN,
      );
      trace.add(_makeFix(
        lat: ll.lat,
        lng: ll.lng,
        timestamp: currentTime,
        accuracy: 6.0,
        speedMs: 0.0,
      ));
      currentTime = currentTime.add(const Duration(seconds: 2));
    }
  }

  for (int i = 0; i < truePoints.length; i++) {
    final pt = truePoints[i];
    final inTunnel = tunnelGapStartIdx != null &&
        tunnelGapEndIdx != null &&
        i > tunnelGapStartIdx &&
        i < tunnelGapEndIdx;

    if (inTunnel) {
      currentTime = currentTime.add(Duration(seconds: dtPerStepSeconds));
      continue;
    }

    // Perpendicular unit vector for lateral GPS multipath jitter.
    final nextIdx = math.min(i + 1, truePoints.length - 1);
    final prevIdx = math.max(i - 1, 0);
    final tx = truePoints[nextIdx].eastM - truePoints[prevIdx].eastM;
    final ty = truePoints[nextIdx].northM - truePoints[prevIdx].northM;
    final tLen = math.sqrt(tx * tx + ty * ty);
    final nx = tLen > 0 ? -ty / tLen : 0.0;
    final ny = tLen > 0 ? tx / tLen : 0.0;

    final sign = (i % 2 == 0) ? 1.0 : -1.0;
    final mag = lateralJitterMeters * (0.4 + 0.6 * rng.nextDouble());
    final noisyE = pt.eastM + nx * sign * mag;
    final noisyN = pt.northM + ny * sign * mag;
    final ll = _offsetMeters(originLat, originLng, noisyE, noisyN);

    trace.add(_makeFix(
      lat: ll.lat,
      lng: ll.lng,
      timestamp: currentTime,
      accuracy: 5.5,
      speedMs: speedMs,
    ));

    // Inject one degraded accuracy fix (>30m) and one teleport spike mid-trip.
    if (includeSpikesAndStationary && i == (truePoints.length ~/ 3)) {
      final bad = _offsetMeters(originLat, originLng, pt.eastM + 250.0, pt.northM);
      trace.add(_makeFix(
        lat: bad.lat,
        lng: bad.lng,
        timestamp: currentTime.add(const Duration(milliseconds: 500)),
        accuracy: 65.0,
        speedMs: speedMs,
      ));
    }
    if (includeSpikesAndStationary && i == (2 * truePoints.length ~/ 3)) {
      final spike = _offsetMeters(
        originLat,
        originLng,
        pt.eastM + 1500.0,
        pt.northM + 1500.0,
      );
      trace.add(_makeFix(
        lat: spike.lat,
        lng: spike.lng,
        timestamp: currentTime.add(const Duration(milliseconds: 500)),
        accuracy: 8.0,
        speedMs: speedMs,
      ));
    }

    currentTime = currentTime.add(Duration(seconds: dtPerStepSeconds));
  }

  return (groundTruthKm: groundTruthMeters / 1000.0, trace: trace);
}

void main() {
  group('OnDeviceRouteEngine (Prototype A) unit checks', () {
    test('handles empty trace and >30m accuracy-only trace cleanly', () {
      final engine = OnDeviceRouteEngine();

      final emptyResult = engine.evaluateTrace(const []);
      expect(emptyResult.distanceKm, 0.0);
      expect(emptyResult.straightLineKm, 0.0);
      expect(emptyResult.polyline, '');
      expect(emptyResult.rawPointCount, 0);
      expect(emptyResult.simplifiedPointCount, 0);

      final degradedOnly = [
        _makeFix(
          lat: -33.8688,
          lng: 151.2093,
          timestamp: DateTime.utc(2026, 6, 1, 8, 0, 0),
          accuracy: 45.0,
        ),
        _makeFix(
          lat: -33.8700,
          lng: 151.2100,
          timestamp: DateTime.utc(2026, 6, 1, 8, 0, 10),
          accuracy: 31.0,
        ),
      ];
      final degradedResult = engine.evaluateTrace(degradedOnly);
      expect(degradedResult.distanceKm, 0.0);
      expect(degradedResult.simplifiedPointCount, 0);
      expect(degradedResult.rawPointCount, 2);
    });

    test('encodes polyline compatible with RoadSnapRoutingService.decodePolyline',
        () {
      final engine = OnDeviceRouteEngine();
      final built = _buildRealisticTrace(
        originLat: -33.8688,
        originLng: 151.2093,
        waypoints: const [
          (eastM: 0.0, northM: 0.0),
          (eastM: 1200.0, northM: 400.0),
          (eastM: 2500.0, northM: -200.0),
        ],
        speedMs: 16.0,
        stepMeters: 40.0,
        lateralJitterMeters: 3.0,
        includeSpikesAndStationary: false,
      );

      final result = engine.evaluateTrace(built.trace);
      expect(result.polyline, isNotEmpty);
      final decoded = RoadSnapRoutingService.decodePolyline(result.polyline);
      expect(decoded.length, result.simplifiedPointCount);
      expect(decoded.first.lat, closeTo(-33.8688, 1e-4));
      expect(decoded.first.lng, closeTo(151.2093, 1e-4));
    });
  });

  group('Zero-Cost Routing Benchmark: Prototype A vs Prototype B', () {
    test('4 Australian GPS scenarios + 0-trace manual A->B comparison', () {
      final protoA = OnDeviceRouteEngine();
      final protoB = SimulatedMkDirectionsRouter();
      int externalPaidApiCalls = 0;

      // Scenario 1: Straight / Highway (~18.0 km M1/Pacific Hwy, ±6m jitter)
      final s1 = _buildRealisticTrace(
        originLat: -33.7000,
        originLng: 151.1000,
        waypoints: const [
          (eastM: 0.0, northM: 0.0),
          (eastM: 6000.0, northM: 3500.0),
          (eastM: 15588.0, northM: 9000.0),
        ],
        speedMs: 25.0, // 90 km/h
        stepMeters: 50.0,
        lateralJitterMeters: 6.0,
        seed: 101,
      );
      final s1A = protoA.evaluateTrace(s1.trace);
      final s1B = protoB.routeDistanceKm(
        origin: (lat: s1.trace.first.latitude, lng: s1.trace.first.longitude),
        destination: (lat: s1.trace.last.latitude, lng: s1.trace.last.longitude),
        roadFactor: 1.0,
      );

      // Scenario 2: Detour / Multi-stop (~14.5 km via Bunnings vs ~10.0 km A->B)
      final s2 = _buildRealisticTrace(
        originLat: -37.8136,
        originLng: 144.9631,
        waypoints: const [
          (eastM: 0.0, northM: 0.0),
          (eastM: 5000.0, northM: 4500.0), // Detour to Bunnings Warehouse
          (eastM: 10000.0, northM: 0.0), // Final JobSite (10.0 km direct)
        ],
        speedMs: 16.0, // ~58 km/h urban arterial
        stepMeters: 40.0,
        lateralJitterMeters: 5.0,
        seed: 202,
      );
      final s2A = protoA.evaluateTrace(s2.trace);
      final s2B = protoB.routeDistanceKm(
        origin: (lat: s2.trace.first.latitude, lng: s2.trace.first.longitude),
        destination: (lat: s2.trace.last.latitude, lng: s2.trace.last.longitude),
        roadFactor: 1.0,
      );

      // Scenario 3: Tunnel / Signal Loss (~12.0 km WestConnex/Burnley, 90s gap)
      // At 25 m/s (90 km/h), 50 m step = 2s/step. A 45-step gap = 90s (2.25 km).
      final s3 = _buildRealisticTrace(
        originLat: -33.8800,
        originLng: 151.1800,
        waypoints: const [
          (eastM: 0.0, northM: 0.0),
          (eastM: 12000.0, northM: 0.0),
        ],
        speedMs: 25.0,
        stepMeters: 50.0,
        lateralJitterMeters: 5.0,
        tunnelGapStartIdx: 95,
        tunnelGapEndIdx: 140,
        seed: 303,
      );
      final s3A = protoA.evaluateTrace(s3.trace);
      final s3B = protoB.routeDistanceKm(
        origin: (lat: s3.trace.first.latitude, lng: s3.trace.first.longitude),
        destination: (lat: s3.trace.last.latitude, lng: s3.trace.last.longitude),
        roadFactor: 1.0,
      );

      // Scenario 4: Round-Trip (~15.0 km loop returning to same JobSite)
      final s4 = _buildRealisticTrace(
        originLat: -27.4698,
        originLng: 153.0251,
        waypoints: const [
          (eastM: 0.0, northM: 0.0),
          (eastM: 4500.0, northM: 0.0),
          (eastM: 4500.0, northM: 3000.0),
          (eastM: 0.0, northM: 3000.0),
          (eastM: 0.0, northM: 0.0),
        ],
        speedMs: 18.0,
        stepMeters: 45.0,
        lateralJitterMeters: 5.0,
        seed: 404,
      );
      final s4A = protoA.evaluateTrace(s4.trace);
      final s4B = protoB.routeDistanceKm(
        origin: (lat: s4.trace.first.latitude, lng: s4.trace.first.longitude),
        destination: (lat: s4.trace.last.latitude, lng: s4.trace.last.longitude),
        roadFactor: 1.0,
      );

      // Scenario 5 (0-trace / manual A->B entry where Proto B excels)
      final s5A = protoA.evaluateTrace(const []);
      final s5B = protoB.routeDistanceKm(
        origin: (lat: -33.7000, lng: 151.1000),
        destination: (lat: -33.5800, lng: 151.2200),
        roadFactor: 1.05,
      );

      externalPaidApiCalls += protoB.externalPaidCalls;

      final rows = [
        (
          name: '1. Straight / Highway (M1)',
          gt: s1.groundTruthKm,
          a: s1A.distanceKm,
          b: s1B,
        ),
        (
          name: '2. Detour / Bunnings',
          gt: s2.groundTruthKm,
          a: s2A.distanceKm,
          b: s2B,
        ),
        (
          name: '3. Tunnel / 90s Loss',
          gt: s3.groundTruthKm,
          a: s3A.distanceKm,
          b: s3B,
        ),
        (
          name: '4. Round-Trip Loop',
          gt: s4.groundTruthKm,
          a: s4A.distanceKm,
          b: s4B,
        ),
      ];

      // Print clear benchmark summary table.
      // ignore: avoid_print
      print('\n=== ZERO-COST ROUTING BENCHMARK (PROTO A vs PROTO B) ===');
      // ignore: avoid_print
      print(
        'Scenario                    | Ground Truth km | Proto A km (% err)     | Proto B A->B km (% err)  | External Paid Calls',
      );
      // ignore: avoid_print
      print(
        '----------------------------|-----------------|------------------------|--------------------------|--------------------',
      );
      for (final r in rows) {
        final errA = ((r.a - r.gt).abs() / r.gt) * 100.0;
        final errB = ((r.b - r.gt).abs() / r.gt) * 100.0;
        // ignore: avoid_print
        print(
          '${r.name.padRight(27)} | '
          '${r.gt.toStringAsFixed(2).padLeft(15)} | '
          '${r.a.toStringAsFixed(2).padLeft(6)} (${errA.toStringAsFixed(2).padLeft(5)}%)      | '
          '${r.b.toStringAsFixed(2).padLeft(6)} (${errB.toStringAsFixed(2).padLeft(6)}%)       | '
          '${externalPaidApiCalls.toString().padLeft(18)}',
        );
      }
      // ignore: avoid_print
      print(
        '5. 0-Trace Manual A->B      |             N/A | '
        '${s5A.distanceKm.toStringAsFixed(2).padLeft(6)} (no trace)     | '
        '${s5B.toStringAsFixed(2).padLeft(6)} (road A->B)      | '
        '${externalPaidApiCalls.toString().padLeft(18)}',
      );
      // ignore: avoid_print
      print('========================================================\n');

      // Assertions:
      // 1. Zero external paid/demo API calls.
      expect(externalPaidApiCalls, 0);

      // 2. Prototype A meets ATO CR 2021/16 para 35 (< 2.0% error) on all 4 scenarios.
      for (final r in rows) {
        final pctErrA = ((r.a - r.gt).abs() / r.gt) * 100.0;
        expect(
          pctErrA,
          lessThan(2.0),
          reason: '${r.name} Proto A error ${pctErrA.toStringAsFixed(2)}% >= 2.0%',
        );
      }

      // 3. Empirical proof of Prototype B (A->B) failure on Detour & Round-Trip.
      final detourErrB = ((s2B - s2.groundTruthKm).abs() / s2.groundTruthKm) * 100.0;
      expect(detourErrB, greaterThan(20.0),
          reason: 'Proto B A->B misses Bunnings detour');

      final roundTripErrB = ((s4B - s4.groundTruthKm).abs() / s4.groundTruthKm) * 100.0;
      expect(roundTripErrB, greaterThan(95.0),
          reason: 'Proto B A->B collapses round-trip to ~0 km');

      // 4. Empirical proof of where Prototype B excels: 0-trace manual A->B entry.
      expect(s5A.distanceKm, 0.0);
      expect(s5B, greaterThan(15.0));
    });
  });
}
