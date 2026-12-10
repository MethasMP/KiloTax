import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/evidence/evidence_auto_match_engine.dart';

void main() {
  group('EvidenceAutoMatchEngine Tests (Evidence Graph Async Linking)', () {
    final now = DateTime(2026, 10, 28, 14, 0); // 2:00 PM

    final workTrip = Trip(
      id: 'trip_work_1',
      vehicleId: 'veh_ute_1',
      date: now.subtract(const Duration(minutes: 30)), // 1:30 PM
      distanceKm: 4.5,
      purpose: 'Client Consultation',
    );

    test('Correlates direct travel expense captured 30 minutes after trip near destination', () {
      final tollExpense = VehicleExpense(
        id: 'exp_toll_1',
        vehicleId: 'veh_ute_1',
        amount: 14.50,
        category: ExpenseCategory.tollsParking,
        date: now, // 2:00 PM (30 mins after trip)
      );

      final match = EvidenceAutoMatchEngine.findBestMatchingTrip(
        expense: tollExpense,
        candidateTrips: [workTrip],
        receiptLatitude: -33.8570, // Parking near destination (~200m away)
        receiptLongitude: 151.2150,
        tripLatitude: -33.8568,
        tripLongitude: 151.2153,
      );

      expect(match, isNotNull);
      expect(match!.trip.id, equals('trip_work_1'));
      expect(match.confidenceScore, greaterThanOrEqualTo(0.85));
      expect(match.matchReason, contains('Matched work trip'));
    });

    test('Enforces ATO 2-Bucket Rule by keeping pooled fuel expenses unlinked', () {
      final fuelExpense = VehicleExpense(
        id: 'exp_fuel_1',
        vehicleId: 'veh_ute_1',
        amount: 85.50,
        category: ExpenseCategory.fuel,
        date: now,
      );

      final match = EvidenceAutoMatchEngine.findBestMatchingTrip(
        expense: fuelExpense,
        candidateTrips: [workTrip],
        receiptLatitude: -33.8570,
        receiptLongitude: 151.2150,
        tripLatitude: -33.8568,
        tripLongitude: 151.2153,
      );

      expect(match, isNull);
    });

    test('Rejects match when time difference exceeds 4 hours', () {
      final oldExpense = VehicleExpense(
        id: 'exp_toll_old',
        vehicleId: 'veh_ute_1',
        amount: 50.0,
        category: ExpenseCategory.tollsParking,
        date: now.subtract(const Duration(hours: 6)),
      );

      final match = EvidenceAutoMatchEngine.findBestMatchingTrip(
        expense: oldExpense,
        candidateTrips: [workTrip],
      );

      expect(match, isNull);
    });

    test('Rejects match when vehicleId does not match', () {
      final differentVehicleExpense = VehicleExpense(
        id: 'exp_toll_other',
        vehicleId: 'veh_personal_sedan',
        amount: 90.0,
        category: ExpenseCategory.tollsParking,
        date: now,
      );

      final match = EvidenceAutoMatchEngine.findBestMatchingTrip(
        expense: differentVehicleExpense,
        candidateTrips: [workTrip],
      );

      expect(match, isNull);
    });

    test('Ignores soft-deleted trips and deleted or vault-only expenses', () {
      final deletedTrip = Trip(
        id: 'trip_deleted_1',
        vehicleId: 'veh_ute_1',
        date: now.subtract(const Duration(minutes: 15)),
        distanceKm: 6.0,
        purpose: 'Client Visit',
        deletedAt: now,
      );
      final tollExpense = VehicleExpense(
        id: 'exp_toll_active',
        vehicleId: 'veh_ute_1',
        amount: 14.50,
        category: ExpenseCategory.tollsParking,
        date: now,
      );

      expect(
        EvidenceAutoMatchEngine.findBestMatchingTrip(
          expense: tollExpense,
          candidateTrips: [deletedTrip],
        ),
        isNull,
      );

      final deletedExpense = VehicleExpense(
        id: 'exp_toll_del',
        vehicleId: 'veh_ute_1',
        amount: 14.50,
        category: ExpenseCategory.tollsParking,
        date: now,
        deletedAt: now,
      );
      final vaultExpense = VehicleExpense(
        id: 'exp_toll_vault',
        vehicleId: 'veh_ute_1',
        amount: 14.50,
        category: ExpenseCategory.tollsParking,
        date: now,
        isVaultOnly: true,
      );

      expect(
        EvidenceAutoMatchEngine.findBestMatchingTrip(
          expense: deletedExpense,
          candidateTrips: [workTrip],
        ),
        isNull,
      );
      expect(
        EvidenceAutoMatchEngine.findBestMatchingTrip(
          expense: vaultExpense,
          candidateTrips: [workTrip],
        ),
        isNull,
      );
    });

    test('Respects configurable EvidenceMatchConfig thresholds (urban vs regional)', () {
      // 3 hours apart: combinedScore < 0.60 under urban (4h), >= 0.60 under regional (8h)
      final regionalToll = VehicleExpense(
        id: 'exp_toll_regional',
        vehicleId: 'veh_ute_1',
        amount: 22.0,
        category: ExpenseCategory.tollsParking,
        date: workTrip.date.subtract(const Duration(hours: 3)),
      );

      final urbanMatch = EvidenceAutoMatchEngine.findBestMatchingTrip(
        expense: regionalToll,
        candidateTrips: [workTrip],
        config: EvidenceMatchConfig.urban,
      );
      expect(urbanMatch, isNull);

      final regionalMatch = EvidenceAutoMatchEngine.findBestMatchingTrip(
        expense: regionalToll,
        candidateTrips: [workTrip],
        config: EvidenceMatchConfig.regional,
      );
      expect(regionalMatch, isNotNull);
      expect(regionalMatch!.trip.id, equals('trip_work_1'));

      // Fuel corroboration 45 mins after trip: outside urban 30m window without GPS,
      // but within regional 60m fuelStopTemporalWindow.
      final regionalFuel = VehicleExpense(
        id: 'exp_fuel_regional',
        vehicleId: 'veh_ute_1',
        amount: 95.0,
        category: ExpenseCategory.fuel,
        date: workTrip.date.add(const Duration(minutes: 45)),
      );

      expect(
        EvidenceAutoMatchEngine.findBestCorroboratingTrip(
          expense: regionalFuel,
          candidateTrips: [workTrip],
          config: EvidenceMatchConfig.urban,
        ),
        isNull,
      );
      final regionalFuelMatch =
          EvidenceAutoMatchEngine.findBestCorroboratingTrip(
        expense: regionalFuel,
        candidateTrips: [workTrip],
        config: EvidenceMatchConfig.regional,
      );
      expect(regionalFuelMatch, isNotNull);
      expect(regionalFuelMatch!.linkKind, equals(EvidenceLinkKind.corroboration));
    });

    test('evaluateCorroboration explicitly distinguishes uncorroborated receipts', () {
      final matchedFuel = VehicleExpense(
        id: 'exp_fuel_ok',
        vehicleId: 'veh_ute_1',
        amount: 80.0,
        category: ExpenseCategory.fuel,
        date: workTrip.date.add(const Duration(minutes: 10)),
      );
      final unmatchedFuel = VehicleExpense(
        id: 'exp_fuel_far',
        vehicleId: 'veh_ute_1',
        amount: 70.0,
        category: ExpenseCategory.fuel,
        date: workTrip.date.subtract(const Duration(hours: 10)),
      );
      final regoExpense = VehicleExpense(
        id: 'exp_rego',
        vehicleId: 'veh_ute_1',
        amount: 900.0,
        category: ExpenseCategory.rego,
        date: workTrip.date,
      );
      final otherNoGps = VehicleExpense(
        id: 'exp_other_nogps',
        vehicleId: 'veh_ute_1',
        amount: 40.0,
        category: ExpenseCategory.otherBusiness,
        date: workTrip.date,
      );

      final assessments = EvidenceAutoMatchEngine.evaluateCorroboration(
        expenses: [matchedFuel, unmatchedFuel, regoExpense, otherNoGps],
        trips: [workTrip],
      );

      expect(assessments, hasLength(4));

      final ok = assessments.firstWhere((a) => a.expense.id == 'exp_fuel_ok');
      expect(ok.isCorroborated, isTrue);
      expect(ok.status, equals(CorroborationStatus.corroborated));
      expect(ok.match, isNotNull);
      expect(ok.reason, equals('corroborated'));

      final far = assessments.firstWhere((a) => a.expense.id == 'exp_fuel_far');
      expect(far.isUncorroborated, isTrue);
      expect(far.status, equals(CorroborationStatus.uncorroborated));
      expect(far.match, isNull);
      expect(far.reason, equals('no_matching_trip_within_thresholds'));

      final rego = assessments.firstWhere((a) => a.expense.id == 'exp_rego');
      expect(rego.isUncorroborated, isTrue);
      expect(rego.reason, equals('ineligible_category'));

      final noGps =
          assessments.firstWhere((a) => a.expense.id == 'exp_other_nogps');
      expect(noGps.isUncorroborated, isTrue);
      expect(noGps.reason, equals('missing_gps_for_other_business'));
    });
  });
}
