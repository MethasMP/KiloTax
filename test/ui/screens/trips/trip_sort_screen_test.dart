import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/config/map_tile_config.dart';
import 'package:kiloclaim/core/utils/formatters.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/trips/trip_sort_screen.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TripSortScreen', () {
    late AppState appState;
    late Vehicle cpkVehicle;
    late Vehicle logbookVehicle;

    setUp(() async {
      appState = AppState();
      cpkVehicle = Vehicle(
        payloadKg: 900, seatingCapacity: 5, id: 'v_cpk',
        make: 'Toyota',
        model: 'HiLux',
        regoPlate: 'TRD-001',
        initialOdometer: 10000,
        taxMethod: TaxMethod.centsPerKm,
      );
      logbookVehicle = Vehicle(
        payloadKg: 900, seatingCapacity: 5, id: 'v_log',
        make: 'Ford',
        model: 'Ranger',
        regoPlate: 'LOG-999',
        initialOdometer: 20000,
        taxMethod: TaxMethod.logbook,
      );
      await appState.addVehicle(cpkVehicle);
      await appState.addVehicle(logbookVehicle);
    });

    Widget wrap(Widget child) {
      return ChangeNotifierProvider<AppState>.value(
        value: appState,
        child: MaterialApp(
          home: child,
        ),
      );
    }

    Trip makeTrip({
      required String id,
      String vehicleId = 'v_cpk',
      double distanceKm = 18.5,
      DateTime? date,
      String origin = '12 Smith St, Parramatta',
      String destination = '44 George St, Sydney',
      TaxMethod taxMethod = TaxMethod.centsPerKm,
      double? startLat,
      double? startLng,
      double? endLat,
      double? endLng,
      List<String> linkedExpenseIds = const [],
    }) {
      final trip = Trip(
        id: id,
        vehicleId: vehicleId,
        distanceKm: distanceKm,
        date: date ?? DateTime.now().subtract(const Duration(days: 1)),
        purpose: '',
        startOdometer: 10000,
        endOdometer: 10000 + distanceKm,
        classification: TripClassification.unclassified,
        originAddress: origin,
        destinationAddress: destination,
        taxMethod: taxMethod,
        startLat: startLat,
        startLng: startLng,
        endLat: endLat,
        endLng: endLng,
        linkedExpenseIds: linkedExpenseIds,
      );
      appState.recordTrip(trip);
      return trip;
    }

    testWidgets(
        'renders top progress, hero metrics for Cents/km (\$ POTENTIAL) and Logbook (LOGBOOK without CPK dollars)',
        (tester) async {
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      const months = [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ];
      final expectedDatePill =
          'YESTERDAY · ${months[yesterday.month - 1]} ${yesterday.day}';

      final cpkTrip = makeTrip(
        id: 't_cpk',
        vehicleId: cpkVehicle.id,
        distanceKm: 20.0,
        date: yesterday,
        taxMethod: TaxMethod.centsPerKm,
      );
      final logbookTrip = makeTrip(
        id: 't_log',
        vehicleId: logbookVehicle.id,
        distanceKm: 35.0,
        date: yesterday,
        taxMethod: TaxMethod.logbook,
      );

      await tester.pumpWidget(
        wrap(
          TripSortScreen(
            appState: appState,
            trips: [cpkTrip, logbookTrip],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final expectedPotential = Formatters.currency(
        20.0 * appState.activeTaxRule.centsPerKmRate,
      );
      expect(find.text('2 drives left'), findsOneWidget);
      expect(find.text(Formatters.distance(20.0)), findsOneWidget);
      expect(find.text(expectedDatePill), findsOneWidget);
      expect(find.text(expectedPotential), findsOneWidget);
      expect(find.text('POTENTIAL'), findsOneWidget);
      expect(find.text('LOGBOOK'), findsNothing);

      // Advance to the Logbook trip
      await tester.tap(find.text('Skip for now'));
      await tester.pumpAndSettle();

      expect(find.text('1 drive left'), findsOneWidget);
      expect(find.text(Formatters.distance(35.0)), findsOneWidget);
      expect(find.text('LOGBOOK'), findsOneWidget);
      expect(find.text('EST. SHARE'), findsOneWidget);
      expect(find.text('POTENTIAL'), findsNothing);
      final logbookCpkDollars = Formatters.currency(
        35.0 * appState.activeTaxRule.centsPerKmRate,
      );
      expect(find.text(logbookCpkDollars), findsNothing);
    });

    testWidgets(
        'Business requires a purpose and 1-tap Personal classifies in AppState, decrement drives left, and reach Done state',
        (tester) async {
      final t1 = makeTrip(id: 't_1');
      final t2 = makeTrip(id: 't_2');

      await tester.pumpWidget(
        wrap(
          TripSortScreen(
            appState: appState,
            trips: [t1, t2],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2 drives left'), findsOneWidget);

      await tester.tap(find.text('Business'));
      await tester.pumpAndSettle();

      expect(appState.trips.firstWhere((t) => t.id == 't_1').classification,
          TripClassification.unclassified);
      expect(find.text('Business purpose'), findsOneWidget);
      await tester.tap(find.text('Trade Supplies (Bunnings)'));
      await tester.pumpAndSettle();
      final savedT1 = appState.trips.firstWhere((t) => t.id == 't_1');
      expect(savedT1.classification, TripClassification.business);
      expect(find.text('1 drive left'), findsOneWidget);

      await tester.tap(find.text('Personal'));
      await tester.pumpAndSettle();

      final savedT2 = appState.trips.firstWhere((t) => t.id == 't_2');
      expect(savedT2.classification, TripClassification.personal);
      expect(find.text('0 drives left'), findsOneWidget);
      expect(find.text('All caught up'), findsOneWidget);
      expect(find.text('2 classified · 0 skipped'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
    });

    testWidgets('Skip for now advances without classifying', (tester) async {
      final t1 = makeTrip(id: 't_skip_1');
      final t2 = makeTrip(id: 't_skip_2');

      await tester.pumpWidget(
        wrap(
          TripSortScreen(
            appState: appState,
            trips: [t1, t2],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Skip for now'));
      await tester.pumpAndSettle();

      final savedT1 = appState.trips.firstWhere((t) => t.id == 't_skip_1');
      expect(savedT1.classification, TripClassification.unclassified);
      expect(find.text('1 drive left'), findsOneWidget);

      await tester.tap(find.text('Skip for now'));
      await tester.pumpAndSettle();

      expect(find.text('All caught up'), findsOneWidget);
      expect(find.text('0 classified · 2 skipped'), findsOneWidget);
    });

    testWidgets(
        'long-press on Business opens ATO purpose sheet and persists classification + selected purpose',
        (tester) async {
      final t1 = makeTrip(id: 't_purpose_1');

      await tester.pumpWidget(
        wrap(
          TripSortScreen(
            appState: appState,
            trips: [t1],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Business'));
      await tester.pumpAndSettle();

      expect(find.text('Business purpose'), findsOneWidget);
      expect(find.text('Client Visit'), findsOneWidget);
      expect(find.text('Trade Supplies (Bunnings)'), findsOneWidget);
      expect(find.text('Site-to-Site'), findsOneWidget);
      expect(find.text('Bulky Tools'), findsOneWidget);

      await tester.tap(find.text('Trade Supplies (Bunnings)'));
      await tester.pumpAndSettle();

      final saved = appState.trips.firstWhere((t) => t.id == 't_purpose_1');
      expect(saved.classification, TripClassification.business);
      expect(saved.purpose, 'Trade Supplies (Bunnings)');
      expect(find.text('All caught up'), findsOneWidget);
    });

    testWidgets('floating suggestion pill (Apply) classifies and advances',
        (tester) async {
      final expense = VehicleExpense(
        id: 'exp_bunnings',
        vehicleId: cpkVehicle.id,
        date: DateTime.now(),
        amount: 64.50,
        category: ExpenseCategory.toolsMaterials,
        supplier: 'Bunnings',
        linkedTripId: 't_suggest_1',
      );
      appState.recordExpense(expense);

      final t1 = makeTrip(
        id: 't_suggest_1',
        origin: '12 Smith St, Parramatta',
        destination: 'Bunnings Warehouse Parramatta',
        linkedExpenseIds: const ['exp_bunnings'],
      );

      await tester.pumpWidget(
        wrap(
          TripSortScreen(
            appState: appState,
            trips: [t1],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Looks like Supplies Run (Bunnings)'), findsOneWidget);
      expect(find.text('· Apply'), findsOneWidget);

      await tester.tap(find.text('· Apply'));
      await tester.pumpAndSettle();

      final saved = appState.trips.firstWhere((t) => t.id == 't_suggest_1');
      expect(saved.classification, TripClassification.business);
      expect(saved.purpose, 'Supplies Run (Bunnings)');
      expect(find.text('All caught up'), findsOneWidget);
    });

    testWidgets(
        'uses MapTileConfig offline grid fallback with zero OSM warnings',
        (tester) async {
      expect(MapTileConfig.buildTileLayer(), isNull);

      final t1 = makeTrip(
        id: 't_map_1',
        startLat: -33.8150,
        startLng: 151.0011,
        endLat: -33.8688,
        endLng: 151.2093,
      );

      final loggedMessages = <String>[];
      final previousDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) loggedMessages.add(message);
      };

      try {
        await tester.pumpWidget(
          wrap(
            TripSortScreen(
              appState: appState,
              trips: [t1],
            ),
          ),
        );
        await tester.pumpAndSettle();
      } finally {
        debugPrint = previousDebugPrint;
      }

      final osmWarnings = loggedMessages.where(
        (m) =>
            m.contains('flutter_map') ||
            m.contains('tile.openstreetmap.org') ||
            m.contains('tile.osm.org'),
      );
      expect(osmWarnings, isEmpty);
    });
  });
}
