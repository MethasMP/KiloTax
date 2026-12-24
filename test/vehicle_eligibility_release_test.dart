import 'package:shared_preferences/shared_preferences.dart';
import 'package:kiloclaim/services/storage/local_storage_service.dart';
import 'package:kiloclaim/ui/screens/cpk/cpk_trip_entry_screen.dart';
import 'package:kiloclaim/services/evidence/passive_trip_ingestion_service.dart';
import 'package:kiloclaim/ui/screens/trips/weekly_swipe_review_screen.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/constants/app_constants.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/engine/evidence_review_service.dart';
import 'package:kiloclaim/services/engine/tax_pack_builder.dart';
import 'package:kiloclaim/services/engine/tax_calculator_service.dart';
import 'package:kiloclaim/services/vehicle/australian_vehicle_catalog.dart';
import 'package:kiloclaim/services/vehicle/vehicle_classification_engine.dart';
import 'package:kiloclaim/services/vehicle/vehicle_lookup_service.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/logbook/logbook_setup_screen.dart';
import 'package:kiloclaim/ui/screens/vehicle/vehicle_setup_flow.dart';
import 'package:kiloclaim/ui/widgets/tactile_primary_button.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, dynamic> catalog;
  setUpAll(() async {
    catalog = jsonDecode(
            await rootBundle.loadString(VehicleLookupService.bundledAsset))
        as Map<String, dynamic>;
  });
  Vehicle vehicle(
          {double? payload,
          int? seats,
          TaxMethod method = TaxMethod.logbook,
          VehicleType type = VehicleType.van}) =>
      Vehicle(
          id: 'fixture',
          make: 'Future Fixture',
          model: 'Unseen',
          vehicleType: type,
          payloadKg: payload,
          seatingCapacity: seats,
          taxMethod: method);
  final date = DateTime(2026, 8, 1);
  Trip trip() => Trip(
      id: 'trip',
      vehicleId: 'fixture',
      date: date,
      distanceKm: 20,
      startOdometer: 100,
      endOdometer: 120,
      classification: TripClassification.business,
      purpose: 'Work site');
  VehicleExpense expense() => VehicleExpense(
      id: 'expense',
      vehicleId: 'fixture',
      date: date,
      amount: 50,
      category: ExpenseCategory.toolsMaterials);
  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  test(
      'exact 999/1000 and 8/9 facts override body type, unknown is never eligible',
      () {
    for (final type in VehicleType.values) {
      expect(
          VehicleClassificationEngine.eligibility(
              vehicle(payload: 999, seats: 8, type: type)),
          VehicleTaxEligibility.eligibleCar);
      expect(
          VehicleClassificationEngine.eligibility(
              vehicle(payload: 1000, seats: 8, type: type)),
          VehicleTaxEligibility.nonCar);
      expect(
          VehicleClassificationEngine.eligibility(
              vehicle(payload: 999, seats: 9, type: type)),
          VehicleTaxEligibility.nonCar);
      expect(
          VehicleClassificationEngine.eligibility(
              vehicle(payload: 999, type: type)),
          VehicleTaxEligibility.needsCapacity);
      expect(
          VehicleClassificationEngine.eligibility(
              vehicle(seats: 8, type: type)),
          VehicleTaxEligibility.needsCapacity);
    }
    final malformed = Vehicle.fromJson(
        {...vehicle(payload: 999).toJson(), 'seatingCapacity': 8.5});
    expect(malformed.seatingCapacity, isNull);
    expect(VehicleClassificationEngine.eligibility(malformed),
        VehicleTaxEligibility.needsCapacity);
  });

  test(
      'direct state and claims blocked until verified, normal records preserved',
      () async {
    final state = AppState();
    addTearDown(state.dispose);
    await state.addVehicle(vehicle());
    state.recordTrip(trip());
    state.recordExpense(expense());
    final original = state.primaryVehicle!.toJson();
    expect(state.startLogbookPeriod(startDate: date), isFalse);
    expect(state.updatePrimaryVehicleTaxMethod(TaxMethod.centsPerKm), isFalse);
    expect(state.primaryVehicle!.toJson(), original);
    expect(state.trips.single.id, 'trip');
    expect(state.expenses.single.id, 'expense');
    expect(state.taxSummary.centsPerKmClaim, 0);
    final previousTrip = state.trips.single.toJson();
    final previousExpense = state.expenses.single.toJson();
    expect(
        await state.updateVehicleCapacity('fixture',
            payloadKg: 999, seatingCapacity: 8),
        isTrue);
    expect(state.updatePrimaryVehicleTaxMethod(TaxMethod.centsPerKm), isTrue);
    expect(state.trips.single.toJson(), previousTrip);
    expect(state.expenses.single.toJson(), previousExpense);
    expect(state.primaryVehicle!.seatingCapacity, 8);
  });

  test(
      'legacy non-car claims and new statutory pack rejected; actual records retained',
      () async {
    final v = vehicle(seats: 12);
    final report = const EvidenceReviewService().evaluate(
        vehicle: v,
        financialYear: '2026-27',
        trips: [trip()],
        expenses: [expense()]);
    expect(report.hasRecords, isTrue);
    expect(report.canExport, isFalse);
    final temp = await Directory.systemTemp.createTemp('eligibility-pack-');
    addTearDown(() => temp.delete(recursive: true));
    await expectLater(
        const TaxPackBuilder().build(
            vehicle: v,
            taxRule: AppConstants.activeTaxRule,
            trips: [trip()],
            expenses: [expense()],
            outputDirectory: temp),
        throwsStateError);
    final actual = v.copyWith(taxMethod: TaxMethod.actualExpenses);
    final result = TaxCalculatorService.evaluateSummary(
        trips: [trip()], expenses: [expense()], vehicle: actual);
    expect(result.businessKm, 20);
    expect(result.centsPerKmClaim, 0);
    expect(result.logbookClaim, 0);
    expect(
        const EvidenceReviewService().evaluate(
            vehicle: actual,
            financialYear: '2026-27',
            trips: [trip()],
            expenses: [expense()]).canExport,
        isTrue);
  });

  testWidgets(
      'real HiAce catalog entry only offers actual costs and records twelve seats',
      (tester) async {
    phone(tester);
    final rows = (catalog['vehicles'] as List).cast<Map<String, dynamic>>();
    final hiace = AustralianVehicleCatalogEntry.fromLookup(
        VehicleLookupResult.fromJson(
            rows.firstWhere((r) => r['id'] == 'toyota-hiace-commuter')));
    Vehicle? saved;
    await tester.pumpWidget(MaterialApp(
        home: VehicleSetupFlow(
            initialStage: VehicleSetupStage.taxMethod,
            initialVehicle: hiace,
            includeBluetoothSetup: false,
            onVehicleCreated: (v) => saved = v)));
    await tester.pumpAndSettle();
    expect(find.text('Actual costs method'), findsOneWidget);
    expect(find.text('Logbook method'), findsNothing);
    expect(find.text('Cents per kilometre'), findsNothing);
    await tester.tap(find.text('Save vehicle'));
    await tester.pumpAndSettle();
    expect(saved!.seatingCapacity, 12);
    expect(saved!.taxMethod, TaxMethod.actualExpenses);
  });

  testWidgets(
      'ordinary add can defer unknown; claim-specific flow cannot save unverified',
      (tester) async {
    phone(tester);
    Vehicle? saved;
    await tester.pumpWidget(MaterialApp(
        home: VehicleSetupFlow(
            initialStage: VehicleSetupStage.taxMethod,
            includeBluetoothSetup: false,
            allowDeferredTaxMethod: true,
            onVehicleCreated: (v) => saved = v)));
    await tester.pumpAndSettle();
    expect(find.text('Check vehicle capacity'), findsOneWidget);
    expect(
        tester
            .widget<TactilePrimaryButton>(find.byType(TactilePrimaryButton))
            .onPressed,
        isNull);
    final defer = find.text('Save vehicle without choosing tax method');
    await tester.ensureVisible(defer);
    await tester.tap(defer);
    await tester.pumpAndSettle();
    expect(saved, isNotNull);
    expect(saved!.autoCompareBoth, isFalse);
    expect(VehicleClassificationEngine.eligibility(saved!),
        VehicleTaxEligibility.needsCapacity);
  });

  testWidgets(
      'unknown logbook uses capacity prompt; confirmed 9 seats cannot start',
      (tester) async {
    phone(tester);
    final state = AppState();
    addTearDown(state.dispose);
    await state.addVehicle(vehicle());
    await tester
        .pumpWidget(MaterialApp(home: LogbookSetupScreen(appState: state)));
    await tester.tap(find.text('Check vehicle capacity'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('vehicle-seat-count')), '9');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm capacity'));
    await tester.pumpAndSettle();
    expect(state.primaryVehicle!.seatingCapacity, 9);
    expect(find.text('Start 12-week logbook'), findsNothing);
    expect(state.logbookPeriods, isEmpty);
  });
  testWidgets(
      'actual costs manual trip saves method without displaying a car deduction',
      (tester) async {
    phone(tester);
    final state = AppState();
    addTearDown(state.dispose);
    await state
        .addVehicle(vehicle(seats: 12, method: TaxMethod.actualExpenses));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
      builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) =>
                  CpkTripEntryScreen(appState: state, initialDate: date))),
          child: const Text('Open records')),
    ))));
    await tester.tap(find.text('Open records'));
    await tester.pumpAndSettle();
    expect(find.text('Deduction estimate'), findsNothing);
    expect(find.text('Trip records'), findsOneWidget);
    final fields = find.byType(TextField);
    for (final (index, value) in [
      (0, '20'),
      (1, 'Depot'),
      (2, 'Client site'),
      (3, 'Deliver supplies')
    ]) {
      await tester.ensureVisible(fields.at(index));
      await tester.enterText(fields.at(index), value);
      await tester.pump();
    }
    await tester.tap(find.text('Save trip'));
    await tester.pumpAndSettle();
    expect(state.trips.single.taxMethod, TaxMethod.actualExpenses);
    expect(state.trips.single.distanceKm, 20);
    expect(state.taxSummary.centsPerKmClaim, 0);
  });

  testWidgets(
      'passive review without eligibility records the trip and hides estimated dollars',
      (tester) async {
    phone(tester);
    final candidate = PassiveTripCandidate(
        id: 'candidate',
        source: PassiveIngestionSource.linktToll,
        date: date,
        originLabel: 'Depot',
        destinationLabel: 'Client',
        estimatedDistanceKm: 12,
        amountAud: 7,
        merchantOrClientName: 'Fixture',
        confidenceScore: .8,
        suggestedClassification: TripClassification.business,
        status: PassiveCandidateStatus.pendingReview,
        estimatedTaxBackAud: 3.55,
        rawReferenceId: 'fixture');
    Trip? recorded;
    await tester.pumpWidget(MaterialApp(
        home: WeeklySwipeReviewScreen(
      candidates: [candidate],
      showCarEstimate: false,
      onApprove: (c, use) {
        recorded = const PassiveTripIngestionService()
            .approveCandidate(c,
                classification: use,
                vehicleId: 'fixture',
                taxMethod: TaxMethod.actualExpenses)
            .trip;
      },
      onDismiss: (_) {},
    )));
    await tester.pumpAndSettle();
    expect(find.text('EST. TAX BACK'), findsNothing);
    expect(find.text('+\$3.55'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('passive_action_business')));
    await tester.pumpAndSettle();
    expect(recorded!.taxMethod, TaxMethod.actualExpenses);
  });
  test(
      'verified capacity persists across storage reload; same identity remote fallback only',
      () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await LocalStorageService.init();
    final state = AppState(storageService: storage);
    addTearDown(state.dispose);
    await state.addVehicle(vehicle(method: TaxMethod.centsPerKm));
    expect(
        await state.updateVehicleCapacity('fixture',
            payloadKg: 999, seatingCapacity: 8),
        isTrue);
    final reopened = (await LocalStorageService.init()).loadVehicles().single;
    expect(reopened.payloadKg, 999);
    expect(reopened.seatingCapacity, 8);
    expect(reopened.taxMethod, TaxMethod.centsPerKm);
    final identicalRemote = vehicle(method: TaxMethod.centsPerKm)
        .preserveLocalCapacityFrom(reopened);
    expect(identicalRemote.payloadKg, 999);
    expect(identicalRemote.seatingCapacity, 8);
    final otherRemote =
        Vehicle(id: 'fixture', make: 'Other', model: 'Different')
            .preserveLocalCapacityFrom(reopened);
    expect(otherRemote.payloadKg, isNull);
    expect(otherRemote.seatingCapacity, isNull);
  });
  test(
      'unknown tax capacity is not counted as an outstanding receipt/trip review',
      () {
    const service = EvidenceReviewService();
    final unknown = service.evaluate(
        vehicle: vehicle(),
        financialYear: '2026-27',
        trips: [trip()],
        expenses: [expense()]);
    final confirmed = service.evaluate(
        vehicle: vehicle(payload: 999, seats: 8),
        financialYear: '2026-27',
        trips: [trip()],
        expenses: [expense()]);
    expect(unknown.items.map((e) => e.description),
        confirmed.items.map((e) => e.description));
    expect(unknown.canExport, isFalse);
    expect(confirmed.canExport, isTrue);
  });
}
