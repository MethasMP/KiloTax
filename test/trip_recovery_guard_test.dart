import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/services/storage/local_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const row = {
    'id': 'a',
    'vehicleId': 'car',
    'date': '2026-10-01',
    'distanceKm': 25
  };
  test('missing or unknown classification cannot contribute business km', () {
    for (final value in [null, 'other']) {
      final trip = Trip.fromJson({...row, 'classification': value});
      expect(trip.classification, TripClassification.unclassified);
      expect(trip.businessDistanceKm, 0);
    }
  });
  test('restore retains local tracking only on the same vehicle and trip', () {
    final cloud =
        Trip.fromJson({...row, 'origin_address': 'Personal Location'});
    final local = cloud.copyWith(
        originAddress: 'Home',
        routePolyline: 'route',
        startLat: 1,
        isPassengerUnverified: true);
    final merged = cloud.retainingDeviceData(local);
    expect(merged.originAddress, 'Home');
    expect(merged.routePolyline, 'route');
    expect(merged.startLat, 1);
    expect(merged.isPassengerUnverified, isTrue);
    expect(
        cloud.retainingDeviceData(local.copyWith(vehicleId: 'b')).routePolyline,
        isNull);
    expect(cloud.retainingDeviceData(local.copyWith(id: 'b')).routePolyline,
        isNull);
  });
  test('invalid row does not erase healthy trips and original survives save',
      () async {
    const key = 'kiloclaim_trips_v1';
    final raw = jsonEncode([
      row,
      {},
      {...row, 'id': 'b'}
    ]);
    SharedPreferences.setMockInitialValues({key: raw});
    final prefs = await SharedPreferences.getInstance();
    final storage = LocalStorageService(prefs);
    final trips = storage.loadTrips();
    expect(trips.map((t) => t.id), ['a', 'b']);
    expect(await storage.saveTrips(trips), isTrue);
    expect(prefs.getString('${key}_recovery'), raw);
    expect(storage.loadTrips(), hasLength(2));
  });
}
