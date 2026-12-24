import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/home/widgets/trips_ledger_tab.dart';
import 'package:provider/provider.dart';

void main() {
  group('TripsLedgerTab Surgical Refactor Verification', () {
    late AppState appState;

    setUp(() {
      appState = AppState();
      appState.addVehicle(
        Vehicle(
          payloadKg: 900, seatingCapacity: 5, id: 'v_hilux',
          make: 'Toyota',
          model: 'HiLux',
          regoPlate: 'TT222 (NSW)',
          initialOdometer: 15000.0,
          taxMethod: TaxMethod.centsPerKm,
        ),
      );
    });

    Widget createTestWidget() {
      return ChangeNotifierProvider<AppState>.value(
        value: appState,
        child: MaterialApp(
          home: TripsLedgerTab(appState: appState),
        ),
      );
    }

    testWidgets(
        '1. AppBar displays clean activeVehicle.displayName without duplicate rego',
        (tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      // Vehicle display name is "Toyota HiLux (TT222 (NSW))"
      // Verify no duplicate like "Toyota HiLux (TT222 (NSW)) • TT222 (NSW)"
      expect(find.text('Toyota HiLux (TT222 (NSW))'), findsOneWidget);
      expect(find.textContaining('• TT222 (NSW)'), findsNothing);
    });

    testWidgets(
        '2. One footer add-trip action is available without a floating overlay',
        (tester) async {
      // Add a trip so that the screen is not in empty state
      appState.recordTrip(
        Trip(
          id: 'trip_1',
          vehicleId: 'v_hilux',
          distanceKm: 14.8,
          date: DateTime(2026, 10, 30),
          purpose: 'Client Site Inspection',
          startOdometer: 15000.0,
          endOdometer: 15014.8,
          classification: TripClassification.business,
          originAddress: 'Bunnings Port Melbourne',
          destinationAddress: 'Job Site, 42 Church St',
          taxMethod: TaxMethod.centsPerKm,
        ),
      );

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      // No FloatingActionButton
      expect(find.byType(FloatingActionButton), findsNothing);

      expect(find.widgetWithText(FilledButton, 'Add trip'), findsOneWidget);
    });

    testWidgets(
        '3. Trip cards show the destination, distance and a separate day heading',
        (tester) async {
      final tripCpk = Trip(
        id: 'trip_cpk',
        vehicleId: 'v_hilux',
        distanceKm: 14.8,
        date: DateTime(2026, 10, 30),
        purpose: 'Client Site Inspection & Materials Drop',
        startOdometer: 15000.0,
        endOdometer: 15014.8,
        classification: TripClassification.business,
        originAddress: 'Bunnings Port Melbourne',
        destinationAddress: 'Job Site Richmond',
        taxMethod: TaxMethod.centsPerKm,
      );
      appState.recordTrip(tripCpk);

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      expect(
          find.text('Client Site Inspection & Materials Drop'), findsOneWidget);
      expect(find.text('14.8 km'), findsOneWidget);
      expect(find.text('30 Oct 2026'), findsOneWidget);
      expect(find.text('Bunnings Port Melbourne → Job Site Richmond'),
          findsOneWidget);
    });

    testWidgets('4. Logbook vehicle trips do not show arbitrary dollar amounts',
        (tester) async {
      final logbookVehicle = Vehicle(
        payloadKg: 900, seatingCapacity: 5, id: 'v_ranger',
        make: 'Ford',
        model: 'Ranger',
        regoPlate: 'LOG-888',
        initialOdometer: 20000.0,
        taxMethod: TaxMethod.logbook,
      );
      appState.addVehicle(logbookVehicle);
      appState.selectVehicle(logbookVehicle.id);

      final tripLogbook = Trip(
        id: 'trip_logbook',
        vehicleId: 'v_ranger',
        distanceKm: 25.0,
        date: DateTime(2026, 10, 30),
        purpose: 'Site Delivery',
        startOdometer: 20000.0,
        endOdometer: 20025.0,
        classification: TripClassification.business,
        originAddress: 'Warehouse',
        destinationAddress: 'Site B',
        taxMethod: TaxMethod.logbook,
      );
      appState.recordTrip(tripLogbook);

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('20000.0 → 20025.0 km'), findsNothing);
      expect(find.text('+\$22.75'), findsNothing);
      final trip = find.byKey(const ValueKey('trip-timeline-trip_logbook'));
      await tester.ensureVisible(trip);
      await tester.pumpAndSettle();
      await tester
          .tap(find.descendant(of: trip, matching: find.text('Site Delivery')));
      await tester.pumpAndSettle();
      final record = find.text('Trip record');
      await tester.ensureVisible(record);
      await tester.tap(record);
      await tester.pumpAndSettle();
      expect(find.text('20000.0 → 20025.0 km'), findsOneWidget);
    });

    testWidgets('5. Trip needing review displays Review button',
        (tester) async {
      final unclassifiedTrip = Trip(
        id: 'trip_unclassified',
        vehicleId: 'v_hilux',
        distanceKm: 8.5,
        date: DateTime(2026, 10, 30),
        purpose: '',
        startOdometer: 15000.0,
        endOdometer: 15008.5,
        classification: TripClassification.unclassified,
        originAddress: 'Office',
        destinationAddress: 'Unknown Site',
        taxMethod: TaxMethod.centsPerKm,
      );
      appState.recordTrip(unclassifiedTrip);

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('Review trip'), findsOneWidget);
      expect(find.text('Sort all'), findsNothing);
    });

    testWidgets(
        '6. Batch sort bar appears for >=2 unclassified trips and hides for 1',
        (tester) async {
      for (int i = 1; i <= 2; i++) {
        appState.recordTrip(Trip(
          id: 'auto_$i',
          vehicleId: 'v_hilux',
          distanceKm: 10.0,
          date: DateTime(2026, 10, 30),
          purpose: '',
          startOdometer: 15000.0 + (i - 1) * 10,
          endOdometer: 15010.0 + (i - 1) * 10,
          classification: TripClassification.unclassified,
          taxMethod: TaxMethod.centsPerKm,
        ));
      }

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();
      expect(find.text('2 auto-trips ready to sort'), findsOneWidget);
      expect(find.text('Sort all'), findsOneWidget);
    });

    testWidgets(
        '7. CPK Business card shows deduction value while Logbook shows odometer span',
        (tester) async {
      appState.recordTrip(Trip(
        id: 'cpk_biz',
        vehicleId: 'v_hilux',
        distanceKm: 20.0,
        date: DateTime(2026, 10, 30),
        purpose: 'Supply run',
        startOdometer: 15000.0,
        endOdometer: 15020.0,
        classification: TripClassification.business,
        taxMethod: TaxMethod.centsPerKm,
      ));

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();
      expect(find.textContaining('~\$'), findsOneWidget);

      appState.updatePrimaryVehicleTaxMethod(TaxMethod.logbook);
      await tester.pumpAndSettle();
      expect(find.textContaining('~\$'), findsNothing);
      expect(find.text('15,000–15,020 km'), findsOneWidget);
    });
  });
}
