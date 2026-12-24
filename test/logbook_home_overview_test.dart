import 'package:flutter/material.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/logbook_schedule.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/logbook/logbook_home_overview.dart';

void main() {
  testWidgets(
      'Evidence review stays actionable on a narrow screen with large text',
      (tester) async {
    final state = AppState();
    var opened = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(2)),
      child: SizedBox(
          width: 320,
          child: SingleChildScrollView(
              child: LogbookHomeOverview(
            state: state,
            summary: state.taxSummary,
            findings: [
              (label: 'Add a business purpose', open: () => opened = true)
            ],
            reviewEvidence: () => opened = true,
            logTrip: () {},
            addReceipt: () {},
          ))),
    ))));
    expect(find.text('Start your 12-week logbook'), findsOneWidget);
    await tester.ensureVisible(find.text('Add a business purpose'));
    await tester.tap(find.text('Add a business purpose'));
    expect(opened, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Work distance precedes the saved work-use result',
      (tester) async {
    final state = AppState();
    state.addVehicle(Vehicle(
        payloadKg: 900,
        seatingCapacity: 5,
        id: 'v',
        make: 'Ford',
        model: 'Ranger',
        taxMethod: TaxMethod.logbook));
    final start = LogbookSchedule.day(DateTime.now(), -3);
    state.startLogbookPeriod(startDate: start, startingOdometer: 12000);
    state.recordTrip(Trip(
        id: 'one',
        vehicleId: 'v',
        date: start,
        purpose: 'Client visit',
        distanceKm: 30,
        startOdometer: 12000,
        endOdometer: 12030,
        destinationAddress: 'Parramatta'));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: LogbookHomeOverview(
                    state: state,
                    summary: state.taxSummary,
                    logTrip: () {},
                    addReceipt: () {})))));
    expect(find.textContaining('recorded for work in this period'),
        findsOneWidget);
    expect(find.textContaining('Parramatta'), findsOneWidget);
    expect(find.textContaining('work use'), findsNothing);
  });
  testWidgets('Closing the period uses the full odometer distance',
      (tester) async {
    final state = AppState();
    state.addVehicle(Vehicle(
        payloadKg: 900,
        seatingCapacity: 5,
        id: 'v',
        make: 'Ford',
        model: 'Ranger',
        taxMethod: TaxMethod.logbook));
    final start = LogbookSchedule.day(DateTime.now(), -85);
    state.startLogbookPeriod(startDate: start, startingOdometer: 12000);
    state.recordTrip(Trip(
        id: 'work',
        vehicleId: 'v',
        date: start,
        purpose: 'Client visit',
        distanceKm: 30,
        startOdometer: 12000,
        endOdometer: 12030));
    expect(
        state.finishReviewedLogbook(state.selectedLogbook!.id, 12100), isNull);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: LogbookHomeOverview(
                    state: state,
                    summary: state.taxSummary,
                    logTrip: () {},
                    addReceipt: () {})))));
    expect(find.textContaining('30', findRichText: true), findsWidgets);
    expect(state.selectedLogbook!.certifiedBusinessPercentage, 30);
    expect(find.textContaining('travelled in this period'), findsOneWidget);
    expect(find.textContaining('Estimated car deduction'), findsNothing);
  });
  for (final (age, title, action) in [
    (-1, 'Start your 12-week logbook', 'Enter opening odometer'),
    (0, 'Week 1 of 12', 'View period'),
    (60, 'Week 9 of 12', 'View period'),
    (77, 'Final week', 'View finish checklist'),
    (84, 'Record your closing odometer', 'Enter closing reading')
  ]) {
    testWidgets('Home shows $title and opens the correct action',
        (tester) async {
      final state = AppState();
      state.addVehicle(Vehicle(
          payloadKg: 900,
          seatingCapacity: 5,
          id: 'demo',
          initialOdometer: 10000,
          make: 'Toyota',
          model: 'Corolla',
          taxMethod: TaxMethod.logbook));
      if (age >= 0) {
        state.startLogbookPeriod(
            startDate: LogbookSchedule.day(DateTime.now(), -age),
            startingOdometer: 12000);
      }
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: LogbookHomeOverview(
                      state: state,
                      summary: state.taxSummary,
                      logTrip: () {},
                      addReceipt: () {})))));
      expect(find.text(title), findsOneWidget);
      await tester.ensureVisible(find.text(action));
      if (age < 0) {
        expect(find.text('Your recording period'), findsNothing);
      }
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(
          find.text(age < 0
              ? 'Set up logbook'
              : age >= 84
                  ? 'Save logbook period'
                  : 'Your logbook period'),
          findsOneWidget);
      if (age < 0) {
        final field = tester.widget<TextField>(find.byType(TextField).first);
        expect(field.controller!.text, isEmpty);
        final use = find.textContaining('Use previous reading');
        await tester.ensureVisible(use);
        await tester.tap(use);
        expect(double.parse(field.controller!.text), 10000);
      }
    });
  }
}
