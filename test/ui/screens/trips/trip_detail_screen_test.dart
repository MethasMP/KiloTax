import 'package:flutter_map/flutter_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/utils/formatters.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/trips/trip_detail_screen.dart';
import 'package:kiloclaim/ui/screens/trips/widgets/bulky_tools_toggle_chip.dart';

void main() {
  late AppState appState;

  setUp(() {
    appState = AppState();
    appState.addVehicle(
      Vehicle(
        id: 'v1',
        make: 'Ford',
        model: 'Ranger',
        regoPlate: 'TRD-999',
        initialOdometer: 15000.0,
        tradeToolsRegisteredAt: DateTime.now(),
      ),
    );
  });

  testWidgets('saved endpoints show a street map without inventing a route',
      (tester) async {
    final trip = Trip(
      id: 'coordinate-only',
      vehicleId: 'v1',
      date: DateTime(2026, 11, 30, 9),
      enteredEndDate: DateTime(2026, 11, 30, 10),
      distanceKm: 7.5,
      purpose: 'Site visit',
      startLat: -33.879163,
      startLng: 151.197150,
      endLat: -33.901350,
      endLng: 151.178339,
    );
    await tester.pumpWidget(MaterialApp(
      home: TripDetailScreen(trip: trip, appState: appState),
    ));
    final start = find.byKey(const ValueKey('trip-route-start'));
    final end = find.byKey(const ValueKey('trip-route-end'));
    expect(tester.getTopLeft(start).dy, lessThan(tester.getTopLeft(end).dy));
    expect(
        find.descendant(
            of: end,
            matching: find.text(Formatters.dateTime(trip.recordedEndDate!))),
        findsOneWidget);
    expect(find.byType(FlutterMap), findsNothing);
    final map = find.text('Show route map');
    await tester.ensureVisible(map);
    await tester.tap(map);
    await tester.pumpAndSettle();
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byType(TileLayer), findsNothing);
    expect(tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers,
        hasLength(2));
    expect(find.byType(PolylineLayer), findsNothing);
    expect(find.text('Recorded locations only'), findsOneWidget);
  });

  testWidgets('saved trip with routePolyline displays its saved route',
      (tester) async {
    final trip = Trip(
      id: 'saved_trip_with_route',
      vehicleId: 'v1',
      date: DateTime(2026, 11, 30),
      distanceKm: 10.1,
      purpose: '',
      startLat: -33.864,
      startLng: 151.201,
      endLat: -33.911,
      endLng: 151.155,
      routePolyline: '_p~iF~ps|U_ulLnnqC_mqNvxq`@',
    );
    await tester.pumpWidget(MaterialApp(
      home: TripDetailScreen(trip: trip, appState: appState),
    ));

    final end = find.byKey(const ValueKey('trip-route-end'));
    expect(
        find.descendant(
            of: end, matching: find.text(Formatters.dateTime(trip.date))),
        findsNothing);
    final map = find.text('Show route map');
    await tester.ensureVisible(map);
    await tester.tap(map);
    await tester.pumpAndSettle();
    final layer = tester.widget<PolylineLayer>(find.byType(PolylineLayer));
    expect(layer.polylines.single.points.length, greaterThan(2));
    expect(find.text('Saved route'), findsOneWidget);
  });

  group('TripDetailScreen Smart Auto-Suggestion & Thumb Orbit', () {
    testWidgets('keeps ATO guidance behind a secondary action', (tester) async {
      final trip = Trip(
        id: 't_bunnings_detail',
        vehicleId: 'v1',
        date: DateTime.now(),
        distanceKm: 22.0,
        purpose: '?',
        originAddress: 'Home Workshop, Melbourne',
        destinationAddress: 'Bunnings Warehouse Notting Hill',
        classification: TripClassification.business,
      );
      appState.recordTrip(trip);

      await tester.pumpWidget(
        MaterialApp(
          home: TripDetailScreen(
            trip: trip,
            appState: appState,
          ),
        ),
      );

      expect(find.text('ATO guidance'), findsOneWidget);
      expect(find.textContaining('Required by ATO'), findsNothing);
    });

    testWidgets('tapping Bulky Tools toggle activates Bulky Tools',
        (tester) async {
      final trip = Trip(
        id: 't_claim_banner',
        vehicleId: 'v1',
        date: DateTime.now(),
        distanceKm: 15.0,
        purpose: 'Collect replacement circuit breakers for the Carlton repair',
        originAddress: 'Home',
        destinationAddress: "Middy's Electrical Supplies",
        classification: TripClassification.business,
      );
      appState.recordTrip(trip);

      await tester.pumpWidget(
        MaterialApp(
          home: TripDetailScreen(
            trip: trip,
            appState: appState,
          ),
        ),
      );

      // Scroll to the evidence control before tapping on compact viewports.
      await tester.ensureVisible(find.byType(BulkyToolsToggleChip));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BulkyToolsToggleChip));
      await tester.pumpAndSettle();

      final updatedTrip = appState.trips.firstWhere((t) => t.id == trip.id);
      expect(updatedTrip.purpose, contains('Bulky Tools Carried'));
      expect(find.text('Bulky Tools claimed'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('keeps classification within bottom thumb reach',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final trip = Trip(
        id: 'thumb-reach',
        vehicleId: 'v1',
        date: DateTime.now(),
        distanceKm: 18,
        purpose: '',
      );
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            size: const Size(320, 568),
            textScaler: TextScaler.linear(2),
          ),
          child: child!,
        ),
        home: TripDetailScreen(trip: trip, appState: appState),
      ));

      final button = find.widgetWithText(OutlinedButton, 'Business');
      final viewport = tester.getRect(find.byType(Scaffold));
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      expect(tester.getCenter(button).dy, greaterThan(viewport.height * 2 / 3));
      await tester.drag(
          find.byType(SingleChildScrollView).first, const Offset(0, -350));
      await tester.pumpAndSettle();
      expect(button.hitTestable(), findsOneWidget);
    });

    testWidgets(
        '1-tap classification toggle switches between Business and Personal',
        (tester) async {
      final trip = Trip(
        id: 't_toggle_class',
        vehicleId: 'v1',
        date: DateTime.now(),
        distanceKm: 14.0,
        purpose: 'Site inspection',
        originAddress: 'Home',
        destinationAddress: 'Site B',
        classification: TripClassification.business,
      );
      appState.recordTrip(trip);

      await tester.pumpWidget(
        MaterialApp(
          home: TripDetailScreen(
            trip: trip,
            appState: appState,
          ),
        ),
      );

      // Verify initial state shows Business and Personal buttons
      expect(find.text('Business'), findsOneWidget);
      expect(find.text('Personal'), findsOneWidget);

      // Tap Personal toggle
      await tester.tap(find.text('Personal'));
      await tester.pumpAndSettle();

      var updated = appState.trips.firstWhere((t) => t.id == trip.id);
      expect(updated.classification, equals(TripClassification.personal));

      // Purpose and Bulky Tools should be hidden for Personal trips
      expect(find.text('Purpose'), findsNothing);
      expect(find.text('Heavy Tools & Gear (>20kg)'), findsNothing);
      final record = find.text('Trip record');
      await tester.ensureVisible(record);
      await tester.tap(record);
      await tester.pumpAndSettle();
      expect(find.text('Vehicle'), findsOneWidget);
      expect(find.text('Notes / Job'), findsOneWidget);

      // Tap Business toggle
      await tester.tap(find.text('Business'));
      await tester.pumpAndSettle();

      updated = appState.trips.firstWhere((t) => t.id == trip.id);
      expect(updated.classification, equals(TripClassification.business));

      // Purpose and Bulky Tools should be restored for Business trips
      expect(find.text('Purpose'), findsOneWidget);
      expect(find.text('Heavy Tools & Gear (>20kg)'), findsOneWidget);
    });

    testWidgets('tapping Done button dismisses the screen', (tester) async {
      final trip = Trip(
        id: 't_done_dismiss',
        vehicleId: 'v1',
        date: DateTime.now(),
        distanceKm: 10.0,
        purpose: 'Client visit',
        classification: TripClassification.business,
      );
      appState.recordTrip(trip);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  TripDetailScreen.show(context,
                      trip: trip, appState: appState);
                },
                child: const Text('Open Detail'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Detail'));
      await tester.pumpAndSettle();

      expect(find.text('Trip detail'), findsOneWidget);

      // Scroll to Done and tap
      await tester.ensureVisible(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      // Screen popped back
      expect(find.text('Trip detail'), findsNothing);
      expect(find.text('Open Detail'), findsOneWidget);
    });

    testWidgets(
        'shows honest fallbacks for missing addresses/odometer and 48dp toggle',
        (tester) async {
      await appState.addVehicle(
        Vehicle(
          id: 'v_log',
          make: 'Isuzu',
          model: 'D-Max',
          regoPlate: 'LOG-123',
          initialOdometer: 10000.0,
          taxMethod: TaxMethod.logbook,
        ),
      );
      final trip = Trip(
        id: 't_missing',
        vehicleId: 'v_log',
        date: DateTime.now(),
        distanceKm: 12.0,
        purpose: 'Site visit',
        classification: TripClassification.business,
      );
      appState.recordTrip(trip);

      await tester.pumpWidget(
        MaterialApp(
          home: TripDetailScreen(trip: trip, appState: appState),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Start not recorded'), findsOneWidget);
      expect(find.text('Destination not recorded'), findsOneWidget);
      final record = find.text('Trip record');
      await tester.ensureVisible(record);
      await tester.tap(record);
      await tester.pumpAndSettle();
      expect(find.text('Not recorded'), findsOneWidget);
      expect(find.text('0 → 0 km'), findsNothing);

      final business = find.widgetWithText(OutlinedButton, 'Business');
      expect(tester.getSize(business).height, greaterThanOrEqualTo(48));
    });
  });
}
