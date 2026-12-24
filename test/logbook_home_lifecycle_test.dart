import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/logbook_schedule.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/state/app_state.dart';

void main() {
  test(
      'Opening, final week, extension and saved work use are scoped to the period',
      () {
    final app = AppState(), start = DateTime(2026, 10, 5);
    app.addVehicle(Vehicle(payloadKg: 900, seatingCapacity: 5, id: 'car', make: 'Toyota', model: 'Corolla'));
    app.startLogbookPeriod(startDate: start, startingOdometer: 12000);
    final p = app.selectedLogbook!;
    expect(LogbookSchedule(p, start).week, 1);
    expect(LogbookSchedule(p, DateTime(2026, 12, 21)).finalWeek, true);
    expect(LogbookSchedule(p, DateTime(2026, 12, 27)).due, false);
    expect(app.finishReviewedLogbook(p.id, 12100, now: DateTime(2026, 12, 27)),
        isNotNull);
    expect(app.extendOpenLogbook(p.id, now: DateTime(2026, 12, 28)), true);
    final end = DateTime(2027, 1, 4);
    app.recordTrip(Trip(
        id: 'in',
        vehicleId: 'car',
        startOdometer: 12000,
        endOdometer: 12060,
        distanceKm: 60,
        date: DateTime(2026, 12, 31),
        purpose: 'Visit job site',
        classification: TripClassification.business));
    expect(app.finishReviewedLogbook(p.id, 12040, now: end), isNotNull);
    expect(app.finishReviewedLogbook(p.id, 12100, now: end), isNull);
    expect(app.selectedLogbook!.endDate, DateTime(2027, 1, 3));
    app.recordTrip(Trip(
        id: 'after',
        vehicleId: 'car',
        startOdometer: 12100,
        endOdometer: 12120,
        distanceKm: 20,
        date: end,
        purpose: 'Visit job site',
        classification: TripClassification.business));
    expect(app.selectedLogbook!.certifiedBusinessPercentage, 60);
    expect(app.savedWorkUseFor('car', '2026-27'), 60);
    expect(app.savedWorkUseFor('other', '2026-27'), isNull);
    expect(app.finishReviewedLogbook(p.id, 13000, now: end), isNotNull);
    expect(app.extendOpenLogbook(p.id, now: end), false);
  });
}
