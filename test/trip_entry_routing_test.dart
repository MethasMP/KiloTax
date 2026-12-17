import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/cpk/cpk_trip_entry_screen.dart';
import 'package:kiloclaim/ui/screens/logbook/logbook_trip_entry_screen.dart';
import 'package:kiloclaim/ui/screens/trips/trip_detection_screen.dart';

void main() {
  testWidgets(
      'review follows captured vehicle and manual entry follows primary',
      (tester) async {
    final state = AppState()
      ..addVehicle(Vehicle(
          id: 'main',
          make: 'Ford',
          model: 'Ranger',
          regoPlate: 'TEST',
          initialOdometer: 0,
          taxMethod: TaxMethod.centsPerKm));
    addTearDown(state.dispose);
    state.addVehicle(Vehicle(
        id: 'other',
        make: 'Ford',
        model: 'Ranger',
        regoPlate: 'OTHER',
        initialOdometer: 123,
        taxMethod: TaxMethod.logbook));
    state.selectVehicle('other');
    state.startLiveDrive();
    state.selectVehicle('main');
    final trip =
        (await state.finishLiveDriveForReviewWithEnrichment(distanceKm: 10))!;
    expect(trip.vehicleId, 'other');
    expect(trip.startOdometer, 123);
    expect(trip.endOdometer, 133);
    expect(
        TripDetectionScreen.entryFor(state, null), isA<CpkTripEntryScreen>());
    final entry =
        TripDetectionScreen.entryFor(state, trip) as LogbookTripEntryScreen;
    expect(entry.vehicleId, 'other');
    expect(entry.detectedTrip, same(trip));
  });
}
