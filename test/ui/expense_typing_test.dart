import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/expenses/expense_detail_screen.dart';
import 'package:kiloclaim/ui/screens/expenses/widgets/expense_core_form.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Ledger extends AppState {
  int expenseReads = 0;
  int tripReads = 0;
  @override
  void prewarmAuthConnection() {}
  @override
  List<VehicleExpense> get expenses {
    expenseReads++;
    return super.expenses;
  }

  @override
  List<Trip> get trips {
    tripReads++;
    return super.trips;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('New fields stay neutral until Save and clear independently',
      (tester) async {
    final state = _Ledger();
    addTearDown(state.dispose);
    await tester.pumpWidget(MaterialApp(
        home: ExpenseDetailScreen(
            appState: state, receiptDate: DateTime(2026, 11, 14))));
    await tester.pumpAndSettle();
    ExpenseCoreForm form() =>
        tester.widget<ExpenseCoreForm>(find.byType(ExpenseCoreForm));
    expect(form().highlightAmount, isFalse);
    expect(form().highlightMerchant, isFalse);
    expect(form().highlightDate, isFalse);
    expect(find.text('Category'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(form().highlightAmount, isTrue);
    expect(form().highlightMerchant, isTrue);
    form().amountController.text = '32';
    await tester.pump();
    expect(form().highlightAmount, isFalse);
    expect(form().highlightMerchant, isTrue);
    form().merchantController.text = 'Cafe';
    await tester.pump();
    expect(form().highlightMerchant, isFalse);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('Typing does not scan ledger history on each edit',
      (tester) async {
    final state = _Ledger();
    addTearDown(state.dispose);
    await tester.pumpWidget(MaterialApp(
        home: ExpenseDetailScreen(
            appState: state,
            merchant: 'Cafe',
            receiptDate: DateTime(2026, 11, 14))));
    await tester.pumpAndSettle();
    final form = find.byType(ExpenseCoreForm);
    final controller = tester.widget<ExpenseCoreForm>(form).amountController;
    state.expenseReads = state.tripReads = 0;
    var replacements = 0;
    final watch = Stopwatch()..start();
    for (var i = 1; i <= 100; i++) {
      final before = tester.widget(form);
      controller.text = '$i';
      await tester.pump(const Duration(milliseconds: 40));
      if (!identical(before, tester.widget(form))) replacements++;
    }
    await tester.pump(const Duration(milliseconds: 500));
    debugPrint(
        '100 edits: ${state.expenseReads} expense reads, ${state.tripReads} trip reads, $replacements form replacements, ${watch.elapsedMilliseconds} ms');
    expect(state.expenseReads, lessThanOrEqualTo(1));
    expect(state.tripReads, 0);
    expect(replacements, 0);
  });
}
