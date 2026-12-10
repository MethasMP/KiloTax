import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/evidence/evidence_auto_match_engine.dart';
import 'package:kiloclaim/services/storage/local_storage_service.dart';
import 'package:kiloclaim/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VehicleExpense capture coordinates serialization', () {
    test('round-trips captureLatitude and captureLongitude via JSON', () {
      final expense = VehicleExpense(
        id: 'exp_gps_1',
        vehicleId: 'veh_1',
        amount: 95.40,
        category: ExpenseCategory.fuel,
        date: DateTime(2026, 11, 10, 10, 30),
        captureLatitude: -33.8688,
        captureLongitude: 151.2093,
      );

      final json = expense.toJson();
      expect(json['captureLatitude'], -33.8688);
      expect(json['captureLongitude'], 151.2093);

      final decoded = VehicleExpense.fromJson(json);
      expect(decoded.captureLatitude, -33.8688);
      expect(decoded.captureLongitude, 151.2093);

      final copied = decoded.copyWith(captureLatitude: -37.8136);
      expect(copied.captureLatitude, -37.8136);
      expect(copied.captureLongitude, 151.2093);
    });

    test('falls back to null when coordinates are absent and coerces num values', () {
      final legacyJson = <String, dynamic>{
        'id': 'exp_legacy_1',
        'vehicleId': 'veh_1',
        'amount': 42.0,
        'category': 'fuel',
        'date': '2026-11-10T10:30:00.000',
      };

      final legacy = VehicleExpense.fromJson(legacyJson);
      expect(legacy.captureLatitude, isNull);
      expect(legacy.captureLongitude, isNull);

      final intCoordJson = <String, dynamic>{
        ...legacyJson,
        'id': 'exp_num_1',
        'captureLatitude': -34,
        'captureLongitude': 151,
      };
      final numDecoded = VehicleExpense.fromJson(intCoordJson);
      expect(numDecoded.captureLatitude, -34.0);
      expect(numDecoded.captureLongitude, 151.0);
    });
  });

  group('Spatial distance scoring activation with captureLatitude/captureLongitude', () {
    final tripDate = DateTime(2026, 11, 12, 8, 0);
    final workTrip = Trip(
      id: 'trip_geo_1',
      vehicleId: 'veh_ute_1',
      date: tripDate,
      distanceKm: 18.0,
      startOdometer: 10000,
      endOdometer: 10018,
      classification: TripClassification.business,
      purpose: 'Client site visit',
      startLat: -33.8688,
      startLng: 151.2093,
      endLat: -33.9100,
      endLng: 151.1900,
    );

    test('findBestCorroboratingTrip activates 300m fuel GPS boost when capture coordinates are present', () {
      // 2 hours after the trip: without GPS this falls outside the 30-min temporal-only window
      final fuelWithoutGps = VehicleExpense(
        id: 'exp_fuel_no_gps',
        vehicleId: 'veh_ute_1',
        amount: 88.0,
        category: ExpenseCategory.fuel,
        date: tripDate.add(const Duration(hours: 2)),
      );

      expect(
        EvidenceAutoMatchEngine.findBestCorroboratingTrip(
          expense: fuelWithoutGps,
          candidateTrips: [workTrip],
          receiptLatitude: fuelWithoutGps.captureLatitude,
          receiptLongitude: fuelWithoutGps.captureLongitude,
        ),
        isNull,
      );

      // Same timestamp, but with capture coordinates ~55m from trip endLat/endLng
      final fuelWithGps = fuelWithoutGps.copyWith(
        captureLatitude: -33.9104,
        captureLongitude: 151.1904,
      );

      final match = EvidenceAutoMatchEngine.findBestCorroboratingTrip(
        expense: fuelWithGps,
        candidateTrips: [workTrip],
        receiptLatitude: fuelWithGps.captureLatitude,
        receiptLongitude: fuelWithGps.captureLongitude,
      );

      expect(match, isNotNull);
      expect(match!.trip.id, equals('trip_geo_1'));
      expect(match.linkKind, equals(EvidenceLinkKind.corroboration));
      expect(match.associationMethod, equals('fuel_terminal_corroboration'));
      expect(match.confidenceScore, equals(0.95));
      expect(match.distanceKm, lessThan(0.3));
    });

    test('findCorroboratingTrips enforces 15km spatial bound when capture coordinates are passed', () {
      // Within 10 mins, but >25km away from trip start/end coordinates
      final distantFuel = VehicleExpense(
        id: 'exp_fuel_far',
        vehicleId: 'veh_ute_1',
        amount: 75.0,
        category: ExpenseCategory.fuel,
        date: tripDate.add(const Duration(minutes: 10)),
        captureLatitude: -33.7000,
        captureLongitude: 151.0000,
      );

      final matches = EvidenceAutoMatchEngine.findCorroboratingTrips(
        expenses: [distantFuel],
        trips: [workTrip],
        expenseCoords: {
          distantFuel.id: (
            lat: distantFuel.captureLatitude!,
            lng: distantFuel.captureLongitude!,
          ),
        },
      );

      expect(matches, isEmpty);
    });

    test('findBestMatchingTrip uses spatial distance scoring when receiptLatitude/Longitude are provided', () {
      final tollTime = tripDate.add(const Duration(minutes: 60));
      final closeParking = VehicleExpense(
        id: 'exp_park_close',
        vehicleId: 'veh_ute_1',
        amount: 22.0,
        category: ExpenseCategory.tollsParking,
        date: tollTime,
        captureLatitude: -33.9102,
        captureLongitude: 151.1902,
      );
      final farParking = closeParking.copyWith(
        id: 'exp_park_far',
        captureLatitude: -33.8000, // >10km from both trip endpoints
        captureLongitude: 151.0500,
      );

      final closeMatch = EvidenceAutoMatchEngine.findBestMatchingTrip(
        expense: closeParking,
        candidateTrips: [workTrip],
        receiptLatitude: closeParking.captureLatitude,
        receiptLongitude: closeParking.captureLongitude,
      );
      final farMatch = EvidenceAutoMatchEngine.findBestMatchingTrip(
        expense: farParking,
        candidateTrips: [workTrip],
        receiptLatitude: farParking.captureLatitude,
        receiptLongitude: farParking.captureLongitude,
      );

      expect(closeMatch, isNotNull);
      expect(closeMatch!.distanceKm, greaterThan(0.0));
      expect(closeMatch.distanceKm, lessThan(0.1));
      // Without spatial score (far > 8km -> spatialScore=0.0), combined = 0.75 * 0.6 * 1.15 = 0.5175 < 0.60 -> null
      expect(farMatch, isNull);
    });
  });

  group('AppState silent corroboration auto-linking', () {
    late AppState appState;

    final vehicle = Vehicle(
      id: 'veh_corrob_1',
      make: 'Ford',
      model: 'Ranger',
      regoPlate: 'UTL-999',
      vehicleType: VehicleType.ute,
      taxMethod: TaxMethod.logbook,
      initialOdometer: 20000,
    );

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final storage = await LocalStorageService.init();
      appState = AppState(storageService: storage);
      await appState.init();
      await appState.addVehicle(vehicle);
    });

    tearDown(() {
      appState.dispose();
    });

    test('silently links fuel receipt as corroboration on recordExpense without mutating 2-bucket links', () {
      final tripDate = DateTime(2026, 11, 15, 11, 0);
      final businessTrip = Trip(
        id: 'trip_bus_1',
        vehicleId: vehicle.id,
        date: tripDate,
        distanceKm: 24.0,
        startOdometer: 20000,
        endOdometer: 20024,
        classification: TripClassification.business,
        taxMethod: TaxMethod.logbook,
        purpose: 'Switchboard upgrade - Parramatta',
        startLat: -33.8688,
        startLng: 151.2093,
        endLat: -33.8150,
        endLng: 151.0011,
      );
      appState.recordTrip(businessTrip);

      final fuelExpense = VehicleExpense(
        id: 'exp_fuel_corrob_1',
        vehicleId: vehicle.id,
        amount: 112.50,
        category: ExpenseCategory.fuel,
        date: tripDate.add(const Duration(minutes: 15)),
        supplier: 'BP Parramatta',
        captureLatitude: -33.8153, // ~35m from endLat/endLng
        captureLongitude: 151.0014,
      );
      appState.recordExpense(fuelExpense);

      final savedExpense =
          appState.expenses.firstWhere((e) => e.id == 'exp_fuel_corrob_1');
      final savedTrip =
          appState.trips.firstWhere((t) => t.id == 'trip_bus_1');

      // Pure 2-bucket invariant: fuel must NOT set linkedTripId or linkedExpenseIds
      expect(savedExpense.linkedTripId, isNull);
      expect(savedTrip.linkedExpenseIds, isEmpty);

      // Corroboration link created silently on the trip
      final corrobLinks = savedTrip.evidenceLinks
          .where((l) => l.linkKind == EvidenceLinkKind.corroboration)
          .toList();
      expect(corrobLinks, hasLength(1));
      expect(corrobLinks.first.expenseId, equals('exp_fuel_corrob_1'));
      expect(corrobLinks.first.provenance, equals(EvidenceLinkProvenance.inferred));
      expect(corrobLinks.first.confidenceScore, equals(0.99));
      expect(corrobLinks.first.associationMethod, equals('fuel_terminal_corroboration'));
    });

    test('silently links corroboration when trip is recorded after fuel expense', () {
      final tripDate = DateTime(2026, 11, 16, 14, 0);
      final fuelExpense = VehicleExpense(
        id: 'exp_fuel_first',
        vehicleId: vehicle.id,
        amount: 90.0,
        category: ExpenseCategory.fuel,
        date: tripDate.add(const Duration(hours: 1, minutes: 30)),
        captureLatitude: -33.8500,
        captureLongitude: 151.1500,
      );
      appState.recordExpense(fuelExpense);

      final laterTrip = Trip(
        id: 'trip_later_1',
        vehicleId: vehicle.id,
        date: tripDate,
        distanceKm: 12.0,
        startOdometer: 20024,
        endOdometer: 20036,
        classification: TripClassification.business,
        taxMethod: TaxMethod.logbook,
        purpose: 'Site inspection',
        startLat: -33.8600,
        startLng: 151.1600,
        endLat: -33.8502,
        endLng: 151.1502,
      );
      appState.recordTrip(laterTrip);

      final savedTrip =
          appState.trips.firstWhere((t) => t.id == 'trip_later_1');
      final savedExpense =
          appState.expenses.firstWhere((e) => e.id == 'exp_fuel_first');

      expect(savedExpense.linkedTripId, isNull);
      expect(savedTrip.linkedExpenseIds, isEmpty);
      expect(savedTrip.evidenceLinks, hasLength(1));
      expect(savedTrip.evidenceLinks.first.expenseId, equals('exp_fuel_first'));
      expect(
        savedTrip.evidenceLinks.first.linkKind,
        equals(EvidenceLinkKind.corroboration),
      );
      expect(
        savedTrip.evidenceLinks.first.provenance,
        equals(EvidenceLinkProvenance.inferred),
      );
    });
  });
}
