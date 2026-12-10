import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/dashboard/evidence_home_screen.dart';
import 'package:kiloclaim/ui/screens/home/widgets/trips_ledger_tab.dart';
import 'package:kiloclaim/ui/screens/workflow/workflow_trip_editor.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Prominent 1-Tap Batch Review (>5 Pending Trips)', () {
    late AppState appState;
    late Vehicle vehicle;

    setUp(() async {
      appState = AppState();
      vehicle = Vehicle(
        id: 'v_hilux',
        make: 'Toyota',
        model: 'HiLux',
        regoPlate: 'TT222 (NSW)',
        initialOdometer: 15000.0,
        taxMethod: TaxMethod.centsPerKm,
      );
      await appState.addVehicle(vehicle);
    });

    Widget wrap(Widget child) {
      return ChangeNotifierProvider<AppState>.value(
        value: appState,
        child: MaterialApp(
          home: child,
        ),
      );
    }

    void addPendingTrips(int count) {
      for (int i = 1; i <= count; i++) {
        appState.recordTrip(
          Trip(
            id: 'pending_trip_$i',
            vehicleId: 'v_hilux',
            distanceKm: 12.0 + i,
            date: DateTime(2026, 11, 20).subtract(Duration(days: i)),
            purpose: '', // Empty purpose triggers TripReviewItem
            startOdometer: 15000.0 + (i * 20),
            endOdometer: 15012.0 + (i * 20) + i,
            classification: TripClassification.unclassified,
            originAddress: 'Job Site $i',
            destinationAddress: 'Supplier Depot $i',
            taxMethod: TaxMethod.centsPerKm,
          ),
        );
      }
    }

    for (final count in [3, 7]) {
      testWidgets(
          'Review queue keeps all $count reasons pending until the user confirms',
          (tester) async {
        addPendingTrips(count);
        await tester.pumpWidget(wrap(TripsLedgerTab(appState: appState)));
        await tester.pumpAndSettle();
        final filter = find.text('Needs review  $count');
        expect(filter, findsOneWidget);
        await tester.tap(filter);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Review').first);
        await tester.pumpAndSettle();
        expect(find.byType(WorkflowTripEditor), findsOneWidget);
        expect(appState.trips.every((t) => t.purpose.isEmpty), isTrue);
      });
    }
    testWidgets(
        'EvidenceHomeScreen shows unified Review records CTA when pending trips <= 5',
        (tester) async {
      addPendingTrips(3);
      await tester.pumpWidget(wrap(const EvidenceHomeScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Review records'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-1tap-batch-review-btn')),
          findsNothing);
    });

    testWidgets(
        'EvidenceHomeScreen keeps clean Review records CTA when pending trips > 5',
        (tester) async {
      addPendingTrips(8);
      await tester.pumpWidget(wrap(const EvidenceHomeScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Review records'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-1tap-batch-review-btn')),
          findsNothing);
    });
  });
}
