import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/tracking/trip_stop_classifier.dart';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/services/auth/supabase_auth_service.dart';
import 'package:kiloclaim/services/engine/logbook_export_service.dart';
import 'package:kiloclaim/services/storage/local_storage_service.dart';
import 'package:kiloclaim/services/sync/sync_engine_service.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

class RejectWrites extends LocalStorageService {
  RejectWrites(super.prefs);
  @override
  Future<bool> saveLedger(List<Trip> trips, List<VehicleExpense> expenses,
      {String? deletionOwner, String? deletedReceipt}) =>
      Future.value(false);
  @override
  Future<bool> saveTrips(List<Trip> trips) async => false;
}

class TestAuth extends SupabaseAuthService {
  @override
  AuthUser? getCurrentUser() => const AuthUser(
      id: 'owner', email: '', provider: 'test', accessToken: 'token');
  @override
  String? get currentAccessToken => 'token';
  @override
  get onAuthStateChange => null;
  @override
  void prewarmConnection() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final date = DateTime(2026, 7, 1, 8);
  final vehicle = Vehicle(
      id: 'car',
      make: 'Ford',
      model: 'Ranger',
      regoPlate: 'REG',
      logbookStartDate: date);
  final trip = Trip(
      id: 'a',
      vehicleId: 'car',
      date: date,
      distanceKm: 20,
      purpose: 'Repair gate',
      originAddress: 'Home',
      destinationAddress: 'Site');
  const version = '2026-07-01T10:00:00Z';
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('rejected writes keep GPS active and do not publish a manual entry',
      () async {
    final state = AppState(
        storageService: RejectWrites(await SharedPreferences.getInstance()))
      ..addVehicle(vehicle);
    addTearDown(state.dispose);
    expect(await state.saveTripChecked(trip), isFalse);
    state.startLiveDrive();
    await expectLater(
        state.finishLiveDriveForReviewWithEnrichment(distanceKm: 3),
        throwsStateError);
    expect(state.isDriving, isTrue);
    expect(state.trips, isEmpty);
  });

  test(
      'same-account restore preserves pending mixed split, exposes conflict and allows explicit resolution',
      () async {
    final store = await LocalStorageService.init();
    final engine = SyncEngineService(httpClient: MockClient((req) async {
      if (req.url.path.endsWith('/trips')) {
        return http.Response(
            jsonEncode([
              {
                ...trip.copyWith(purpose: 'Remote edit').toJson(),
                'updated_at': '2026-07-03T10:00:00Z',
              }
            ]),
            200);
      }
      return http.Response('[]', 200);
    }));
    await store.saveTrips([
      trip.copyWith(
          serverVersion: version,
          syncedDigest: engine.tripDigest(trip, 'owner'),
          review: {'businessKm': 8})
    ]);
    final state = AppState(
        storageService: store, authService: TestAuth(), syncEngine: engine);
    addTearDown(state.dispose);
    await state.init();
    final result = await state.restoreFromCloud();
    expect(result.success, isFalse);
    expect(state.trips.single.businessDistanceKm, 8);
    final conflict = state.tripConflicts.single;
    expect(
        await state.resolveTripConflict(conflict.local, conflict.cloud,
            useCloud: true),
        isTrue);
    expect(store.loadTrips().single.purpose, 'Remote edit');
    expect(state.tripConflicts, isEmpty);
  });

  test('offline deletion survives restart and stale cloud restore', () async {
    final storage = await LocalStorageService.init();
    final state = AppState(storageService: storage);
    addTearDown(state.dispose);
    expect(await state.saveTripChecked(trip.copyWith(serverVersion: version)),
        isTrue);
    expect(await state.deleteTripChecked(trip), isTrue);
    expect(storage.loadTrips().single.isDeleted, isTrue);
    final engine = SyncEngineService(
        httpClient: MockClient((req) async => http.Response(
            req.url.path.endsWith('/trips')
                ? jsonEncode([
                    {...trip.toJson(), 'updated_at': version}
                  ])
                : '[]',
            200)));
    final reopened = AppState(
        storageService: storage, authService: TestAuth(), syncEngine: engine);
    addTearDown(reopened.dispose);
    await reopened.init();
    await reopened.restoreFromCloud();
    expect(reopened.trips, isEmpty);
    expect(storage.loadTrips().single.isDeleted, isTrue);
  });

  test(
      'deleted trip uses account and version predicates, stale update cannot overwrite',
      () async {
    final deleted = trip.copyWith(deletedAt: date, serverVersion: version);
    late SyncEngineService engine;
    engine = SyncEngineService(httpClient: MockClient((r) async {
      if (r.method == 'PATCH') {
        expect(r.url.queryParameters['updated_at'], 'eq.$version');
        expect(r.url.queryParameters['user_id'], 'eq.owner');
        expect(r.url.queryParameters['deleted_at'], 'is.null');
        expect(jsonDecode(r.body)['deleted_at'], isNotNull);
        return http.Response('[]', 200);
      }
      return http.Response(
          jsonEncode([
            {...engine.tripPayload(trip, 'owner'), 'updated_at': version}
          ]),
          200);
    }));
    Trip? conflict;
    expect(
        await engine.writeVersionedTrip(deleted, 'owner', 'token',
            onConflict: (t) => conflict = t),
        isNull);
    expect(conflict?.id, trip.id);
  });

  test(
      'one locked trip does not block another, and unchanged trips are skipped',
      () async {
    final writes = <String>[];
    final engine = SyncEngineService(httpClient: MockClient((r) async {
      if (!r.url.path.endsWith('/trips')) return http.Response('[]', 200);
      final body = jsonDecode(r.body) as Map;
      writes.add(body['local_id']);
      if (body['local_id'] == 'locked') return http.Response('closed', 409);
      return http.Response(jsonEncode([body]), 200);
    }));
    final pending = trip.copyWith(serverVersion: version);
    final saved = <Trip>[];
    final result = await engine.syncToCloud(
        vehicle: vehicle,
        trips: [
          pending.copyWith(id: 'locked'),
          pending,
          pending.copyWith(
              id: 'clean',
              syncedDigest:
                  engine.tripDigest(pending.copyWith(id: 'clean'), 'owner'))
        ],
        expenses: [],
        userId: 'owner',
        userToken: 'token',
        onTripSaved: saved.add);
    expect(result.success, isFalse);
    expect(writes, ['locked', 'a']);
    expect(saved.single.syncedDigest, engine.tripDigest(pending, 'owner'));
    expect(saved.single.serverVersion, isNot(version));
  });

  test('restore continues across server cap with equal dates', () async {
    final engine = SyncEngineService(httpClient: MockClient((r) async {
      if (!r.url.path.endsWith('/trips')) return http.Response('[]', 200);
      final offset = int.parse(r.url.queryParameters['offset']!);
      expect(r.url.queryParameters['order'], 'date.asc,id.asc');
      return http.Response(
          jsonEncode([trip.copyWith(id: 'row-$offset').toJson()]), 200,
          headers: {'content-range': '$offset-$offset/3'});
    }));
    final result = await engine.restoreFromCloud(userId: 'owner');
    expect(result.success, isTrue);
    expect(result.trips.map((t) => t.id), ['row-0', 'row-1', 'row-2']);
  });

  test(
      'private history and mixed addresses stay off cloud, export uses 84 days',
      () {
    final engine = SyncEngineService();
    final mixed = trip.copyWith(review: {
      'businessKm': 8,
      'history': [
        {'purpose': 'secret'}
      ]
    });
    final personal = mixed.copyWith(
        classification: TripClassification.personal, jobId: 'private-job');
    final payload = engine.tripPayload(personal, 'owner');
    expect(jsonEncode(payload), isNot(contains('secret')));
    expect(payload['job_id'], isNull);
    expect(engine.tripPayload(mixed, 'owner')['origin_address'],
        'Personal Location');
    final csv = LogbookExportService.generateLogbookAuditLedgerCsv(
        vehicle: vehicle,
        trips: [
          trip.copyWith(id: 'late', date: date.add(const Duration(days: 84))),
          mixed,
          trip.copyWith(id: 'removed', deletedAt: date)
        ]);
    final rows = csv
        .split('\n')
        .where((line) => RegExp(r'^\d+,').hasMatch(line))
        .toList();
    expect(rows, hasLength(2));
    expect(rows.first, contains('MIXED'));
    expect(rows.first, contains(',8.00,'));
    expect(rows.first, isNot(contains('Home')));
    expect(rows.last, contains('OUT_OF_PERIOD'));
  });
  test('combined journey uses every leg and moves evidence to the new trip',
      () {
    final first = trip.copyWith(
        review: {'businessKm': 20},
        evidenceLinks: [TripEvidenceLink(id: 'link', tripId: trip.id)]);
    final second =
        trip.copyWith(id: 'b', date: date.add(const Duration(minutes: 20)));
    final combined = TripStopClassifier.chainBusinessTrips([first, second],
        combinedTripId: 'combined');
    expect(combined.businessDistanceKm, 40);
    expect(combined.evidenceLinks.single.tripId, 'combined');
    expect(
        () => TripStopClassifier.chainBusinessTrips([
              first,
              second.copyWith(review: {'businessKm': 4})
            ], combinedTripId: 'mixed'),
        throwsArgumentError);
  });
}
