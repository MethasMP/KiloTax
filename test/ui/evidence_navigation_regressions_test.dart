import 'package:intl/intl.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/evidence/evidence_review_screen.dart';
import 'package:kiloclaim/ui/screens/home/main_scaffold_screen.dart';
import 'package:kiloclaim/ui/screens/home/widgets/scaffold_bottom_nav_bar.dart';

void main() {
  testWidgets('Trips and Expenses share the day and clear it in either tab',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState();
    await state.addVehicle(Vehicle(
        id: 'car', make: 'Ford', model: 'Ranger', initialOdometer: 100));
    final day = DateTime(
        int.parse(state.activeTaxRule.financialYear.substring(0, 4)), 8, 12);
    state.recordTrip(Trip(
        id: 'trip',
        vehicleId: 'car',
        date: day,
        distanceKm: 10,
        purpose: 'Visit job site'));
    for (final offset in [0, 1]) {
      state.recordExpense(VehicleExpense(
          id: 'expense$offset',
          vehicleId: 'car',
          date: day.add(Duration(days: offset)),
          amount: 12,
          supplier: 'Shop $offset',
          category: ExpenseCategory.tollsParking));
    }
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state, child: const MaterialApp(home: MainScaffoldScreen())));
    await tester.pumpAndSettle();
    Future<void> tab(String label) async {
      await tester.tap(find.descendant(
          of: find.byType(ScaffoldBottomNavBar), matching: find.text(label)));
      await tester.pumpAndSettle();
    }

    await tab('Trips');
    final calendar = find.byTooltip('Filter by date');
    final tripsCalendarPosition = tester.getCenter(calendar);
    await tester.tap(calendar);
    await tester.pumpAndSettle();
    await tester.tap(find.text('${DateFormat.E().format(day)}\n12'));
    await tester.pumpAndSettle();
    await tab('Expenses');
    expect(tester.getCenter(calendar), tripsCalendarPosition);
    expect(find.text('Scan receipt'), findsNothing);
    expect(find.bySemanticsLabel('Scan receipt'), findsOneWidget);
    expect(find.text('Enter expense'), findsOneWidget);
    expect(find.byKey(const ValueKey('expense0')), findsOneWidget);
    expect(find.byKey(const ValueKey('expense1')), findsNothing);
    await tester.tap(find.text('Show all dates'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('expense1')), findsOneWidget);
    await tab('Trips');
    expect(find.text('Show all dates'), findsNothing);
    expect(find.text('Visit job site'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'Home requests all pending and Trips without retaining unrelated subtab',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState();
    addTearDown(state.dispose);
    await state.addVehicle(Vehicle(
        id: 'a',
        make: 'Toyota',
        model: 'HiLux',
        taxMethod: TaxMethod.centsPerKm,
        initialOdometer: 100));
    state.recordTrip(Trip(
        id: 't',
        vehicleId: 'a',
        date: DateTime.now(),
        purpose: 'Business',
        distanceKm: 10));
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state, child: const MaterialApp(home: MainScaffoldScreen())));
    await tester.pumpAndSettle();
    final nav = find.byType(ScaffoldBottomNavBar);
    Future<void> tab(String name) async {
      await tester.tap(find.descendant(of: nav, matching: find.text(name)));
      await tester.pumpAndSettle();
    }

    await tester.ensureVisible(find.text('Review 1 record'));
    await tester.tap(find.text('Review 1 record'));
    await tester.pumpAndSettle();
    expect(find.byType(EvidenceReviewScreen), findsOneWidget);
    expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'All to review'))
            .selected,
        true);
    Navigator.of(tester.element(find.byType(EvidenceReviewScreen))).pop();
    await tester.pumpAndSettle();

    await tab('Expenses');
    expect(tester.widget<ScaffoldBottomNavBar>(nav).currentIndex, 2);
    await tab('Home');
    await tab('Expenses');
    expect(tester.widget<ScaffoldBottomNavBar>(nav).currentIndex, 2);

    await tab('Home');
    await tester.scrollUntilVisible(find.text('View all'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('View all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View all'));
    await tester.pumpAndSettle();
    expect(tester.widget<ScaffoldBottomNavBar>(nav).currentIndex, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final method in [TaxMethod.centsPerKm, TaxMethod.logbook]) {
    testWidgets(
        'historical ${method.name} capture asks for actual date in selected year',
        (tester) async {
      final state = AppState();
      addTearDown(state.dispose);
      await state.addVehicle(Vehicle(
          id: 'a', make: 'Toyota', model: 'HiLux', initialOdometer: 100));
      await state.addVehicle(Vehicle(
          id: 'b',
          make: 'Ford',
          model: 'Ranger',
          taxMethod: method,
          initialOdometer: 100));
      state.selectVehicle('a');
      await tester.pumpWidget(MaterialApp(
          home: EvidenceReviewScreen(
              appState: state, vehicleId: 'b', financialYear: '2025-26')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('No records in this financial year'));
      await tester.pumpAndSettle();
      expect(find.text('Choose the date you drove'), findsOneWidget);
      await tester.tap(find.text('Choose the date you drove'));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<DatePickerDialog>(find.byType(DatePickerDialog))
              .initialDate,
          DateTime(2025, 7, 1));
      expect(state.primaryVehicle?.id, 'a');
      expect(state.trips, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
