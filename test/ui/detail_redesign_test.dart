import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/theme/app_theme.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/expenses/expense_detail_screen.dart';
import 'package:kiloclaim/ui/screens/trips/trip_detail_screen.dart';

void main() {
  late AppState state;
  final date = DateTime(2026, 9, 12, 23, 40);
  setUp(() async {
    state = AppState();
    await state.addVehicle(Vehicle(
        id: 'one',
        make: 'Ford',
        model: 'Ranger',
        taxMethod: TaxMethod.logbook));
  });
  tearDown(() => state.dispose());

  testWidgets(
      'Personal opens review with the requested use without saving a mixed trip',
      (tester) async {
    final trip = Trip(
        id: 'review',
        vehicleId: 'one',
        date: date,
        distanceKm: 12,
        purpose: 'Install fixtures',
        review: const {'businessKm': 9});
    state.recordTrip(trip);
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: TripDetailScreen(trip: trip, appState: state)));
    await tester.tap(find.text('Personal'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Personal'))
            .selected,
        isTrue);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(state.trips.single.businessDistanceKm, 9);
  });

  testWidgets(
      'Mixed overnight trip shows both portions and elapsed time without a per-km estimate',
      (tester) async {
    final trip = Trip(
        id: 'mixed',
        vehicleId: 'one',
        date: date,
        distanceKm: 18,
        enteredEndDate: date.add(const Duration(minutes: 85)),
        review: const {'businessKm': 12},
        purpose:
            'Install cabinets at a commercial site across town and return tools to the workshop');
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: TripDetailScreen(trip: trip, appState: state)));
    expect(find.text('1 h 25 min'), findsOneWidget);
    expect(
        find.text('Mixed use · 12.0 km work · 6.0 km private'), findsOneWidget);
    expect(find.text('Est. deduction'), findsNothing);
    expect(tester.widget<Text>(find.text(trip.purpose)).maxLines, isNull);
  });

  testWidgets('A missing vehicle cannot silently inherit the primary vehicle',
      (tester) async {
    final trip = Trip(
        id: 'old',
        vehicleId: 'removed',
        date: date,
        distanceKm: 8,
        purpose: 'Delivery',
        taxMethod: TaxMethod.actualExpenses);
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: TripDetailScreen(trip: trip, appState: state)));
    expect(find.text('Vehicle not set'), findsOneWidget);
    expect(find.text('Actual expenses'), findsOneWidget);
    expect(find.text('Est. deduction'), findsNothing);
  });

  testWidgets(
      'Saved category is distinct and choosing a different category clears confirmation',
      (tester) async {
    final item = VehicleExpense(
        id: 'rego',
        vehicleId: 'one',
        amount: 47.50,
        supplier: 'Service centre',
        date: date,
        category: ExpenseCategory.rego);
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: ExpenseDetailScreen(
            appState: state, receiptDate: date, existingExpense: item)));
    expect(find.text('47.50'), findsOneWidget);
    expect(find.text('Service centre'), findsOneWidget);
    expect(find.text('Registration'), findsOneWidget);
    final check = find.byKey(const ValueKey('confirm-expense-details'));
    await tester.ensureVisible(check);
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(check).value, isTrue);
    final merchant = tester.widget<TextField>(find.descendant(
        of: find.byKey(const ValueKey('expense-merchant')),
        matching: find.byType(TextField)));
    merchant.controller!.selection = const TextSelection.collapsed(offset: 1);
    await tester.pump();
    expect(tester.widget<CheckboxListTile>(check).value, isTrue);
    final choose = find.text('All categories');
    await tester.ensureVisible(choose);
    await tester.tap(choose);
    await tester.pumpAndSettle();
    expect(find.text('Interest / lease'), findsOneWidget);
    await tester.tap(find.text('Insurance'));
    await tester.pumpAndSettle();
    expect(find.text('Insurance'), findsOneWidget);
    expect(tester.widget<CheckboxListTile>(check).value, isFalse);
  });
}
