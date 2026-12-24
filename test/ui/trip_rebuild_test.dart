import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/tax_summary.dart';
import 'package:kiloclaim/ui/screens/home/widgets/trips_ledger_tab.dart';
import 'package:kiloclaim/ui/screens/trips/trip_detail_screen.dart';
import 'package:kiloclaim/ui/screens/cpk/cpk_trip_entry_screen.dart';
import '../support/main_menu_fixtures.dart';

class _TripState extends AuditState {
  int reads = 0;
  @override
  TaxSummary get taxSummary {
    reads++;
    return super.taxSummary;
  }

  void unrelatedUpdate() => notifyListeners();
}

void main() {
  late _TripState state;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    state = _TripState();
    await state.addVehicle(Vehicle(
        payloadKg: 900, seatingCapacity: 5, id: 'car',
        make: 'Ford',
        model: 'Ranger',
        regoPlate: 'TEST',
        initialOdometer: 10000,
        taxMethod: TaxMethod.centsPerKm));
  });
  tearDown(() => state.dispose());
  testWidgets(
      'a background notification keeps both screens intact but edits appear',
      (tester) async {
    final trip = Trip(
        id: 'trip',
        vehicleId: 'car',
        date: DateTime.now(),
        purpose: 'Deliver timber for Wilson renovation',
        originAddress: 'Depot',
        destinationAddress: 'Bondi',
        classification: TripClassification.business,
        distanceKm: 10);
    state.recordTrip(trip);
    await tester.pumpWidget(MaterialApp(
        home: IndexedStack(children: [
      TripsLedgerTab(appState: state),
      TripDetailScreen(appState: state, trip: trip)
    ])));
    await tester.pumpAndSettle();
    final labels = find.text(trip.purpose, skipOffstage: false);
    expect(labels, findsNWidgets(2));
    final before = tester.widgetList<Text>(labels).toList();
    state.unrelatedUpdate();
    await tester.pump();
    expect(tester.widgetList<Text>(labels).toList(), before);
    final edited = trip.copyWith(purpose: 'Inspect roof at Bondi workshop');
    await state.saveTripChecked(edited);
    await tester.pumpAndSettle();
    expect(find.text(edited.purpose, skipOffstage: false), findsNWidgets(2));
  });
  testWidgets(
      'typing changes the estimate without recalculating annual records',
      (tester) async {
    await tester
        .pumpWidget(MaterialApp(home: CpkTripEntryScreen(appState: state)));
    final tile = find.text('Deduction estimate');
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    final before = state.reads;
    expect(before, greaterThan(0));
    for (final km in ['1', '12', '12.5']) {
      await tester.enterText(find.byType(TextField).first, km);
      await tester.pump();
    }
    expect(state.reads, before);
    expect(
        find.textContaining(
            '${(state.activeTaxRule.centsPerKmMaxKm - 12.5).toStringAsFixed(1)} km remaining'),
        findsOneWidget);
  });
}
