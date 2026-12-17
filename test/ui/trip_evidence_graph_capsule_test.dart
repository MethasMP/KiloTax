import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/theme/app_theme.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/ui/screens/expenses/expense_detail_screen.dart';
import 'package:kiloclaim/ui/screens/trips/widgets/trip_evidence_graph_capsule.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/main_menu_fixtures.dart' show AuditState;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<AuditState> createState({
    List<VehicleExpense> expenses = const [],
  }) async {
    final state = AuditState();
    await state.addVehicle(Vehicle(
      id: 'veh-1',
      make: 'Toyota',
      model: 'HiLux',
      initialOdometer: 10000,
      taxMethod: TaxMethod.logbook,
    ));
    for (final expense in expenses) {
      state.recordExpense(expense);
    }
    return state;
  }

  Widget wrap(Widget child) {
    return MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: child,
        ),
      ),
    );
  }

  testWidgets(
      'returns SizedBox.shrink when no expenses, corroboration links, or jobReference exist (even with auto_telemetry)',
      (tester) async {
    final state = await createState();
    addTearDown(state.dispose);

    final trip = Trip(
      id: 't-empty',
      vehicleId: 'veh-1',
      date: DateTime(2026, 11, 20, 9, 0),
      distanceKm: 12.0,
      purpose: 'Client site',
      evidenceSource: 'auto_telemetry',
    );

    await tester.pumpWidget(
      wrap(TripEvidenceGraphCapsule(trip: trip, appState: state)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Evidence Graph & Substantiation'), findsNothing);
    expect(find.text('Auto-GPS Telemetry'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'renders Job Site / Reference and Auto-GPS Telemetry when jobReference is present',
      (tester) async {
    final state = await createState();
    addTearDown(state.dispose);

    final trip = Trip(
      id: 't-job',
      vehicleId: 'veh-1',
      date: DateTime(2026, 11, 20, 9, 0),
      distanceKm: 18.0,
      purpose: 'Site inspection',
      jobReference: 'JOB-204',
      evidenceSource: 'auto_telemetry',
    );

    await tester.pumpWidget(
      wrap(TripEvidenceGraphCapsule(trip: trip, appState: state)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Evidence Graph & Substantiation'), findsOneWidget);
    expect(find.text('Auto-GPS Telemetry'), findsOneWidget);
    expect(find.textContaining('JOB-204'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'renders deduction receipts and corroboration proof cards and opens ExpenseDetailScreen on tap',
      (tester) async {
    final now = DateTime(2026, 11, 20, 11, 30);
    final deductionExpense = VehicleExpense(
      id: 'exp-deduction',
      vehicleId: 'veh-1',
      amount: 184.60,
      gstAmount: 16.78,
      category: ExpenseCategory.toolsMaterials,
      date: now,
      supplier: 'Bunnings Alexandria',
      sha256Hash: 'abc123sha256',
    );
    final corroborationExpense = VehicleExpense(
      id: 'exp-corroboration',
      vehicleId: 'veh-1',
      amount: 96.35,
      gstAmount: 8.76,
      category: ExpenseCategory.fuel,
      date: now.add(const Duration(minutes: 15)),
      supplier: 'Ampol Alexandria',
    );

    final state = await createState(
      expenses: [deductionExpense, corroborationExpense],
    );
    addTearDown(state.dispose);

    final trip = Trip(
      id: 't-full',
      vehicleId: 'veh-1',
      date: now,
      distanceKm: 24.5,
      purpose: 'Materials & fuel run',
      evidenceSource: 'manual_retroactive',
      linkedExpenseIds: const ['exp-deduction'],
      evidenceLinks: [
        TripEvidenceLink(
          id: 'lnk-corr',
          tripId: 't-full',
          expenseId: 'exp-corroboration',
          linkKind: EvidenceLinkKind.corroboration,
          associationMethod: 'fuel_terminal_corroboration',
        ),
      ],
    );

    await tester.pumpWidget(
      wrap(TripEvidenceGraphCapsule(trip: trip, appState: state)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Auto-GPS Telemetry'), findsNothing);
    expect(find.text('Bunnings Alexandria'), findsOneWidget);
    expect(find.text('\$184.60'), findsOneWidget);
    expect(find.text('SHA-256 recorded'), findsOneWidget);

    expect(find.text('Ampol Alexandria'), findsOneWidget);
    expect(find.text('\$96.35'), findsOneWidget);
    expect(find.text('Corroboration · Travel Proof'), findsOneWidget);

    await tester.tap(find.text('Ampol Alexandria'));
    await tester.pumpAndSettle();

    expect(find.byType(ExpenseDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'narrow graph pages through distinct receipts including travel matches',
      (tester) async {
    tester.view.physicalSize = const Size(320, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final date = DateTime(2026, 12, 17);
    final state = await createState(expenses: [
      for (var i = 0; i < 3; i++)
        VehicleExpense(
            id: 'r$i',
            vehicleId: 'veh-1',
            supplier: 'Shop $i',
            amount: 20,
            category: ExpenseCategory.fuel,
            date: date)
    ]);
    addTearDown(state.dispose);
    final trip = Trip(
        id: 't',
        vehicleId: 'veh-1',
        date: date,
        distanceKm: 20,
        purpose: 'Delivery',
        linkedExpenseIds: const [
          'r0',
          'r1'
        ],
        evidenceLinks: [
          for (final id in ['r0', 'r2'])
            TripEvidenceLink(
                id: 'match$id',
                tripId: 't',
                expenseId: id,
                linkKind: EvidenceLinkKind.corroboration,
                associationMethod: 'fuel_terminal_corroboration')
        ]);
    await tester.pumpWidget(
        wrap(TripEvidenceGraphCapsule(trip: trip, appState: state)));
    expect(find.text('2 linked · 1 supporting'), findsOneWidget);
    expect(find.text('Shop 0'), findsOneWidget);
    await tester.tap(find.byTooltip('Next receipts'));
    await tester.pumpAndSettle();
    expect(find.text('Shop 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Previous receipts'));
    await tester.pumpAndSettle();
    expect(find.text('Shop 0'), findsOneWidget);
  });

  testWidgets('ignores soft-deleted expenses when resolving nodes',
      (tester) async {
    final now = DateTime(2026, 11, 20, 10, 0);
    final deletedCorroboration = VehicleExpense(
      id: 'exp-del',
      vehicleId: 'veh-1',
      amount: 75.00,
      category: ExpenseCategory.fuel,
      date: now,
      supplier: 'BP Mascot',
      deletedAt: now,
    );

    final state = await createState(expenses: [deletedCorroboration]);
    addTearDown(state.dispose);

    final trip = Trip(
      id: 't-deleted-link',
      vehicleId: 'veh-1',
      date: now,
      distanceKm: 10.0,
      purpose: 'Job site',
      evidenceLinks: [
        TripEvidenceLink(
          id: 'lnk-del',
          tripId: 't-deleted-link',
          expenseId: 'exp-del',
          linkKind: EvidenceLinkKind.corroboration,
        ),
      ],
    );

    await tester.pumpWidget(
      wrap(TripEvidenceGraphCapsule(trip: trip, appState: state)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Evidence Graph & Substantiation'), findsNothing);
    expect(find.text('BP Mascot'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
