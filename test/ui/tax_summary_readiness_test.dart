import 'package:kiloclaim/ui/screens/expenses/expense_detail_screen.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kiloclaim/core/theme/app_color.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/engine/evidence_review_service.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/evidence/evidence_review_screen.dart';
import 'package:kiloclaim/ui/screens/tax/tax_summary_screen.dart';
import 'package:kiloclaim/ui/screens/vehicle/vehicle_setup_flow.dart';
import 'package:kiloclaim/ui/screens/home/widgets/trips_ledger_tab.dart';

class _State extends AppState {
  @override
  void prewarmAuthConnection() {}
}

class _DelayedInspection extends EvidenceReviewService {
  final result = Completer<Map<String, ReceiptFileInspection>>();

  @override
  Future<Map<String, ReceiptFileInspection>> inspectReceipts(
          List<VehicleExpense> expenses) =>
      result.future;
}

class _CountingInspection extends EvidenceReviewService {
  int calls = 0;

  @override
  Future<Map<String, ReceiptFileInspection>> inspectReceipts(
      List<VehicleExpense> expenses) async {
    calls++;
    return {};
  }
}

class _AvailableReceipts extends EvidenceReviewService {
  @override
  Future<Map<String, ReceiptFileInspection>> inspectReceipts(
          List<VehicleExpense> expenses) async =>
      {
        for (final expense in expenses)
          expense.id:
              const ReceiptFileInspection(status: ReceiptFileStatus.available),
      };
}

class _FailOnceInspection extends EvidenceReviewService {
  int calls = 0;

  @override
  Future<Map<String, ReceiptFileInspection>> inspectReceipts(
      List<VehicleExpense> expenses) async {
    if (calls++ == 0) throw StateError('Inspection failed');
    return {};
  }
}

Future<AppState> _state({TaxMethod? method, bool trip = false}) async {
  final state = _State();
  if (method != null) {
    await state.addVehicle(Vehicle(
      payloadKg: 900, seatingCapacity: 5, id: 'tax-car',
      make: 'Toyota',
      model: 'HiLux',
      regoPlate: 'TAX',
      initialOdometer: 1000,
      taxMethod: method,
    ));
  }
  if (trip) {
    state.recordTrip(Trip(
      id: 'tax-trip',
      vehicleId: 'tax-car',
      date: DateTime.now(),
      distanceKm: 10,
      classification: TripClassification.business,
      purpose: 'Deliver materials to Jones building site',
      startOdometer: 1000,
      endOdometer: 1010,
    ));
  }
  return state;
}

Widget _wrap(AppState state,
    {EvidenceReviewService service = const EvidenceReviewService(),
    double scale = 1,
    Future<void> Function(BuildContext, AppState)? onSend}) {
  return ChangeNotifierProvider<AppState>.value(
    value: state,
    child: MaterialApp(
      theme: ThemeData(colorScheme: AppColor.scheme),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: TaxSummaryScreen(
        evidenceService: service,
        onSend: onSend ?? (context, state) async {},
      ),
    ),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'Tax opens each missing record and updates the remaining count after save',
      (tester) async {
    final state = await _state(method: TaxMethod.centsPerKm);
    for (final id in ['first', 'second']) {
      state.recordTrip(Trip(
          id: id,
          vehicleId: 'tax-car',
          date: DateTime.now(),
          distanceKm: 8,
          purpose: 'Business',
          classification: TripClassification.business));
    }
    state.recordExpense(VehicleExpense(
        id: 'receipt',
        vehicleId: 'tax-car',
        date: DateTime.now(),
        amount: 12,
        supplier: 'Parking',
        receiptPath: 'assets/icon_master.png',
        category: ExpenseCategory.tollsParking));
    await tester.pumpWidget(_wrap(state, service: _AvailableReceipts()));
    await tester.pumpAndSettle();
    expect(find.text('3 items need attention'), findsOneWidget);
    final expense = find.text('Confirm the expense details');
    await tester.ensureVisible(expense);
    await tester.tap(expense);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ExpenseDetailScreen>(find.byType(ExpenseDetailScreen))
            .existingExpense
            ?.id,
        'receipt');
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pumpAndSettle();
    expect(find.text('3 items need attention'), findsOneWidget);
    for (final remaining in [2, 1]) {
      final action = find.text('Add a business purpose').first;
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byType(TextField), 'Deliver timber to Bondi job site');
      await tester.tap(find.text('Save review'));
      await tester.pumpAndSettle();
      expect(
          find.text(remaining == 1
              ? '1 item needs attention'
              : '2 items need attention'),
          findsOneWidget);
    }
    await tester.ensureVisible(expense);
    await tester.tap(expense);
    await tester.pumpAndSettle();
    final confirm = find.byKey(const ValueKey('confirm-expense-details'));
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    final save = find.text('Save Changes');
    await tester.ensureVisible(save);
    await tester.runAsync(() async {
      await tester.tap(save);
    });
    for (var i = 0;
        i < 100 && find.byType(ExpenseDetailScreen).evaluate().isNotEmpty;
        i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    expect(state.expenses.single.receiptAudit?.reviewStatus,
        ReceiptReviewStatus.confirmed);
    expect(find.text('No records need attention'), findsOneWidget);
  });
  testWidgets('Missing vehicle offers setup instead of a share action',
      (tester) async {
    final state = await _state();
    addTearDown(state.dispose);
    await tester.pumpWidget(_wrap(state));
    await tester.pumpAndSettle();
    expect(find.text('Estimated deduction'), findsNothing);
    expect(find.text('Review pack'), findsNothing);
    final addVehicle = find.widgetWithText(FilledButton, 'Add vehicle');
    await tester.ensureVisible(addVehicle);
    await tester.tap(addVehicle);
    await tester.pumpAndSettle();
    expect(find.byType(VehicleSetupFlow), findsOneWidget);
  });

  for (final method in TaxMethod.values) {
    testWidgets('Empty $method directs to the matching trip entry',
        (tester) async {
      final state = await _state(method: method);
      addTearDown(state.dispose);
      await tester.pumpWidget(_wrap(state));
      await tester.pumpAndSettle();
      expect(find.text('Estimated deduction'), findsNothing);
      expect(find.text('Add your first trip'), findsNothing);
      expect(find.text('Review pack'), findsNothing);
      await tester.ensureVisible(find.text('Open Trips'));
      await tester.tap(find.text('Open Trips'));
      await tester.pumpAndSettle();
      expect(find.byType(TripsLedgerTab), findsOneWidget);
    });
  }

  testWidgets(
      'Pending inspection stays visible and sharing uses accountant handoff',
      (tester) async {
    final state = await _state(method: TaxMethod.centsPerKm, trip: true);
    addTearDown(state.dispose);
    final service = _DelayedInspection();
    AppState? sentState;
    await tester
        .pumpWidget(_wrap(state, service: service, onSend: (_, state) async {
      sentState = state;
    }));
    expect(find.text('Checking receipt files…'), findsOneWidget);
    expect(find.text('No records need attention'), findsNothing);
    expect(find.text('Review pack'), findsOneWidget);
    expect(find.text('Review records'), findsOneWidget);
    await tester.tap(find.text('Review pack'));
    await tester.pump();
    expect(sentState, same(state));
    service.result.complete({});
    await tester.pumpAndSettle();
    expect(find.text('No records need attention'), findsOneWidget);
    await tester.tap(find.text('Review pack'));
    await tester.pumpAndSettle();
    expect(sentState, same(state));
    expect(find.byType(EvidenceReviewScreen), findsNothing);
  });

  testWidgets('Inspection failure offers retry without hiding records',
      (tester) async {
    final state = await _state(method: TaxMethod.centsPerKm, trip: true);
    addTearDown(state.dispose);
    final service = _FailOnceInspection();
    await tester.pumpWidget(_wrap(state, service: service));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('accountant-pack-overview')), findsOneWidget);
    expect(find.text('Review pack'), findsOneWidget);
    await Scrollable.ensureVisible(
        tester.element(find.text('Retry receipt check')),
        alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry receipt check'));
    await tester.pumpAndSettle();
    expect(find.text('No records need attention'), findsOneWidget);
    expect(service.calls, 2);
    await tester.scrollUntilVisible(find.text('Estimated deduction'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Estimated deduction'), findsOneWidget);
  });

  testWidgets(
      'Unclassified trips offer the canonical review queue at large text',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = await _state(method: TaxMethod.centsPerKm);
    addTearDown(state.dispose);
    state.recordTrip(Trip(
      id: 'pending',
      vehicleId: 'tax-car',
      date: DateTime.now(),
      distanceKm: 12,
      classification: TripClassification.unclassified,
      purpose: '',
    ));
    await tester.pumpWidget(_wrap(state, scale: 1.6));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Review 1 item'), 150,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Review 1 item'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(find.text('Review 1 item').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Review 1 item').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(EvidenceReviewScreen), findsOneWidget);
  });
  testWidgets(
      'Trip updates refresh readiness without rereading unchanged receipt files',
      (tester) async {
    final state = await _state(method: TaxMethod.centsPerKm, trip: true);
    addTearDown(state.dispose);
    final service = _CountingInspection();
    await tester.pumpWidget(_wrap(state, service: service));
    await tester.pumpAndSettle();
    expect(service.calls, 1);
    state.recordTrip(Trip(
        id: 'new-pending',
        vehicleId: 'tax-car',
        date: DateTime.now(),
        distanceKm: 5,
        classification: TripClassification.unclassified,
        purpose: ''));
    await tester.pumpAndSettle();
    expect(service.calls, 1);
    await tester.scrollUntilVisible(find.text('Review 1 item'), 150,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Review 1 item'), findsOneWidget);
    state.recordExpense(VehicleExpense(
        id: 'new-receipt',
        vehicleId: 'tax-car',
        date: DateTime.now(),
        amount: 10,
        category: ExpenseCategory.tollsParking));
    await tester.pumpAndSettle();
    expect(service.calls, 2);
    await tester.scrollUntilVisible(find.text('Review 2 items'), 150,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Review 2 items'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
