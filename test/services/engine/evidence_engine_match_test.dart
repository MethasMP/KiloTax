import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/evidence/evidence_auto_match_engine.dart';

void main() {
  group('EvidenceAutoMatchEngine Corroboration Tests (INV-B01, INV-B02, INV-B04)', () {
    final tripTime = DateTime(2026, 11, 20, 10, 0);

    test('INV-B01 & INV-B02: corroborates expense within 15km and 4h of trip', () {
      final trip = Trip(
        id: 'trip_1',
        vehicleId: 'veh_1',
        date: tripTime,
        purpose: 'Client inspection',
        originLat: -33.8688,
        originLng: 151.2093,
        destLat: -33.8150,
        destLng: 151.0000,
      );
      final expense = VehicleExpense(
        id: 'exp_1',
        vehicleId: 'veh_1',
        amount: 95.0,
        category: ExpenseCategory.fuel,
        date: tripTime.add(const Duration(hours: 2)),
      );

      final singleMatch = EvidenceAutoMatchEngine.findBestCorroboratingTrip(
        expense: expense,
        candidateTrips: [trip],
        receiptLatitude: -33.8650,
        receiptLongitude: 151.2090,
      );

      expect(singleMatch, isNotNull);
      expect(singleMatch!.trip.id, equals('trip_1'));
      expect(singleMatch.linkKind, equals(EvidenceLinkKind.corroboration));
      expect(singleMatch.provenance, equals(EvidenceLinkProvenance.inferred));
      expect(singleMatch.confidenceScore, greaterThanOrEqualTo(0.50));
      expect(singleMatch.associationMethod, isNotEmpty);

      final batchMatches = EvidenceAutoMatchEngine.findCorroboratingTrips(
        expenses: [expense],
        trips: [trip],
        expenseCoords: {'exp_1': (lat: -33.8650, lng: 151.2090)},
      );
      expect(batchMatches, hasLength(1));
      expect(batchMatches.first.trip.id, equals('trip_1'));
      expect(batchMatches.first.linkKind, equals(EvidenceLinkKind.corroboration));
    });

    test('INV-B01: does NOT corroborate expense ~21km (>15km) from trip route', () {
      final trip = Trip(
        id: 'trip_1',
        vehicleId: 'veh_1',
        date: tripTime,
        purpose: 'Client inspection',
        originLat: -33.8688,
        originLng: 151.2093,
        destLat: -33.8688,
        destLng: 151.2093,
      );
      final farExpense = VehicleExpense(
        id: 'exp_far',
        vehicleId: 'veh_1',
        amount: 80.0,
        category: ExpenseCategory.fuel,
        date: tripTime.add(const Duration(hours: 1)),
      );

      final match = EvidenceAutoMatchEngine.findBestCorroboratingTrip(
        expense: farExpense,
        candidateTrips: [trip],
        receiptLatitude: -33.7000,
        receiptLongitude: 151.1000,
      );
      expect(match, isNull);

      final batchMatches = EvidenceAutoMatchEngine.findCorroboratingTrips(
        expenses: [farExpense],
        trips: [trip],
        expenseCoords: {'exp_far': (lat: -33.7000, lng: 151.1000)},
      );
      expect(batchMatches, isEmpty);
    });

    test('INV-B02: does NOT corroborate expense at trip.date + 5h (>4h)', () {
      final trip = Trip(
        id: 'trip_1',
        vehicleId: 'veh_1',
        date: tripTime,
        purpose: 'Client inspection',
        originLat: -33.8688,
        originLng: 151.2093,
        destLat: -33.8150,
        destLng: 151.0000,
      );
      final lateExpense = VehicleExpense(
        id: 'exp_late',
        vehicleId: 'veh_1',
        amount: 65.0,
        category: ExpenseCategory.fuel,
        date: tripTime.add(const Duration(hours: 5)),
      );

      final match = EvidenceAutoMatchEngine.findBestCorroboratingTrip(
        expense: lateExpense,
        candidateTrips: [trip],
        receiptLatitude: -33.8650,
        receiptLongitude: 151.2090,
      );
      expect(match, isNull);

      final batchMatches = EvidenceAutoMatchEngine.findCorroboratingTrips(
        expenses: [lateExpense],
        trips: [trip],
        expenseCoords: {'exp_late': (lat: -33.8650, lng: 151.2090)},
      );
      expect(batchMatches, isEmpty);
    });

    test('INV-B04: findCorroboratingTrips is idempotent with duplicate inputs', () {
      final trip = Trip(
        id: 'trip_1',
        vehicleId: 'veh_1',
        date: tripTime,
        purpose: 'Client inspection',
        originLat: -33.8688,
        originLng: 151.2093,
        destLat: -33.8150,
        destLng: 151.0000,
      );
      final expense = VehicleExpense(
        id: 'exp_1',
        vehicleId: 'veh_1',
        amount: 110.0,
        category: ExpenseCategory.fuel,
        date: tripTime.add(const Duration(hours: 1)),
      );
      final coords = {'exp_1': (lat: -33.8650, lng: 151.2090)};

      final matches1 = EvidenceAutoMatchEngine.findCorroboratingTrips(
        expenses: [expense, expense],
        trips: [trip, trip],
        expenseCoords: coords,
      );
      expect(matches1, hasLength(1));

      final matches2 = EvidenceAutoMatchEngine.findCorroboratingTrips(
        expenses: [expense],
        trips: [trip],
        expenseCoords: coords,
      );
      expect(matches2, hasLength(1));
      expect(matches1.first.trip.id, equals(matches2.first.trip.id));
      expect(matches1.first.confidenceScore, equals(matches2.first.confidenceScore));
      expect(matches1.first.associationMethod, equals(matches2.first.associationMethod));
    });
  });
}
