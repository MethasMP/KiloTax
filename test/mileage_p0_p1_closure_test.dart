import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/job_site.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/user_profile.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/services/engine/trip_confidence_classifier.dart';
import 'package:kiloclaim/services/ocr/odometer_ocr_service.dart';
import 'package:kiloclaim/services/tracking/road_snap_routing_service.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('Mileage P0: Native Trip JobSite Enrichment', () {
    test('recordTrip enriches native trip using trip.startLat/endLat when live GPS is idle', () {
      final appState = AppState();
      final vehicle = Vehicle(
        id: 'veh_ute',
        make: 'Toyota',
        model: 'HiLux',
        regoPlate: 'TRD123',
        initialOdometer: 40000,
      );
      appState.addVehicle(vehicle);

      final site = JobSite(
        id: 'site_richmond',
        name: 'Richmond Build',
        clientName: 'Smith Builders',
        address: '45 Swan St, Richmond VIC',
        latitude: -37.8230,
        longitude: 144.9980,
        radiusMeters: 200,
      );
      appState.addJobSite(site);

      final nativeTrip = Trip(
        id: 'native_001',
        vehicleId: vehicle.id,
        distanceKm: 12.4,
        date: DateTime(2026, 11, 2, 9, 15),
        startLat: -37.8100,
        startLng: 144.9600,
        endLat: -37.8230,
        endLng: 144.9980,
        routePolyline: '_p~iF~ps|U_ulLnnqC',
        purpose: '',
        classification: TripClassification.unclassified,
        startOdometer: 40000,
        endOdometer: 40012.4,
        evidenceSource: 'native_bluetooth_auto',
      );

      appState.recordTrip(nativeTrip);
      final saved = appState.trips.firstWhere((t) => t.id == 'native_001');
      expect(saved.jobId, equals('site_richmond'));
      expect(saved.routePolyline, equals('_p~iF~ps|U_ulLnnqC'));
    });
  });

  group('Mileage P0: RoadSnapRoutingService custom baseUrl & caching', () {
    test('uses custom baseUrl, sends API key, and caches repeated routes', () async {
      int callCount = 0;
      Uri? capturedUri;
      String? capturedAuth;

      final mockClient = MockClient((request) async {
        callCount++;
        capturedUri = request.url;
        capturedAuth = request.headers['Authorization'];
        return http.Response(
          '{"code":"Ok","routes":[{"distance":15200,"duration":900,"geometry":"abc_poly"}]}',
          200,
        );
      });

      final service = RoadSnapRoutingService(
        client: mockClient,
        baseUrl: 'https://routing.kiloclaim.com.au',
        apiKey: 'secret-token',
      );

      final r1 = await service.calculateRoadDistanceKm(
        startLat: -37.81,
        startLon: 144.96,
        endLat: -37.85,
        endLon: 145.01,
      );
      final r2 = await service.calculateRoadDistanceKm(
        startLat: -37.81,
        startLon: 144.96,
        endLat: -37.85,
        endLon: 145.01,
      );

      expect(capturedUri?.host, equals('routing.kiloclaim.com.au'));
      expect(capturedAuth, equals('Bearer secret-token'));
      expect(r1.isRoadSnapped, isTrue);
      expect(r1.roadDistanceKm, equals(15.2));
      expect(r2.geometryPolyline, equals('abc_poly'));
      expect(callCount, equals(1), reason: 'Second identical call must hit cache');
    });
  });

  group('Mileage P1: WorkSchedule & Named Place Auto-Rules', () {
    test('WorkSchedule accurately checks weekday work hours & JSON round-trip', () {
      const schedule = WorkSchedule(
        enabled: true,
        workDays: {1, 2, 3, 4, 5},
        startHour: 6,
        startMinute: 30,
        endHour: 17,
        endMinute: 0,
      );

      // Monday 09:00 -> inside
      expect(schedule.isWithinWorkHours(DateTime(2026, 11, 2, 9, 0)), isTrue);
      // Monday 18:30 -> outside
      expect(schedule.isWithinWorkHours(DateTime(2026, 11, 2, 18, 30)), isFalse);
      // Sunday 10:00 -> outside
      expect(schedule.isWithinWorkHours(DateTime(2026, 11, 1, 10, 0)), isFalse);

      final restored = WorkSchedule.fromJson(schedule.toJson());
      expect(restored.enabled, isTrue);
      expect(restored.startHour, equals(6));
      expect(restored.startMinute, equals(30));
      expect(restored.workDays, equals({1, 2, 3, 4, 5}));
    });

    test('Personal Named Place rule flags Personal even during work hours', () {
      final school = JobSite(
        id: 'place_school',
        name: 'Primary School',
        address: '10 School Rd, Hawthorn VIC',
        latitude: -37.8200,
        longitude: 145.0300,
        placeRuleType: PlaceRuleType.personal,
      );
      final profile = const UserProfile(
        workSchedule: WorkSchedule(enabled: true),
      );
      final trip = Trip(
        id: 't_school',
        vehicleId: 'v1',
        distanceKm: 4.2,
        date: DateTime(2026, 11, 2, 8, 30), // Monday 8:30am
        endLat: -37.8200,
        endLng: 145.0300,
        purpose: '',
      );

      final assessment = TripConfidenceClassifier.assess(
        trip,
        context: TripClassificationContext(
          userProfile: profile,
          jobSites: [school],
        ),
      );

      expect(assessment.isHighConfidence, isFalse);
      expect(assessment.suggestedPurpose, contains('Personal'));
      expect(assessment.evidenceSignals, contains(ClassificationSignal.personalPoiDetected));
      expect(assessment.evidenceSignals, contains(ClassificationSignal.namedPlaceRuleMatched));
    });

    test('Work Hours + Saved Depot promotes non-home trip to 1-tap highConfidenceWork', () {
      final depot = JobSite(
        id: 'place_depot',
        name: 'Southbank Yard',
        address: '99 City Rd, Southbank VIC',
        latitude: -37.8250,
        longitude: 144.9650,
        placeRuleType: PlaceRuleType.depot,
      );
      final profile = const UserProfile(
        workSchedule: WorkSchedule(enabled: true),
      );
      final trip = Trip(
        id: 't_depot',
        vehicleId: 'v1',
        distanceKm: 9.5,
        date: DateTime(2026, 11, 2, 10, 15), // Monday 10:15am
        startLat: -37.8000,
        startLng: 144.9500,
        endLat: -37.8250,
        endLng: 144.9650,
        purpose: '',
      );

      final assessment = TripConfidenceClassifier.assess(
        trip,
        context: TripClassificationContext(
          userProfile: profile,
          jobSites: [depot],
        ),
      );

      expect(assessment.isHighConfidence, isTrue);
      expect(assessment.suggestedPurpose, equals('Depot Run (Southbank Yard)'));
      expect(assessment.evidenceSignals, contains(ClassificationSignal.withinWorkHours));
      expect(assessment.evidenceSignals, contains(ClassificationSignal.namedPlaceRuleMatched));
    });
  });

  group('Mileage P1: Odometer Dashboard OCR', () {
    test('extracts real odometer reading and ignores clock, temp, trip meter, and year', () {
      const dashText = '''
      17:42   24°C
      2026
      TRIP A 142.8 km
      RANGE 410 km
      ODO 84,612 km
      ''';

      final result = OdometerOcrService.extractFromText(
        dashText,
        lastKnownOdometerKm: 84200,
      );

      expect(result.hasReading, isTrue);
      expect(result.readingKm, equals(84612));
      expect(result.confidence, greaterThanOrEqualTo(0.8));
    });
  });
}
