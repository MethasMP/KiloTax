import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kiloclaim/core/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kiloclaim/core/utils/formatters.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/ocr/receipt_intelligence_service.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/expenses/expense_detail_screen.dart';

class _ReviewState extends AppState {
  @override
  void prewarmAuthConnection() {}
}

Future<AppState> _state() async {
  final state = _ReviewState();
  await state.addVehicle(Vehicle(
    id: 'review-car',
    make: 'Toyota',
    model: 'HiLux',
    regoPlate: 'REVIEW',
    taxMethod: TaxMethod.logbook,
  ));
  return state;
}

ReceiptOcrResult _ocr({bool unknownDate = false}) => ReceiptOcrResult(
      merchant: 'Workshop Supplies',
      amount: 42,
      date: DateTime(2026, 11, 14),
      dateNeedsReview: unknownDate,
      category: ExpenseCategory.fuel,
      confidence: 0.92,
      evidence: const ['merchant', 'total'],
      rawText: 'Workshop Supplies\nTOTAL 42.00',
      currency: 'AUD',
    );

Widget _screen(AppState state,
    {ReceiptOcrResult? ocr,
    String? image,
    VehicleExpense? existing,
    bool unknownDate = false}) {
  return MaterialApp(
    theme: AppTheme.light,
    home: ExpenseDetailScreen(
      appState: state,
      receiptDate: DateTime(2026, 11, 14),
      merchant: 'Workshop Supplies',
      amount: 42,
      categoryName: 'Fuel',
      receiptOcrResult: ocr,
      receiptImagePath: image,
      existingExpense: existing,
      purchaseDateUnknown: unknownDate,
    ),
  );
}

void main() {
  setUpAll(() async {
    final font = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Inter-SemiBold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Inter-Bold.ttf'));
    await font.load();
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Work use keeps item, work purpose and a separate issue date',
      (tester) async {
    final state = await _state();
    addTearDown(state.dispose);
    VehicleExpense? saved;
    final now = DateTime.now();
    final purchase = DateTime(now.year, now.month, 1);
    final issued = DateTime(now.year, now.month, 2);
    await tester.pumpWidget(MaterialApp(
        home: ExpenseDetailScreen(
      appState: state,
      receiptDate: purchase,
      merchant: 'Shop',
      amount: 42,
      onSaveDraft: (expense) async {
        saved = expense;
      },
    )));
    await tester.pumpAndSettle();
    Future<void> tapText(String text) async {
      final target = find.text(text).last;
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tapText('Work use');
    final inputs = find.descendant(
        of: find.byType(BottomSheet), matching: find.byType(TextField));
    await tester.enterText(inputs.first, 'Fixings');
    await tester.enterText(inputs.last, 'Carlton job');
    await tapText('Receipt issue date');
    if (now.day >= 2) await tapText('2');
    await tapText('OK');
    await tapText('Done');
    expect(find.textContaining('Fixings · Carlton job'), findsOneWidget);
    await tapText('Work use');
    expect(find.text('Fixings'), findsOneWidget);
    await tapText('Done');
    await tapText('Update Receipt Draft');
    expect(saved?.receiptAudit?.currentFields['itemDescription'], 'Fixings');
    expect(saved?.receiptAudit?.currentFields['issueDate'],
        (now.day >= 2 ? issued : purchase).toIso8601String());
    expect(saved?.notes, 'Carlton job');
    expect(saved?.date, purchase);
  });

  testWidgets('Late OCR fills untouched fields and respects a cleared amount',
      (tester) async {
    final state = await _state();
    addTearDown(state.dispose);
    final result = Completer<ReceiptOcrResult?>();
    await tester.pumpWidget(MaterialApp(
        home: ExpenseDetailScreen(
      appState: state,
      receiptDate: DateTime(2026, 11, 14),
      asyncOcrFuture: result.future,
    )));
    expect(find.text('Reading receipt…'), findsOneWidget);
    final amount = find.descendant(
        of: find.byKey(const ValueKey('expense-amount')),
        matching: find.byType(TextField));
    await tester.enterText(amount, '15');
    await tester.enterText(amount, '');
    result.complete(_ocr());
    await tester.pumpAndSettle();
    expect(find.text('Reading receipt…'), findsNothing);
    expect(tester.widget<TextField>(amount).controller!.text, isEmpty);
    expect(find.text('Workshop Supplies'), findsOneWidget);
  });

  testWidgets(
      'Extracted receipt is explicitly an unsaved draft without field confidence claims',
      (tester) async {
    final state = await _state();
    addTearDown(state.dispose);
    await tester.pumpWidget(_screen(state, ocr: _ocr()));
    await tester.pumpAndSettle();
    expect(find.text('Review your receipt'), findsOneWidget);
    expect(find.textContaining('Draft extracted from photo, not saved.'),
        findsOneWidget);
    expect(find.textContaining('not saved'), findsOneWidget);
    expect(find.textContaining('92%'), findsNothing);
    expect(find.textContaining('merchant, date, amount and category'),
        findsOneWidget);
    expect(state.expenses, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Manual expense has no receipt extraction guidance',
      (tester) async {
    final state = await _state();
    addTearDown(state.dispose);
    await tester.pumpWidget(_screen(state));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('receipt-review-guidance')), findsNothing);
    expect(find.text('Expense detail'), findsOneWidget);
    expect(find.text('Attach receipt'), findsOneWidget);
  });

  testWidgets(
      'Existing receipt is labelled as editing rather than a newly extracted draft',
      (tester) async {
    final state = await _state();
    addTearDown(state.dispose);
    final expense = VehicleExpense(
      id: 'existing-receipt',
      vehicleId: 'review-car',
      date: DateTime(2026, 11, 14),
      amount: 42,
      category: ExpenseCategory.fuel,
      receiptPath: '/missing/existing-receipt.jpg',
    );
    await tester.pumpWidget(_screen(state, existing: expense));
    await tester.pumpAndSettle();
    expect(find.text('Edit receipt details'), findsOneWidget);
    expect(find.textContaining('before updating this record'), findsOneWidget);
    expect(find.textContaining('not saved'), findsNothing);
    expect(find.text('Save Changes'), findsOneWidget);
  });

  testWidgets(
      'Unknown purchase date stays unresolved until the user chooses it',
      (tester) async {
    final state = await _state();
    addTearDown(state.dispose);
    await tester.pumpWidget(
        _screen(state, ocr: _ocr(unknownDate: true), unknownDate: true));
    await tester.pumpAndSettle();
    expect(find.text('Choose purchase date'), findsOneWidget);
    expect(find.byKey(const ValueKey('receipt-date-needs-review')),
        findsOneWidget);
    expect(find.text(Formatters.date(DateTime(2026, 11, 14))), findsNothing);
    await tester.ensureVisible(find.text('Choose purchase date'));
    await tester.tap(find.text('Choose purchase date'));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Choose purchase date'), findsOneWidget);
    expect(state.expenses, isEmpty);
  });

  testWidgets(
      'Receipt photo opens an inspectable zoom view and essential fields precede extras',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = await _state();
    addTearDown(state.dispose);
    final photo = File('assets/icon_master.png').absolute.path;
    await tester.pumpWidget(_screen(state, ocr: _ocr(), image: photo));
    await tester.pumpAndSettle();
    expect(
        tester.getSize(find.byKey(const ValueKey('receipt-photo-card'))).height,
        lessThanOrEqualTo(120));
    expect(tester.getSize(find.byKey(const ValueKey('expense-merchant'))).width,
        greaterThanOrEqualTo(290));
    expect(
        tester.getTopLeft(find.byKey(const ValueKey('receipt-photo-card'))).dy,
        lessThan(tester
            .getTopLeft(find.byKey(const ValueKey('expense-merchant')))
            .dy));
    expect(tester.getTopLeft(find.byKey(const ValueKey('expense-amount'))).dy,
        lessThan(tester.getTopLeft(find.text('Tax & audit details')).dy));
    expect(tester.getTopLeft(find.text('Category')).dy,
        lessThan(tester.getTopLeft(find.text('Tax & audit details')).dy));
    expect(find.text('Supplier ABN (if printed)'), findsNothing);
    expect(find.text('100% Business'), findsNothing);
    expect(find.text('Work use'), findsOneWidget);
    final extras = find.text('Tax & audit details');
    await tester.ensureVisible(extras);
    await tester.tap(extras);
    await tester.pumpAndSettle();
    expect(find.text('Supplier ABN (if printed)'), findsOneWidget);
    await tester
        .ensureVisible(find.byKey(const ValueKey('inspect-receipt-photo')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inspect-receipt-photo')));
    await tester.pumpAndSettle();
    expect(find.text('Receipt photo'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byTooltip('Close receipt photo'));
    await tester.pumpAndSettle();
    expect(find.text('Review your receipt'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
