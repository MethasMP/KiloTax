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

  group('Evidence Auto-Match Receipt Ingestion Integration Tests', () {
    late AppState appState;
    final primaryVehicle = Vehicle(
      id: 'veh_hilux_01',
      make: 'Toyota',
      model: 'Hilux',
      regoPlate: 'TRD-889',
      vehicleType: VehicleType.ute,
      taxMethod: TaxMethod.logbook,
    );

    final tripTime = DateTime(2026, 10, 24, 10, 30);
    final candidateTrip = Trip(
      id: 'trip_site_visit_1',
      vehicleId: 'veh_hilux_01',
      date: tripTime,
      distanceKm: 18.5,
      purpose: 'Emergency Plumbing Repair',
      classification: TripClassification.business,
      taxMethod: TaxMethod.logbook,
    );

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final storage = await LocalStorageService.init();
      appState = AppState(storageService: storage);
      await appState.init();
      await appState.addVehicle(primaryVehicle);
      appState.recordTrip(candidateTrip);
    });

    test('Ingested receipt automatically finds and binds to candidate work trip within time window', () {
      final receiptTime = tripTime.add(const Duration(minutes: 25)); // 10:55 AM
      final scannedExpense = VehicleExpense(
        id: 'exp_bunnings_01',
        vehicleId: 'veh_hilux_01',
        amount: 142.80,
        category: ExpenseCategory.toolsMaterials,
        date: receiptTime,
        notes: 'Bunnings Trade Supplies',
      );

      final match = EvidenceAutoMatchEngine.findBestMatchingTrip(
        expense: scannedExpense,
        candidateTrips: appState.trips,
      );

      expect(match, isNotNull);
      expect(match!.trip.id, equals('trip_site_visit_1'));
      expect(match.matchReason, contains('Matched work trip'));

      // Link in AppState when expense is committed
      final committedExpense = scannedExpense.copyWith(
        linkedTripId: match.trip.id,
      );
      appState.recordExpense(committedExpense);

      // Verify bidirectional linkage in AppState
      final storedExpense = appState.expenses.firstWhere((e) => e.id == 'exp_bunnings_01');
      expect(storedExpense.linkedTripId, equals('trip_site_visit_1'));

      final storedTrip = appState.trips.firstWhere((t) => t.id == 'trip_site_visit_1');
      expect(storedTrip.linkedExpenseIds, contains('exp_bunnings_01'));
      expect(
        storedTrip.evidenceLinks.any((l) =>
            l.expenseId == 'exp_bunnings_01' &&
            l.linkKind == EvidenceLinkKind.deduction &&
            l.provenance == EvidenceLinkProvenance.confirmed),
        isTrue,
      );
    });

    test('User can unlink expense or change linked trip seamlessly in AppState', () {
      final trip2 = Trip(
        id: 'trip_site_visit_2',
        vehicleId: 'veh_hilux_01',
        date: tripTime.add(const Duration(hours: 1)),
        distanceKm: 12.0,
        purpose: 'Follow-up Inspection',
        classification: TripClassification.business,
        taxMethod: TaxMethod.logbook,
      );
      appState.recordTrip(trip2);

      final expense = VehicleExpense(
        id: 'exp_fuel_01',
        vehicleId: 'veh_hilux_01',
        amount: 88.00,
        category: ExpenseCategory.fuel,
        date: tripTime.add(const Duration(minutes: 15)),
        linkedTripId: 'trip_site_visit_1',
      );
      appState.recordExpense(expense);

      // Verify initial link
      final initialTrip1 = appState.trips.firstWhere((t) => t.id == 'trip_site_visit_1');
      expect(initialTrip1.linkedExpenseIds, contains('exp_fuel_01'));
      expect(
        initialTrip1.evidenceLinks.any((l) =>
            l.expenseId == 'exp_fuel_01' &&
            l.linkKind == EvidenceLinkKind.deduction &&
            l.provenance == EvidenceLinkProvenance.confirmed),
        isTrue,
      );

      // 1. Change linked trip to trip2
      appState.linkExpenseToTrip(expenseId: 'exp_fuel_01', tripId: 'trip_site_visit_2');
      expect(appState.expenses.firstWhere((e) => e.id == 'exp_fuel_01').linkedTripId,
          equals('trip_site_visit_2'));
      final updatedTrip1 = appState.trips.firstWhere((t) => t.id == 'trip_site_visit_1');
      final updatedTrip2 = appState.trips.firstWhere((t) => t.id == 'trip_site_visit_2');
      expect(updatedTrip1.linkedExpenseIds, isNot(contains('exp_fuel_01')));
      expect(
        updatedTrip1.evidenceLinks.where((l) =>
            l.expenseId == 'exp_fuel_01' &&
            l.linkKind == EvidenceLinkKind.deduction),
        isEmpty,
      );
      expect(updatedTrip2.linkedExpenseIds, contains('exp_fuel_01'));
      expect(
        updatedTrip2.evidenceLinks.where((l) =>
            l.expenseId == 'exp_fuel_01' &&
            l.linkKind == EvidenceLinkKind.deduction &&
            l.provenance == EvidenceLinkProvenance.confirmed),
        hasLength(1),
      );

      // 2. Unlink expense
      appState.unlinkExpenseFromTrip(expenseId: 'exp_fuel_01');
      expect(appState.expenses.firstWhere((e) => e.id == 'exp_fuel_01').linkedTripId, isNull);
      final unlinkedTrip2 = appState.trips.firstWhere((t) => t.id == 'trip_site_visit_2');
      expect(unlinkedTrip2.linkedExpenseIds, isNot(contains('exp_fuel_01')));
      expect(unlinkedTrip2.evidenceLinks.where((l) => l.expenseId == 'exp_fuel_01'), isEmpty);
    });

    test('Corroboration linking and deleteExpense cascade maintain evidenceLinks invariants', () {
      final fuelExpense = VehicleExpense(
        id: 'exp_fuel_corr_01',
        vehicleId: 'veh_hilux_01',
        amount: 95.00,
        category: ExpenseCategory.fuel,
        date: tripTime.add(const Duration(minutes: 10)),
      );
      appState.recordExpense(fuelExpense);

      appState.linkExpenseToTrip(
        expenseId: 'exp_fuel_corr_01',
        tripId: 'trip_site_visit_1',
        linkKind: EvidenceLinkKind.corroboration,
        provenance: EvidenceLinkProvenance.inferred,
        confidenceScore: 0.91,
      );

      final storedFuel = appState.expenses.firstWhere((e) => e.id == 'exp_fuel_corr_01');
      final tripWithCorr = appState.trips.firstWhere((t) => t.id == 'trip_site_visit_1');
      expect(storedFuel.linkedTripId, isNull);
      expect(tripWithCorr.linkedExpenseIds, isNot(contains('exp_fuel_corr_01')));
      expect(
        tripWithCorr.evidenceLinks.where((l) =>
            l.expenseId == 'exp_fuel_corr_01' &&
            l.linkKind == EvidenceLinkKind.corroboration &&
            l.provenance == EvidenceLinkProvenance.inferred &&
            l.confidenceScore == 0.91),
        hasLength(1),
      );

      final materialsExpense = VehicleExpense(
        id: 'exp_materials_del_01',
        vehicleId: 'veh_hilux_01',
        amount: 45.00,
        category: ExpenseCategory.toolsMaterials,
        date: tripTime.add(const Duration(minutes: 20)),
      );
      appState.recordExpense(materialsExpense);
      appState.linkExpenseToTrip(
        expenseId: 'exp_materials_del_01',
        tripId: 'trip_site_visit_1',
      );
      expect(
        appState.trips.firstWhere((t) => t.id == 'trip_site_visit_1').linkedExpenseIds,
        contains('exp_materials_del_01'),
      );

      appState.deleteExpense('exp_materials_del_01');
      appState.deleteExpense('exp_fuel_corr_01');

      final cleanedTrip = appState.trips.firstWhere((t) => t.id == 'trip_site_visit_1');
      expect(cleanedTrip.linkedExpenseIds, isNot(contains('exp_materials_del_01')));
      expect(cleanedTrip.evidenceLinks.where((l) => l.expenseId == 'exp_materials_del_01'), isEmpty);
      expect(cleanedTrip.evidenceLinks.where((l) => l.expenseId == 'exp_fuel_corr_01'), isEmpty);
    });
  });
}
