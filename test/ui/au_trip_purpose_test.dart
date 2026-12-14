import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/ui/screens/cpk/cpk_trip_entry_screen.dart';
import '../support/main_menu_fixtures.dart';

void main() {
  test('entered end date survives local restore and synced review transport',
      () {
    final trip = Trip(
        id: 'overnight',
        vehicleId: 'v',
        date: DateTime(2026, 9, 1),
        enteredEndDate: DateTime(2026, 9, 2),
        purpose: 'Emergency repair');
    expect(Trip.fromJson(trip.toJson()).recordedEndDate, trip.enteredEndDate);
    final restored = Trip.fromJson({
      ...trip.toJson(),
      'enteredEndDate': null,
      'review': {'journeyEndDate': '2026-09-02', 'actor': 'user'}
    });
    expect(restored.recordedEndDate, trip.enteredEndDate);
    expect(restored.review, {'actor': 'user'});
  });

  testWidgets('a shop destination does not supply a business reason',
      (tester) async {
    final state = await seed(TaxMethod.centsPerKm, empty: true);
    addTearDown(state.dispose);
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                            builder: (_) =>
                                CpkTripEntryScreen(appState: state))),
                    child: const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '17.5');
    await tester.enterText(fields.at(1), 'Workshop');
    await tester.enterText(fields.at(2), 'Bunnings');
    await tester.tap(find.text('Save trip'));
    await tester.pumpAndSettle();
    expect(state.trips, isEmpty);
    await tester.pumpAndSettle(const Duration(seconds: 5));
    final purpose = find.widgetWithText(TextField, 'Business purpose');
    await tester.ensureVisible(purpose);
    await tester.enterText(purpose, 'Collect hinges for the Wilson repair');
    await tester.tap(find.text('Save trip'));
    await tester.pumpAndSettle();
    expect(state.trips.single.purpose, 'Collect hinges for the Wilson repair');
    await tester.pump(const Duration(seconds: 5));
  });
}
