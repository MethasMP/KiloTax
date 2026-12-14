import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/expenses/expense_detail_screen.dart';

void main() {
  group('Expense Auto-Classify & 3-Pillar UX Tests', () {
    testWidgets(
        'ExpenseDetailScreen requires review when no OCR evidence is supplied',
        (WidgetTester tester) async {
      final appState = AppState();
      addTearDown(appState.dispose);
      final vehicle = Vehicle(
        id: 'v_ocr_1',
        make: 'Toyota',
        model: 'HiLux',
        regoPlate: 'TRADIE-BP',
        initialOdometer: 10000.0,
      );
      await appState.addVehicle(vehicle);

      await tester.pumpWidget(
        MaterialApp(
          home: ExpenseDetailScreen(
            appState: appState,
            merchant: 'BP Connect Mascot',
            amount: 142.50,
            categoryName: 'Fuel',
            receiptDate: DateTime(2026, 9, 11),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ATO Substantiation'), findsOneWidget);
      expect(find.textContaining('/5 Audit Ready'), findsOneWidget);
      expect(find.textContaining('Draft extracted from photo'), findsNothing);
      expect(
          tester
              .widget<CheckboxListTile>(
                  find.byKey(const ValueKey('confirm-expense-details')))
              .value,
          isFalse);
      expect(
          find.text('I checked the amount, date, category and receipt'),
          findsOneWidget);
      expect(find.text('BP Connect Mascot'), findsOneWidget);
      expect(find.text('142.50'), findsOneWidget);

      await tester.ensureVisible(find.byIcon(Icons.expand_more));
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();

      expect(find.text('Expense category'), findsOneWidget);
      expect(find.text('Vehicle costs'), findsOneWidget);
      expect(find.text('Business costs'), findsOneWidget);

      await tester.tap(find.text('Service & tyres'));
      await tester.pumpAndSettle();

      expect(find.text('Service & tyres'), findsWidgets);
    });
  });
}
