import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/evidence/evidence_auto_match_engine.dart';

void main() {
  group('Evidence Corroboration & Provenance Tests', () {
    final now = DateTime(2026, 11, 20, 14, 0);

    final workTrip = Trip(
      id: 'trip_work_1',
      vehicleId: 'ute_1',
      date: now,
      distanceKm: 18.0,
      purpose: 'Switchboard upgrade',
      originAddress: 'Depot Alexandria',
      destinationAddress: '45 King St, Sydney',
      startLat: -33.9060,
      startLng: 151.1950,
      endLat: -33.8688,
      endLng: 151.2093,
      classification: TripClassification.business,
    );

    test('findBestMatchingTrip still returns null for fuel and maintenance (2-bucket preserved)', () {
      final fuel = VehicleExpense(
        id: 'exp_fuel',
        vehicleId: 'ute_1',
        amount: 120.0,
        category: ExpenseCategory.fuel,
        date: now,
      );
      final maintenance = VehicleExpense(
        id: 'exp_service',
        vehicleId: 'ute_1',
        amount: 480.0,
        category: ExpenseCategory.maintenanceTyres,
        date: now,
      );

      expect(
        EvidenceAutoMatchEngine.findBestMatchingTrip(
          expense: fuel,
          candidateTrips: [workTrip],
          receiptLatitude: -33.8688,
          receiptLongitude: 151.2093,
        ),
        isNull,
      );
      expect(
        EvidenceAutoMatchEngine.findBestMatchingTrip(
          expense: maintenance,
          candidateTrips: [workTrip],
          receiptLatitude: -33.8688,
          receiptLongitude: 151.2093,
        ),
        isNull,
      );
    });

    test('findBestCorroboratingTrip matches fuel within 300m / +-30m and rejects personal trips', () {
      final fuel = VehicleExpense(
        id: 'exp_fuel_near',
        vehicleId: 'ute_1',
        amount: 95.0,
        category: ExpenseCategory.fuel,
        date: now.add(const Duration(minutes: 15)),
      );

      final personalTrip = Trip(
        id: 'trip_personal',
        vehicleId: 'ute_1',
        date: now,
        distanceKm: 10.0,
        purpose: 'Weekend groceries',
        endLat: -33.8688,
        endLng: 151.2093,
        classification: TripClassification.personal,
      );

      expect(
        EvidenceAutoMatchEngine.findBestCorroboratingTrip(
          expense: fuel,
          candidateTrips: [personalTrip],
          receiptLatitude: -33.8690,
          receiptLongitude: 151.2095,
        ),
        isNull,
      );

      final match = EvidenceAutoMatchEngine.findBestCorroboratingTrip(
        expense: fuel,
        candidateTrips: [personalTrip, workTrip],
        receiptLatitude: -33.8690,
        receiptLongitude: 151.2095,
      );

      expect(match, isNotNull);
      expect(match!.trip.id, equals('trip_work_1'));
      expect(match.linkKind, equals(EvidenceLinkKind.corroboration));
      expect(match.provenance, equals(EvidenceLinkProvenance.inferred));
      expect(match.confidenceScore, equals(0.99));
      expect(match.associationMethod, equals('fuel_terminal_corroboration'));
    });

    test('TripEvidenceLink backward-compatible fromJson and round-trip serialization', () {
      final legacyManual = TripEvidenceLink.fromJson({
        'id': 'lnk_legacy_manual',
        'tripId': 'trip_1',
        'expenseId': 'exp_1',
        'associationMethod': 'manual_user',
        'linkedAt': '2026-11-20T14:00:00.000',
      });
      expect(legacyManual.linkKind, equals(EvidenceLinkKind.deduction));
      expect(legacyManual.provenance, equals(EvidenceLinkProvenance.confirmed));

      final legacyInferred = TripEvidenceLink.fromJson({
        'id': 'lnk_legacy_auto',
        'trip_id': 'trip_2',
        'expense_id': 'exp_2',
        'association_method': 'spatial_temporal_proximity',
      });
      expect(legacyInferred.linkKind, equals(EvidenceLinkKind.deduction));
      expect(legacyInferred.provenance, equals(EvidenceLinkProvenance.inferred));

      final corroborationLink = TripEvidenceLink(
        id: 'lnk_corr',
        tripId: 'trip_1',
        expenseId: 'exp_fuel',
        confidenceScore: 0.95,
        associationMethod: 'fuel_terminal_corroboration',
        linkKind: EvidenceLinkKind.corroboration,
        provenance: EvidenceLinkProvenance.inferred,
        linkedAt: now,
      );

      final roundTripped = TripEvidenceLink.fromJson(corroborationLink.toJson());
      expect(roundTripped.id, equals('lnk_corr'));
      expect(roundTripped.tripId, equals('trip_1'));
      expect(roundTripped.expenseId, equals('exp_fuel'));
      expect(roundTripped.confidenceScore, equals(0.95));
      expect(roundTripped.associationMethod, equals('fuel_terminal_corroboration'));
      expect(roundTripped.linkKind, equals(EvidenceLinkKind.corroboration));
      expect(roundTripped.provenance, equals(EvidenceLinkProvenance.inferred));
      expect(roundTripped.linkedAt, equals(now));
    });

    test('linkBidirectionally and unlinkBidirectionally are idempotent and isolate corroboration links', () {
      final toolsExpense = VehicleExpense(
        id: 'exp_tools_1',
        vehicleId: 'ute_1',
        amount: 210.0,
        category: ExpenseCategory.toolsMaterials,
        date: now,
      );
      final fuelExpense = VehicleExpense(
        id: 'exp_fuel_1',
        vehicleId: 'ute_1',
        amount: 88.0,
        category: ExpenseCategory.fuel,
        date: now,
      );

      // 1. Inferred deduction link
      final inferredResult = EvidenceAutoMatchEngine.linkBidirectionally(
        expense: toolsExpense,
        trip: workTrip,
        linkKind: EvidenceLinkKind.deduction,
        provenance: EvidenceLinkProvenance.inferred,
        associationMethod: 'trade_poi_match',
        confidenceScore: 0.98,
      );
      expect(inferredResult.updatedExpense.linkedTripId, equals(workTrip.id));
      expect(inferredResult.updatedTrip.linkedExpenseIds, equals(['exp_tools_1']));
      expect(inferredResult.updatedTrip.evidenceLinks, hasLength(1));
      expect(
        inferredResult.updatedTrip.evidenceLinks.first.provenance,
        equals(EvidenceLinkProvenance.inferred),
      );

      // 2. Confirm same deduction link -> updates provenance without duplicate TripEvidenceLink
      final confirmedResult = EvidenceAutoMatchEngine.linkBidirectionally(
        expense: inferredResult.updatedExpense,
        trip: inferredResult.updatedTrip,
        linkKind: EvidenceLinkKind.deduction,
        provenance: EvidenceLinkProvenance.confirmed,
      );
      expect(confirmedResult.updatedTrip.linkedExpenseIds, equals(['exp_tools_1']));
      expect(confirmedResult.updatedTrip.evidenceLinks, hasLength(1));
      expect(
        confirmedResult.updatedTrip.evidenceLinks.first.provenance,
        equals(EvidenceLinkProvenance.confirmed),
      );
      expect(
        confirmedResult.updatedTrip.evidenceLinks.first.associationMethod,
        equals('manual_user'),
      );

      // 3. Corroboration link for fuel does NOT mutate linkedTripId or linkedExpenseIds
      final corrResult = EvidenceAutoMatchEngine.linkBidirectionally(
        expense: fuelExpense,
        trip: confirmedResult.updatedTrip,
        linkKind: EvidenceLinkKind.corroboration,
        provenance: EvidenceLinkProvenance.inferred,
        associationMethod: 'fuel_terminal_corroboration',
        confidenceScore: 0.99,
      );
      expect(corrResult.updatedExpense.linkedTripId, isNull);
      expect(corrResult.updatedTrip.linkedExpenseIds, equals(['exp_tools_1']));
      expect(corrResult.updatedTrip.evidenceLinks, hasLength(2));

      // 4. Unlink only corroboration keeps deduction link intact
      final unlinkedCorr = EvidenceAutoMatchEngine.unlinkBidirectionally(
        expense: corrResult.updatedExpense,
        trip: corrResult.updatedTrip,
        linkKind: EvidenceLinkKind.corroboration,
      );
      expect(unlinkedCorr.updatedTrip.linkedExpenseIds, equals(['exp_tools_1']));
      expect(unlinkedCorr.updatedTrip.evidenceLinks, hasLength(1));
      expect(
        unlinkedCorr.updatedTrip.evidenceLinks.first.linkKind,
        equals(EvidenceLinkKind.deduction),
      );

      // 5. Unlink deduction clears linkedTripId, linkedExpenseIds, and deduction link
      final unlinkedDeduction = EvidenceAutoMatchEngine.unlinkBidirectionally(
        expense: confirmedResult.updatedExpense,
        trip: unlinkedCorr.updatedTrip,
        linkKind: EvidenceLinkKind.deduction,
      );
      expect(unlinkedDeduction.updatedExpense.linkedTripId, isNull);
      expect(unlinkedDeduction.updatedTrip.linkedExpenseIds, isEmpty);
      expect(unlinkedDeduction.updatedTrip.evidenceLinks, isEmpty);
    });
  });
}
