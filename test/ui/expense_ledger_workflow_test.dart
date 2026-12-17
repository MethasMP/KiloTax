import 'package:flutter/material.dart';
import 'package:kiloclaim/ui/widgets/ledger_week_strip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/expenses/evidence_expenses_screen.dart';
import 'package:kiloclaim/ui/screens/expenses/expense_detail_screen.dart';

void main() {
  testWidgets('Ledger shows where a receipt belongs and opens the next expense',
      (t) async {
    final state = AppState();
    await state.addVehicle(Vehicle(
        id: 'car',
        make: 'Ford',
        model: 'Ranger',
        taxMethod: TaxMethod.logbook));
    final date = DateTime.now();
    state.recordTrip(Trip(
        id: 'work',
        vehicleId: 'car',
        date: date,
        distanceKm: 12,
        purpose: 'Deliver timber',
        originAddress: 'Depot',
        destinationAddress: 'Work site'));
    state.recordExpense(VehicleExpense(
        id: 'first',
        vehicleId: 'car',
        date: date,
        category: ExpenseCategory.toolsMaterials,
        amount: 25,
        supplier: 'Timber shop',
        notes: 'Work supplies',
        linkedTripId: 'work'));
    state.recordExpense(VehicleExpense(
        id: 'stored',
        vehicleId: 'car',
        date: date,
        category: ExpenseCategory.fuel,
        amount: 10,
        isVaultOnly: true));
    var packOpened = false;
    await t.pumpWidget(ChangeNotifierProvider.value(
        value: state,
        child: MaterialApp(
            home:
                EvidenceExpensesScreen(onOpenPack: () => packOpened = true))));
    expect(find.byType(LedgerWeekStrip), findsNothing);
    await t.tap(find.byTooltip('Filter by date'));
    await t.pumpAndSettle();
    expect(find.byType(LedgerWeekStrip), findsOneWidget);
    await t.tap(find.byTooltip('Filter by date'));
    await t.pumpAndSettle();
    expect(find.byType(LedgerWeekStrip), findsNothing);
    expect(find.text('1 expense needs review'), findsOneWidget);
    expect(find.text('2 expenses'), findsOneWidget);
    expect(find.text('\$35.00'), findsOneWidget);
    expect(find.text('Linked trip · Depot → Work site'), findsOneWidget);
    expect(find.text('1 linked'), findsOneWidget);
    expect(find.text('0/2 receipts'), findsOneWidget);
    expect(find.text('Timber shop'), findsOneWidget);
    final review = find.text('Review expense');
    await t.ensureVisible(review);
    await t.tap(review);
    await t.pumpAndSettle();
    expect(
        t
            .widget<ExpenseDetailScreen>(find.byType(ExpenseDetailScreen))
            .existingExpense
            ?.id,
        'first');
    await t.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await t.pumpAndSettle();
    final pack = find.text('View accountant pack');
    await t.ensureVisible(pack);
    await t.tap(pack);
    expect(packOpened, isTrue);

    await t.ensureVisible(find.byTooltip('Filter and sort expenses'));
    await t.tap(find.byTooltip('Filter and sort expenses'));
    await t.pumpAndSettle();
    await t.tap(find.text('Only expenses with receipts'));
    await t.tap(find.text('Apply filters'));
    await t.pumpAndSettle();
    expect(find.text('No expenses match your filters'), findsOneWidget);
    final showAll = find.text('Show all expenses');
    await t.ensureVisible(showAll);
    await t.tap(showAll);
    await t.pumpAndSettle();
    expect(find.text('2 expenses'), findsOneWidget);
    expect(find.text('No expenses match your filters'), findsNothing);
  });
}
