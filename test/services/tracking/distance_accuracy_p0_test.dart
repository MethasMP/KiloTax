import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiloclaim/data/models/job_site.dart';
import 'package:kiloclaim/services/tracking/autonomous_trip_detector.dart';
import 'package:kiloclaim/services/tracking/job_site_geofence_engine.dart';
import 'package:kiloclaim/services/tracking/live_drive_controller.dart';
import 'package:kiloclaim/services/tracking/road_snap_routing_service.dart';
import 'package:kiloclaim/services/tracking/sensor_fusion_tracking_engine.dart';

Position _pos({
  required double lat,
  required double lon,
  required DateTime timestamp,
  double speedMs = 15.0,
  double accuracy = 6.0,
}) {
  return Position(
    latitude: lat,
    longitude: lon,
    timestamp: timestamp,
    accuracy: accuracy,
    altitude: 20.0,
    altitudeAccuracy: 2.0,
    heading: 0.0,
    headingAccuracy: 1.0,
    speed: speedMs,
    speedAccuracy: 0.5,
  );
}

void main() {
  group('P0 Fix 1: Tunnel & Pause Deadlock Recovery', () {
    test(
      '90s tunnel transit uses unclamped dt, credits plausible distance, and resumes cleanly without deadlock',
      () {
        final engine = SensorFusionTrackingEngine();
        final t0 = DateTime(2026, 12, 4, 8, 0, 0);

        // Anchor before entering tunnel (Sydney CBD)
        final first = engine.processFix(
          _pos(lat: -33.8688, lon: 151.2093, timestamp: t0, speedMs: 22.0),
        );
        expect(first.distanceDeltaKm, 0.0);
        expect(first.isAnomalousJumpDiscarded, isFalse);

        // Exit tunnel 90s later, ~2.5 km north (~100 km/h average — would have been
        // 150 km/h under 60s clamp, or >160 km/h on a 120s tunnel).
        final t90 = t0.add(const Duration(seconds: 90));
        final tunnelExit = engine.processFix(
          _pos(lat: -33.8463, lon: 151.2093, timestamp: t90, speedMs: 25.0),
        );
        expect(tunnelExit.isAnomalousJumpDiscarded, isFalse);
        expect(tunnelExit.distanceDeltaKm, greaterThan(2.3));
        expect(tunnelExit.distanceDeltaKm, lessThan(2.7));

        // Subsequent normal 1s fixes continue accumulating without deadlock.
        double postTunnelKm = 0.0;
        for (int i = 1; i <= 5; i++) {
          final fix = _pos(
            lat: -33.8463 + (i * 0.0002), // ~22.2m per second (~80 km/h)
            lon: 151.2093,
            timestamp: t90.add(Duration(seconds: i)),
            speedMs: 22.0,
          );
          final update = engine.processFix(fix);
          expect(update.isAnomalousJumpDiscarded, isFalse);
          postTunnelKm += update.distanceDeltaKm;
        }
        expect(postTunnelKm, greaterThan(0.08));
      },
    );

    test(
      'large GPS gap (>30s) with implausible jump re-anchors cleanly instead of permanently deadlocking',
      () {
        final engine = SensorFusionTrackingEngine();
        final t0 = DateTime(2026, 12, 4, 8, 10, 0);

        engine.processFix(
          _pos(lat: -33.8688, lon: 151.2093, timestamp: t0, speedMs: 15.0),
        );

        // 45s gap with a 5 km jump (~400 km/h > 160 km/h) but valid 8m accuracy
        final t45 = t0.add(const Duration(seconds: 45));
        final jumped = engine.processFix(
          _pos(
            lat: -33.8238,
            lon: 151.2093,
            timestamp: t45,
            speedMs: 20.0,
            accuracy: 8.0,
          ),
        );
        expect(jumped.isAnomalousJumpDiscarded, isTrue);
        expect(jumped.distanceDeltaKm, 0.0);

        // Next fix 1s later (~20m ahead of new anchor) MUST succeed immediately!
        final next = engine.processFix(
          _pos(
            lat: -33.8236,
            lon: 151.2093,
            timestamp: t45.add(const Duration(seconds: 1)),
            speedMs: 20.0,
            accuracy: 6.0,
          ),
        );
        expect(next.isAnomalousJumpDiscarded, isFalse);
        expect(next.distanceDeltaKm, greaterThan(0.01));
      },
    );

    test(
      '3 consecutive rejected fixes within 30s re-anchor instead of permanently deadlocking',
      () {
        final engine = SensorFusionTrackingEngine();
        final t0 = DateTime(2026, 12, 4, 8, 20, 0);

        engine.processFix(
          _pos(lat: -33.8688, lon: 151.2093, timestamp: t0, speedMs: 15.0),
        );

        // 3 consecutive fixes ~1 km away (2s apart -> impossible speed from old anchor)
        for (int i = 1; i <= 3; i++) {
          final rejected = engine.processFix(
            _pos(
              lat: -33.8598 + (i * 0.0001),
              lon: 151.2093,
              timestamp: t0.add(Duration(seconds: i * 2)),
              speedMs: 15.0,
              accuracy: 8.0,
            ),
          );
          expect(rejected.isAnomalousJumpDiscarded, isTrue);
          expect(rejected.distanceDeltaKm, 0.0);
        }

        // 4th fix 2s later (~30m ahead) resumes normal tracking from the re-anchored point
        final recovered = engine.processFix(
          _pos(
            lat: -33.8592,
            lon: 151.2093,
            timestamp: t0.add(const Duration(seconds: 8)),
            speedMs: 15.0,
            accuracy: 8.0,
          ),
        );
        expect(recovered.isAnomalousJumpDiscarded, isFalse);
        expect(recovered.distanceDeltaKm, greaterThan(0.015));
      },
    );

    test(
      'LiveDriveController pause/resume calls resetAnchor so post-resume driving does not deadlock or add paused km',
      () async {
        final streamController = StreamController<Position>();
        final controller = LiveDriveController();
        final t0 = DateTime(2026, 12, 4, 9, 0, 0);

        await controller.startOrResume(
          initialPosition: _pos(
            lat: -33.8688,
            lon: 151.2093,
            timestamp: t0,
            speedMs: 15.0,
          ),
          positionStreamFactory: (_) => streamController.stream,
        );

        // Drive 100m before pause
        streamController.add(
          _pos(
            lat: -33.8679,
            lon: 151.2093,
            timestamp: t0.add(const Duration(seconds: 5)),
            speedMs: 20.0,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final distanceBeforePause = controller.distanceKm;
        expect(distanceBeforePause, greaterThan(0.05));

        // Pause trip
        controller.togglePause();
        expect(controller.isPaused, isTrue);

        // Emit fix while paused (ignored)
        streamController.add(
          _pos(
            lat: -33.8400,
            lon: 151.2093,
            timestamp: t0.add(const Duration(seconds: 10)),
            speedMs: 20.0,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(controller.distanceKm, equals(distanceBeforePause));

        // Resume trip 3 km away, only 12s after last pre-pause fix (would deadlock without resetAnchor)
        controller.togglePause();
        expect(controller.isPaused, isFalse);

        final resumeAnchorTime = t0.add(const Duration(seconds: 12));
        streamController.add(
          _pos(
            lat: -33.8400,
            lon: 151.2093,
            timestamp: resumeAnchorTime,
            speedMs: 20.0,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        // Anchor fix should not credit the paused 3 km gap
        expect(controller.distanceKm, closeTo(distanceBeforePause, 0.001));

        // Next fix 25m ahead after resume MUST accumulate cleanly!
        streamController.add(
          _pos(
            lat: -33.83975,
            lon: 151.2093,
            timestamp: resumeAnchorTime.add(const Duration(seconds: 2)),
            speedMs: 15.0,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(controller.distanceKm, greaterThan(distanceBeforePause + 0.015));

        await controller.stopAndReset();
        await streamController.close();
        controller.dispose();
      },
    );
  });

  group('P0 Fix 2: ZUPT Unknown Hardware Speed (-1.0)', () {
    test(
      'speed == -1.0 while moving falls back to calculatedSpeedKmh and accumulates full distance',
      () {
        final engine = SensorFusionTrackingEngine();
        final t0 = DateTime(2026, 12, 4, 10, 0, 0);

        engine.processFix(
          _pos(lat: -37.8136, lon: 144.9631, timestamp: t0, speedMs: -1.0),
        );

        double totalKm = 0.0;
        for (int i = 1; i <= 20; i++) {
          final update = engine.processFix(
            _pos(
              lat: -37.8136 + (i * 0.00015), // ~16.7m/s (~60 km/h)
              lon: 144.9631,
              timestamp: t0.add(Duration(seconds: i)),
              speedMs: -1.0, // Unknown hardware speed on iOS/Android
            ),
          );
          expect(update.isAnomalousJumpDiscarded, isFalse);
          expect(update.isStationary, isFalse);
          expect(update.instantaneousSpeedKmh, greaterThan(40.0));
          totalKm += update.distanceDeltaKm;
        }

        // 20 steps * ~16.7m = ~0.33 km
        expect(totalKm, greaterThan(0.28));
        expect(totalKm, lessThan(0.38));
      },
    );

    test(
      'speed == -1.0 while parked with < 3.5m GPS jitter stays stationary (0.0 km)',
      () {
        final engine = SensorFusionTrackingEngine();
        final t0 = DateTime(2026, 12, 4, 10, 5, 0);

        engine.processFix(
          _pos(lat: -37.8136, lon: 144.9631, timestamp: t0, speedMs: -1.0),
        );

        double totalKm = 0.0;
        for (int i = 1; i <= 10; i++) {
          final jitter = (i.isEven ? 1 : -1) * 0.00001; // ~1.1m
          final update = engine.processFix(
            _pos(
              lat: -37.8136 + jitter,
              lon: 144.9631,
              timestamp: t0.add(Duration(seconds: i)),
              speedMs: -1.0,
            ),
          );
          expect(update.isStationary, isTrue);
          totalKm += update.distanceDeltaKm;
        }

        expect(totalKm, equals(0.0));
      },
    );
  });

  group('P0 Fix 3: JobSite Round-Trip Preservation', () {
    final jobSite = JobSite(
      id: 'site_bunnings_base',
      name: 'Barangaroo Tower B',
      clientName: 'Lendlease',
      latitude: -33.8640,
      longitude: 151.2010,
      radiusMeters: 150.0,
    );

    test(
      '15 km Bunnings round-trip starting and ending at the same JobSite is NEVER deleted',
      () {
        final isGhost = JobSiteGeofenceEngine.isGhostMicroTrip(
          distanceKm: 15.0,
          jobSites: [jobSite],
          startLatitude: -33.8640,
          startLongitude: 151.2010,
          endLatitude: -33.8641, // ~11m from start, same JobSite!
          endLongitude: 151.2010,
        );

        expect(isGhost, isFalse);
      },
    );

    test('true < 500m on-site micro-trip is still suppressed', () {
      final isGhost = JobSiteGeofenceEngine.isGhostMicroTrip(
        distanceKm: 0.25,
        jobSites: [jobSite],
        startLatitude: -33.8640,
        startLongitude: 151.2010,
        endLatitude: -33.8648, // ~89m away
        endLongitude: 151.2010,
      );

      expect(isGhost, isTrue);
    });
  });

  group('P0 Fix 4: AutonomousTripDetector Filtering & Tail Trim', () {
    test(
      'filters degraded accuracy (>30m) and anomalous jumps, and slices ghostAnchorPending tail before finalizing',
      () async {
        int? matchedPointCount;
        final mockClient = MockClient((request) async {
          if (request.url.path.contains('/match/v1/driving/')) {
            final coordsPart =
                request.url.path.split('/match/v1/driving/').last;
            matchedPointCount = coordsPart.split(';').length;
            return http.Response(
              jsonEncode({
                'code': 'Ok',
                'matchings': [
                  {
                    'distance': 4200.0,
                    'duration': 300.0,
                    'geometry': 'poly_filtered_route',
                  }
                ],
              }),
              200,
            );
          }
          return http.Response(jsonEncode({'code': 'NoRoute'}), 200);
        });

        final detector = AutonomousTripDetector(
          sustainedSpeedThresholdDuration: const Duration(seconds: 5),
          minDrivingSpeedKmh: 20.0,
          ghostAnchorTimeout: const Duration(seconds: 60),
          routingService: RoadSnapRoutingService(client: mockClient),
        );

        var t = DateTime(2026, 12, 4, 11, 0, 0);

        // Start driving at ~54 km/h (15 m/s)
        await detector.processFix(
          _pos(lat: -33.8688, lon: 151.2093, timestamp: t, speedMs: 15.0),
          simulatedNow: t,
        );
        t = t.add(const Duration(seconds: 6));
        await detector.processFix(
          _pos(lat: -33.8679, lon: 151.2093, timestamp: t, speedMs: 15.0),
          simulatedNow: t,
        );
        expect(detector.state, AutonomousDetectorState.activeDriving);
        final countAfterStart = detector.activeTripPath.length;

        // Inject degraded accuracy (>30m) fix -> must be discarded
        t = t.add(const Duration(seconds: 4));
        await detector.processFix(
          _pos(
            lat: -33.8673,
            lon: 151.2093,
            timestamp: t,
            speedMs: 15.0,
            accuracy: 75.0,
          ),
          simulatedNow: t,
        );
        expect(detector.activeTripPath.length, equals(countAfterStart));

        // Inject anomalous 5 km teleport jump in 2s -> must be discarded
        t = t.add(const Duration(seconds: 2));
        await detector.processFix(
          _pos(
            lat: -33.8200,
            lon: 151.2093,
            timestamp: t,
            speedMs: 15.0,
            accuracy: 6.0,
          ),
          simulatedNow: t,
        );
        expect(detector.activeTripPath.length, equals(countAfterStart));

        // Valid driving fix
        t = t.add(const Duration(seconds: 4));
        await detector.processFix(
          _pos(lat: -33.8667, lon: 151.2093, timestamp: t, speedMs: 15.0),
          simulatedNow: t,
        );
        expect(detector.activeTripPath.length, equals(countAfterStart + 1));

        // Arrive and stop -> enters ghostAnchorPending
        t = t.add(const Duration(seconds: 4));
        final arrivalTime = t;
        await detector.processFix(
          _pos(lat: -33.8662, lon: 151.2093, timestamp: t, speedMs: 0.0),
          simulatedNow: t,
        );
        expect(detector.state, AutonomousDetectorState.ghostAnchorPending);
        final pathLenAtArrival = detector.activeTripPath.length;

        // Emit 3 drifted tail fixes during ghostAnchorPending dwell window (e.g. walking around site at 8 km/h)
        for (int i = 1; i <= 3; i++) {
          t = arrivalTime.add(Duration(seconds: i * 15));
          await detector.processFix(
            _pos(
              lat: -33.8662 + (i * 0.0001),
              lon: 151.2093,
              timestamp: t,
              speedMs: 2.2, // ~8 km/h (< 15 km/h resume threshold)
            ),
            simulatedNow: t,
          );
        }

        // Timeout exceeded -> seals trip and slices off ghostAnchorPending tail!
        t = arrivalTime.add(const Duration(seconds: 65));
        await detector.processFix(
          _pos(lat: -33.8662, lon: 151.2093, timestamp: t, speedMs: 0.0),
          simulatedNow: t,
        );

        expect(detector.state, AutonomousDetectorState.finalized);
        expect(detector.finalizedTrip, isNotNull);
        expect(detector.activeTripPath.length, equals(pathLenAtArrival));
        expect(matchedPointCount, equals(pathLenAtArrival));
        for (final p in detector.activeTripPath) {
          expect(p.timestamp.isAfter(arrivalTime), isFalse);
        }
      },
    );
  });

  group('P0 Fix 5: OSRM Fallback Round-Trip & Detour Protection', () {
    test(
      'when matchTrace fails on a 15 km round-trip, skips /route/v1/driving/ and returns WGS-84 geodesic path distance',
      () async {
        bool routeEndpointCalled = false;
        final mockClient = MockClient((request) async {
          if (request.url.path.contains('/match/v1/driving/')) {
            return http.Response(jsonEncode({'code': 'NoMatch'}), 200);
          }
          if (request.url.path.contains('/route/v1/driving/')) {
            routeEndpointCalled = true;
            return http.Response(
              jsonEncode({
                'code': 'Ok',
                'routes': [
                  {'distance': 20.0, 'duration': 5.0}
                ],
              }),
              200,
            );
          }
          return http.Response('Not Found', 404);
        });

        final service = RoadSnapRoutingService(client: mockClient);
        final t0 = DateTime(2026, 12, 4, 12, 0, 0);

        // 15 km round-trip: start at JobSite -> drive ~7.5 km north to Bunnings -> return to JobSite
        final path = <Position>[
          _pos(lat: -33.8640, lon: 151.2010, timestamp: t0),
          _pos(
            lat: -33.8300,
            lon: 151.2010,
            timestamp: t0.add(const Duration(minutes: 5)),
          ),
          _pos(
            lat: -33.7965, // ~7.5 km north of start
            lon: 151.2010,
            timestamp: t0.add(const Duration(minutes: 10)),
          ),
          _pos(
            lat: -33.8300,
            lon: 151.2010,
            timestamp: t0.add(const Duration(minutes: 15)),
          ),
          _pos(
            lat: -33.8641, // back at JobSite (~11m from start)
            lon: 151.2010,
            timestamp: t0.add(const Duration(minutes: 20)),
          ),
        ];

        final result = await service.matchTrace(path);

        expect(routeEndpointCalled, isFalse);
        expect(result.isRoadSnapped, isFalse);
        expect(result.roadDistanceKm, greaterThan(14.5));
        expect(result.roadDistanceKm, lessThan(15.5));
        expect(result.straightLineDistanceKm, lessThan(0.1));
      },
    );

    test(
      'when matchTrace fails on a normal point-to-point trip (no detour), still falls back to /route/v1/driving/',
      () async {
        bool routeEndpointCalled = false;
        final mockClient = MockClient((request) async {
          if (request.url.path.contains('/match/v1/driving/')) {
            return http.Response(jsonEncode({'code': 'NoMatch'}), 200);
          }
          if (request.url.path.contains('/route/v1/driving/')) {
            routeEndpointCalled = true;
            return http.Response(
              jsonEncode({
                'code': 'Ok',
                'routes': [
                  {
                    'distance': 8900.0,
                    'duration': 600.0,
                    'geometry': 'snapped_fallback_poly',
                  }
                ],
              }),
              200,
            );
          }
          return http.Response('Not Found', 404);
        });

        final service = RoadSnapRoutingService(client: mockClient);
        final t0 = DateTime(2026, 12, 4, 13, 0, 0);

        final path = <Position>[
          _pos(lat: -33.8640, lon: 151.2010, timestamp: t0),
          _pos(
            lat: -33.8300,
            lon: 151.2010,
            timestamp: t0.add(const Duration(minutes: 5)),
          ),
          _pos(
            lat: -33.7965,
            lon: 151.2010,
            timestamp: t0.add(const Duration(minutes: 10)),
          ),
        ];

        final result = await service.matchTrace(path);

        expect(routeEndpointCalled, isTrue);
        expect(result.isRoadSnapped, isTrue);
        expect(result.roadDistanceKm, equals(8.9));
        expect(result.geometryPolyline, equals('snapped_fallback_poly'));
      },
    );
  });
}
