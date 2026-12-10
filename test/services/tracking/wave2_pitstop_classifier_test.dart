import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiloclaim/data/models/job_site.dart';
import 'package:kiloclaim/data/models/trade_persona.dart';
import 'package:kiloclaim/data/models/user_profile.dart';
import 'package:kiloclaim/services/tracking/autonomous_trip_detector.dart';
import 'package:kiloclaim/services/tracking/road_snap_routing_service.dart';
import 'package:kiloclaim/services/tracking/trip_stop_classifier.dart';

Position _fix({
  required double lat,
  required double lon,
  required double speedKmh,
  required DateTime timestamp,
}) {
  return Position(
    latitude: lat,
    longitude: lon,
    timestamp: timestamp,
    altitude: 10.0,
    altitudeAccuracy: 1.0,
    accuracy: 3.0,
    heading: 0.0,
    headingAccuracy: 0.0,
    speed: speedKmh / 3.6,
    speedAccuracy: 0.1,
  );
}

void main() {
  late RoadSnapRoutingService mockRouting;

  setUp(() {
    final mockClient = MockClient((request) async {
      return http.Response(
        jsonEncode({
          'code': 'Ok',
          'routes': [
            {
              'distance': 8500.0,
              'duration': 600.0,
            }
          ]
        }),
        200,
      );
    });
    mockRouting = RoadSnapRoutingService(client: mockClient);
  });

  Future<DateTime> startDriving(
    AutonomousTripDetector detector,
    DateTime start,
  ) async {
    await detector.processFix(
      _fix(lat: -33.8600, lon: 151.2000, speedKmh: 40, timestamp: start),
      simulatedNow: start,
    );
    final t1 = start.add(const Duration(seconds: 15));
    await detector.processFix(
      _fix(lat: -33.8650, lon: 151.2050, speedKmh: 45, timestamp: t1),
      simulatedNow: t1,
    );
    expect(detector.state, AutonomousDetectorState.activeDriving);
    return t1;
  }

  group('Wave 2: Pit-Stop vs Job-Stop Wiring in AutonomousTripDetector', () {
    test(
        'Fuel station stop (< 15 min) stays continuous past 5m ghostAnchorTimeout and resumes driving',
        () async {
      final detector = AutonomousTripDetector(
        sustainedSpeedThresholdDuration: const Duration(seconds: 10),
        minDrivingSpeedKmh: 20.0,
        ghostAnchorTimeout: const Duration(minutes: 5),
        routingService: mockRouting,
        reverseGeocodeProvider: (lat, lon) async => 'BP Service Station Sydney',
      );

      var now = await startDriving(detector, DateTime(2026, 12, 4, 8, 0));

      // Pull into BP fuel station
      now = now.add(const Duration(minutes: 5));
      await detector.processFix(
        _fix(lat: -33.8800, lon: 151.2100, speedKmh: 0, timestamp: now),
        simulatedNow: now,
      );
      expect(detector.state, AutonomousDetectorState.ghostAnchorPending);

      // 8 minutes pass (> 5 min default timeout, < 15 min pit-stop limit)
      now = now.add(const Duration(minutes: 8));
      await detector.processFix(
        _fix(lat: -33.8800, lon: 151.2100, speedKmh: 0, timestamp: now),
        simulatedNow: now,
      );

      expect(detector.state, AutonomousDetectorState.ghostAnchorPending);
      expect(detector.isPitStopPending, isTrue);
      expect(
        detector.lastStopClassification?.classification,
        StopClassification.pitStopPending,
      );
      expect(detector.finalizedTrip, isNull);

      // Drive off after fuelling up -> same continuous trip resumes
      now = now.add(const Duration(seconds: 20));
      await detector.processFix(
        _fix(lat: -33.8850, lon: 151.2150, speedKmh: 40, timestamp: now),
        simulatedNow: now,
      );

      expect(detector.state, AutonomousDetectorState.activeDriving);
      expect(detector.finalizedTrip, isNull);
    });

    test(
        'Bunnings hardware pit-stop (< 15 min) stays continuous, then finalizes at >= 15 min',
        () async {
      final detector = AutonomousTripDetector(
        sustainedSpeedThresholdDuration: const Duration(seconds: 10),
        minDrivingSpeedKmh: 20.0,
        ghostAnchorTimeout: const Duration(minutes: 5),
        routingService: mockRouting,
        userProfileProvider: () => const UserProfile(
          tradePersona: TradePersona.sparky,
        ),
        reverseGeocodeProvider: (lat, lon) async =>
            'Bunnings Warehouse Alexandria',
      );

      var now = await startDriving(detector, DateTime(2026, 12, 4, 9, 0));

      // Park at Bunnings
      now = now.add(const Duration(minutes: 4));
      await detector.processFix(
        _fix(lat: -33.9050, lon: 151.1950, speedKmh: 0, timestamp: now),
        simulatedNow: now,
      );
      expect(detector.state, AutonomousDetectorState.ghostAnchorPending);

      // 10 minutes dwell -> still pit-stop, not split
      now = now.add(const Duration(minutes: 10));
      await detector.processFix(
        _fix(lat: -33.9050, lon: 151.1950, speedKmh: 0, timestamp: now),
        simulatedNow: now,
      );
      expect(detector.state, AutonomousDetectorState.ghostAnchorPending);
      expect(detector.isPitStopPending, isTrue);
      expect(detector.finalizedTrip, isNull);

      // 5 more minutes (total 15 min) -> finalizes leg cleanly
      now = now.add(const Duration(minutes: 5));
      await detector.processFix(
        _fix(lat: -33.9050, lon: 151.1950, speedKmh: 0, timestamp: now),
        simulatedNow: now,
      );
      expect(detector.state, AutonomousDetectorState.finalized);
      expect(detector.finalizedTrip, isNotNull);
    });

    test('Walking away (>= 4 min) during a pit-stop finalizes the trip',
        () async {
      final detector = AutonomousTripDetector(
        sustainedSpeedThresholdDuration: const Duration(seconds: 10),
        minDrivingSpeedKmh: 20.0,
        ghostAnchorTimeout: const Duration(minutes: 5),
        routingService: mockRouting,
        reverseGeocodeProvider: (lat, lon) async => 'Bunnings Warehouse Penrith',
      );

      var now = await startDriving(detector, DateTime(2026, 12, 4, 10, 0));

      // Park at Bunnings
      now = now.add(const Duration(minutes: 3));
      await detector.processFix(
        _fix(lat: -33.7510, lon: 150.6940, speedKmh: 0, timestamp: now),
        simulatedNow: now,
      );
      expect(detector.state, AutonomousDetectorState.ghostAnchorPending);

      // User starts walking away
      now = now.add(const Duration(minutes: 1));
      await detector.processFix(
        _fix(lat: -33.7515, lon: 150.6945, speedKmh: 5.0, timestamp: now),
        simulatedNow: now,
        isWalking: true,
      );
      expect(detector.state, AutonomousDetectorState.ghostAnchorPending);

      // 4 minutes of walking later -> trip finalizes
      now = now.add(const Duration(minutes: 4));
      await detector.processFix(
        _fix(lat: -33.7530, lon: 150.6960, speedKmh: 5.0, timestamp: now),
        simulatedNow: now,
        isWalking: true,
      );
      expect(detector.state, AutonomousDetectorState.finalized);
      expect(detector.finalizedTrip, isNotNull);
    });

    test('Stop >= 3 min at known JobSite finalizes the trip cleanly',
        () async {
      final jobSite = JobSite(
        id: 'site_parra',
        name: 'Parramatta Civic Build',
        latitude: -33.8150,
        longitude: 151.0010,
        radiusMeters: 200.0,
      );

      final detector = AutonomousTripDetector(
        sustainedSpeedThresholdDuration: const Duration(seconds: 10),
        minDrivingSpeedKmh: 20.0,
        ghostAnchorTimeout: const Duration(minutes: 5),
        routingService: mockRouting,
        jobSitesProvider: () => [jobSite],
        reverseGeocodeProvider: (lat, lon) async => '12 Smith St, Parramatta',
      );

      var now = await startDriving(detector, DateTime(2026, 12, 4, 11, 0));

      // Arrive at JobSite
      now = now.add(const Duration(minutes: 6));
      await detector.processFix(
        _fix(lat: -33.8151, lon: 151.0011, speedKmh: 0, timestamp: now),
        simulatedNow: now,
      );
      expect(detector.state, AutonomousDetectorState.ghostAnchorPending);

      // 3 minutes dwell at JobSite -> finalizes immediately (< 5m generic timeout)
      now = now.add(const Duration(minutes: 3));
      await detector.processFix(
        _fix(lat: -33.8151, lon: 151.0011, speedKmh: 0, timestamp: now),
        simulatedNow: now,
      );

      expect(detector.state, AutonomousDetectorState.finalized);
      expect(
        detector.lastStopClassification?.classification,
        StopClassification.jobStopSplit,
      );
      expect(detector.finalizedTrip, isNotNull);
      expect(detector.finalizedTrip!.jobId, 'site_parra');
    });

    test('Stop >= 3 min at Home Base finalizes the trip cleanly', () async {
      const homeProfile = UserProfile(
        homeLatitude: -33.8400,
        homeLongitude: 151.1000,
        homeRadiusMeters: 150.0,
      );

      final detector = AutonomousTripDetector(
        sustainedSpeedThresholdDuration: const Duration(seconds: 10),
        minDrivingSpeedKmh: 20.0,
        ghostAnchorTimeout: const Duration(minutes: 5),
        routingService: mockRouting,
        userProfileProvider: () => homeProfile,
        reverseGeocodeProvider: (lat, lon) async => '42 Home St, Burwood',
      );

      var now = await startDriving(detector, DateTime(2026, 12, 4, 17, 0));

      // Arrive at Home Base
      now = now.add(const Duration(minutes: 8));
      await detector.processFix(
        _fix(lat: -33.8401, lon: 151.1001, speedKmh: 0, timestamp: now),
        simulatedNow: now,
      );
      expect(detector.state, AutonomousDetectorState.ghostAnchorPending);

      // 3 minutes dwell at Home -> finalizes cleanly
      now = now.add(const Duration(minutes: 3));
      await detector.processFix(
        _fix(lat: -33.8401, lon: 151.1001, speedKmh: 0, timestamp: now),
        simulatedNow: now,
      );

      expect(detector.state, AutonomousDetectorState.finalized);
      expect(
        detector.lastStopClassification?.classification,
        StopClassification.homeStopSplit,
      );
      expect(detector.finalizedTrip, isNotNull);
      expect(detector.isDestinationHome, isTrue);
    });
  });
}
