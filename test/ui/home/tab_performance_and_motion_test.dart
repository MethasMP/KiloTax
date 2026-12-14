import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kiloclaim/core/theme/app_theme.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/engine/evidence_review_service.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/dashboard/evidence_home_screen.dart';
import 'package:kiloclaim/ui/screens/expenses/evidence_expenses_screen.dart';
import 'package:kiloclaim/ui/screens/home/main_scaffold_screen.dart';
import 'package:kiloclaim/ui/screens/home/widgets/scaffold_bottom_nav_bar.dart';
import 'package:kiloclaim/ui/screens/home/widgets/trips_ledger_tab.dart';
import 'package:kiloclaim/ui/screens/tax/tax_summary_screen.dart';

class _TestAppState extends AppState {
  @override
  void prewarmAuthConnection() {}

  void emitUnrelatedNotification() => notifyListeners();
}

class _CountingEvidenceService extends EvidenceReviewService {
  int evaluateCalls = 0;

  @override
  EvidenceReviewReport evaluate({
    required Vehicle? vehicle,
    required String financialYear,
    required List<Trip> trips,
    required List<VehicleExpense> expenses,
    Map<String, ReceiptFileInspection> receiptFiles = const {},
    bool hasOdometerGaps = false,
  }) {
    evaluateCalls++;
    return super.evaluate(
      vehicle: vehicle,
      financialYear: financialYear,
      trips: trips,
      expenses: expenses,
      receiptFiles: receiptFiles,
      hasOdometerGaps: hasOdometerGaps,
    );
  }

  @override
  Future<Map<String, ReceiptFileInspection>> inspectReceipts(
      List<VehicleExpense> expenses) async {
    return {};
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'MainScaffoldScreen lazy-mounts tabs on first visit and keeps them alive',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = _TestAppState();
    addTearDown(state.dispose);
    await state.addVehicle(Vehicle(
      id: 'v1',
      make: 'Toyota',
      model: 'HiLux',
      initialOdometer: 1000,
    ));

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const MainScaffoldScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Only Home is mounted initially.
    expect(find.byType(EvidenceHomeScreen, skipOffstage: false), findsOneWidget);
    expect(find.byType(TripsLedgerTab, skipOffstage: false), findsNothing);
    expect(find.byType(EvidenceExpensesScreen, skipOffstage: false),
        findsNothing);
    expect(find.byType(TaxSummaryScreen, skipOffstage: false), findsNothing);

    final nav = find.byType(ScaffoldBottomNavBar);

    // Tap Tax: mounts TaxSummaryScreen with AnimatedOpacity fade.
    await tester.tap(find.descendant(of: nav, matching: find.text('Tax')));
    await tester.pumpAndSettle();
    expect(find.byType(TaxSummaryScreen, skipOffstage: false), findsOneWidget);
    expect(find.byType(TripsLedgerTab, skipOffstage: false), findsNothing);

    // Tap Trips: mounts TripsLedgerTab while TaxSummaryScreen remains alive.
    await tester.tap(find.descendant(of: nav, matching: find.text('Trips')));
    await tester.pumpAndSettle();
    expect(find.byType(TripsLedgerTab, skipOffstage: false), findsOneWidget);
    expect(find.byType(TaxSummaryScreen, skipOffstage: false), findsOneWidget);

    // Tap Expenses: mounts EvidenceExpensesScreen.
    await tester
        .tap(find.descendant(of: nav, matching: find.text('Expenses')));
    await tester.pumpAndSettle();
    expect(find.byType(EvidenceExpensesScreen, skipOffstage: false),
        findsOneWidget);

    // AnimatedOpacity is active on all 4 visited tabs.
    expect(find.byType(AnimatedOpacity, skipOffstage: false), findsNWidgets(4));
  });

  testWidgets(
      'TaxSummaryScreen memoizes evaluation across unrelated AppState updates',
      (tester) async {
    final state = _TestAppState();
    addTearDown(state.dispose);
    await state.addVehicle(Vehicle(
      id: 'v1',
      make: 'Toyota',
      model: 'HiLux',
      initialOdometer: 1000,
    ));
    state.recordTrip(Trip(
      id: 't1',
      vehicleId: 'v1',
      date: DateTime.now(),
      distanceKm: 20,
      purpose: 'Site inspection',
      classification: TripClassification.business,
    ));

    final service = _CountingEvidenceService();
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: TaxSummaryScreen(
            evidenceService: service,
            onSend: (_, __) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final initialCalls = service.evaluateCalls;
    expect(initialCalls, greaterThan(0));

    // Unrelated AppState notifications must not re-run evaluate().
    state.emitUnrelatedNotification();
    await tester.pumpAndSettle();
    state.emitUnrelatedNotification();
    await tester.pumpAndSettle();

    expect(service.evaluateCalls, initialCalls);
  });
}
