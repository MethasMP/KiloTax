import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/ui/screens/home/widgets/trips_ledger_tab.dart';
import 'package:kiloclaim/ui/widgets/vertical_timeline_entry.dart';
import '../support/main_menu_fixtures.dart' as fixtures;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('timeline connects trips on the same day at large text sizes',
      (tester) async {
    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = await fixtures.seed(TaxMethod.centsPerKm, empty: true);
    addTearDown(state.dispose);
    final morning = DateTime(2026, 11, 30, 8);
    for (final (id, time) in [
      ('older', morning.subtract(const Duration(days: 1))),
      ('morning', morning),
      ('afternoon', morning.add(const Duration(hours: 6))),
    ]) {
      state.recordTrip(Trip(
        id: id,
        date: time,
        distanceKm: 12,
        vehicleId: 'audit',
        purpose: 'Deliver supplies to the workshop',
        classification: TripClassification.business,
      ));
    }
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(2)),
        child: child!,
      ),
      home: TripsLedgerTab(appState: state, financialYear: '2026-27'),
    ));
    await tester.pumpAndSettle();
    final list = find.byType(CustomScrollView);
    for (final (id, above, below) in [
      ('afternoon', false, true),
      ('morning', true, false),
      ('older', false, false),
    ]) {
      final entry = find.byKey(ValueKey('trip-timeline-$id'));
      await tester.scrollUntilVisible(entry, 150,
          scrollable: find
              .descendant(
                of: list,
                matching: find.byType(Scrollable),
              )
              .first);
      final timeline = tester.widget<VerticalTimelineEntry>(entry);
      expect(timeline.connectAbove, above);
      expect(timeline.connectBelow, below);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('review deep link shows reasons and keeps completed trips hidden',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = await fixtures.seed(TaxMethod.centsPerKm);
    addTearDown(state.dispose);
    await tester.pumpWidget(MaterialApp(
      home: TripsLedgerTab(appState: state, initialFilter: 'Needs review'),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Choose business or personal'), findsOneWidget);
    expect(find.text('Review trip'), findsOneWidget);
    expect(find.text('Smith renovation'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty filter returns to all instead of suggesting a new trip',
      (tester) async {
    final state = await fixtures.seed(TaxMethod.logbook, empty: true);
    addTearDown(state.dispose);
    state.recordTrip(Trip(
      id: 'done',
      enteredEndDate: DateTime.now(),
      startOdometer: 100,
      endOdometer: 104,
      vehicleId: 'audit',
      date: DateTime.now(),
      distanceKm: 4,
      purpose: 'Pick up materials for Wilson renovation',
      classification: TripClassification.business,
      destinationAddress: 'Wilson renovation',
    ));
    await tester.pumpWidget(MaterialApp(
      home: TripsLedgerTab(appState: state, initialFilter: 'Needs review'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('No trips match your filters'), findsOneWidget);
    expect(find.text('Add a trip'), findsNothing);
    await tester.tap(find.text('Show all trips'));
    await tester.pumpAndSettle();
    expect(find.text('Wilson renovation'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'explicit vehicle and financial year scope the deep linked ledger',
      (tester) async {
    final state = await fixtures.seed(TaxMethod.logbook);
    addTearDown(state.dispose);
    await state.addVehicle(Vehicle(
      id: 'second',
      make: 'Toyota',
      model: 'Corolla',
      regoPlate: 'SECOND',
      initialOdometer: 100,
      taxMethod: TaxMethod.logbook,
    ));
    state.selectVehicle('audit');
    state.recordTrip(Trip(
      id: 'archived',
      vehicleId: 'second',
      date: DateTime(2021, 8, 2),
      distanceKm: 5,
      purpose: 'Inspect Wilson renovation',
      classification: TripClassification.business,
      destinationAddress: 'Archived site',
    ));
    await tester.pumpWidget(MaterialApp(
      home: TripsLedgerTab(
          appState: state,
          initialVehicleId: 'second',
          financialYear: '2021-22'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('FY 2021-22'), findsOneWidget);
    expect(find.text('Archived site'), findsOneWidget);
    expect(find.text('Smith renovation'), findsNothing);
    expect(state.primaryVehicle?.id, 'audit');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'empty state shows Auto-tracking status, logbook status, and 48dp CTA',
      (tester) async {
    final state = await fixtures.seed(TaxMethod.logbook, empty: true);
    addTearDown(state.dispose);
    await tester.pumpWidget(MaterialApp(home: TripsLedgerTab(appState: state)));
    await tester.pumpAndSettle();

    expect(find.text('Auto-tracking: Off'), findsOneWidget);
    final pillInkWell = find.ancestor(
      of: find.text('Auto-tracking: Off'),
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(pillInkWell).height, greaterThanOrEqualTo(48.0));
    expect(find.text('No trips yet'), findsOneWidget);
    expect(find.text('Logbook has not started'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    final ctaSize =
        tester.getSize(find.widgetWithText(FilledButton, 'Add a trip'));
    expect(ctaSize.height, greaterThanOrEqualTo(48.0));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'empty state shows Auto-tracking: Ready when Bluetooth and background location are configured',
      (tester) async {
    const location = MethodChannel('flutter.baseflow.com/geolocator');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(location, (call) async {
      if (call.method == 'isLocationServiceEnabled') return true;
      if (call.method == 'checkPermission') return 3;
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(location, null));

    final state = await fixtures.seed(TaxMethod.logbook, empty: true);
    addTearDown(state.dispose);
    state.updatePrimaryVehicleBluetoothDevice('HiLux BT');
    await state.refreshLocationPermission();

    await tester.pumpWidget(MaterialApp(home: TripsLedgerTab(appState: state)));
    await tester.pumpAndSettle();

    expect(find.text('Auto-tracking: Ready'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'trip list prioritises purpose and retains linked evidence in the record',
      (tester) async {
    final state = await fixtures.seed(TaxMethod.centsPerKm, empty: true);
    addTearDown(state.dispose);
    state.recordExpense(VehicleExpense(
      id: 'exp-1',
      vehicleId: 'audit',
      date: DateTime.now(),
      amount: 45.0,
      supplier: 'BP',
      category: ExpenseCategory.fuel,
    ));
    state.recordTrip(Trip(
      id: 'ev-trip',
      vehicleId: 'audit',
      date: DateTime.now(),
      distanceKm: 18.4,
      purpose: 'Site inspection',
      classification: TripClassification.business,
      destinationAddress: '12 Oak St',
      evidenceSource: 'auto_telemetry',
      linkedExpenseIds: const ['exp-1'],
      jobReference: 'JOB-42',
    ));
    await tester.pumpWidget(MaterialApp(home: TripsLedgerTab(appState: state)));
    await tester.pumpAndSettle();

    expect(find.text('Site inspection'), findsOneWidget);
    expect(state.trips.single.linkedExpenseIds, contains('exp-1'));
    expect(state.trips.single.jobReference, 'JOB-42');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a fuel link does not become the purpose of a journey',
      (tester) async {
    final state = await fixtures.seed(TaxMethod.centsPerKm, empty: true);
    addTearDown(state.dispose);
    state.recordTrip(Trip(
      id: 'corr-trip',
      vehicleId: 'audit',
      date: DateTime.now(),
      distanceKm: 22.0,
      purpose: 'Job site visit',
      classification: TripClassification.business,
      destinationAddress: '45 Pine Rd',
      evidenceLinks: [
        TripEvidenceLink(
          id: 'link-1',
          tripId: 'corr-trip',
          expenseId: 'fuel-1',
          linkKind: EvidenceLinkKind.corroboration,
        ),
      ],
    ));
    await tester.pumpWidget(MaterialApp(home: TripsLedgerTab(appState: state)));
    await tester.pumpAndSettle();

    expect(find.text('Job site visit'), findsOneWidget);
    expect(find.text('Fuel proof'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
