import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/services/sync/sync_engine_service.dart';

void main() {
  const supabaseUrl = 'https://test.supabase.co';
  const anonKey = 'test_anon_key';

  group('SyncEngineService Evidence Links Sync', () {
    test(
        'syncEvidenceLinksToCloud posts formatted snake_case payload to trip_evidence_links?on_conflict=id',
        () async {
      Uri? capturedUri;
      String? capturedAuthHeader;
      List<dynamic>? capturedPayload;

      final mockClient = MockClient((request) async {
        capturedUri = request.url;
        capturedAuthHeader = request.headers['Authorization'];
        capturedPayload = jsonDecode(request.body) as List<dynamic>;
        return http.Response(jsonEncode(capturedPayload), 201);
      });
      addTearDown(mockClient.close);

      final syncService = SyncEngineService(
        supabaseUrl: supabaseUrl,
        anonKey: anonKey,
        httpClient: mockClient,
      );

      final linkedAt1 = DateTime.utc(2026, 11, 20, 8, 30);
      final linkedAt2 = DateTime.utc(2026, 11, 20, 17, 15);
      const nativeUuid = '11111111-2222-3333-4444-555555555555';

      final trips = [
        Trip(
          id: 'trip-local-01',
          vehicleId: 'veh-1',
          distanceKm: 24.5,
          date: DateTime.utc(2026, 11, 20, 8, 0),
          purpose: 'Site Visit',
          evidenceLinks: [
            TripEvidenceLink(
              id: 'lnk-local-01',
              tripId: 'trip-local-01',
              jobSiteId: 'site-bunnings',
              expenseId: 'exp-01',
              evidenceId: null,
              confidenceScore: 0.95,
              associationMethod: 'spatial_geofence',
              linkedAt: linkedAt1,
            ),
          ],
        ),
        Trip(
          id: nativeUuid,
          vehicleId: 'veh-1',
          distanceKm: 12.0,
          date: DateTime.utc(2026, 11, 20, 17, 0),
          purpose: 'Fuel Stop',
          evidenceLinks: [
            TripEvidenceLink(
              id: 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
              tripId: nativeUuid,
              jobSiteId: null,
              expenseId: null,
              evidenceId: 'ev-01',
              confidenceScore: 1.0,
              associationMethod: 'manual_user',
              linkedAt: linkedAt2,
            ),
          ],
        ),
        Trip(
          id: 'trip-deleted',
          vehicleId: 'veh-1',
          distanceKm: 5.0,
          date: DateTime.utc(2026, 11, 20, 19, 0),
          purpose: 'Deleted Trip',
          deletedAt: DateTime.utc(2026, 11, 20, 19, 30),
          evidenceLinks: [
            TripEvidenceLink(
              id: 'lnk-deleted-trip',
              tripId: 'trip-deleted',
              expenseId: 'exp-deleted',
              linkedAt: linkedAt2,
            ),
          ],
        ),
      ];

      final result = await syncService.syncEvidenceLinksToCloud(
        trips: trips,
        userToken: 'user_jwt_token',
        userId: 'user-tradie-101',
      );

      expect(result.success, isTrue);
      expect(result.syncedExpenses, equals(2));
      expect(result.rejectedOrIgnored, equals(0));
      expect(result.errorMessage, isNull);

      expect(
        capturedUri.toString(),
        equals('$supabaseUrl/rest/v1/trip_evidence_links?on_conflict=id'),
      );
      expect(capturedAuthHeader, equals('Bearer user_jwt_token'));
      expect(capturedPayload, isNotNull);
      expect(capturedPayload!.length, equals(2));

      final first = capturedPayload![0] as Map<String, dynamic>;
      expect(
        first['id'],
        equals(SyncEngineService.cloudId('lnk-local-01', 'user-tradie-101')),
      );
      expect(first['user_id'], equals('user-tradie-101'));
      expect(
        first['trip_id'],
        equals(SyncEngineService.cloudId('trip-local-01', 'user-tradie-101')),
      );
      expect(
        first['job_site_id'],
        equals(SyncEngineService.cloudId('site-bunnings', 'user-tradie-101')),
      );
      expect(
        first['expense_id'],
        equals(SyncEngineService.cloudId('exp-01', 'user-tradie-101')),
      );
      expect(first['evidence_id'], isNull);
      expect(first['confidence_score'], equals(0.95));
      expect(first['association_method'], equals('spatial_geofence'));
      expect(first['linked_at'], equals(linkedAt1.toIso8601String()));

      final second = capturedPayload![1] as Map<String, dynamic>;
      expect(second['id'], equals('aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'));
      expect(second['trip_id'], equals(nativeUuid));
      expect(second['job_site_id'], isNull);
      expect(second['expense_id'], isNull);
      expect(
        second['evidence_id'],
        equals(SyncEngineService.cloudId('ev-01', 'user-tradie-101')),
      );
      expect(second['confidence_score'], equals(1.0));
      expect(second['association_method'], equals('manual_user'));
      expect(second['linked_at'], equals(linkedAt2.toIso8601String()));
    });

    test('syncEvidenceLinksToCloud returns success without HTTP call when no links exist',
        () async {
      var httpCalled = false;
      final mockClient = MockClient((request) async {
        httpCalled = true;
        return http.Response('[]', 200);
      });
      addTearDown(mockClient.close);

      final syncService = SyncEngineService(
        supabaseUrl: supabaseUrl,
        anonKey: anonKey,
        httpClient: mockClient,
      );

      final result = await syncService.syncEvidenceLinksToCloud(
        trips: [
          Trip(
            id: 'trip-empty',
            vehicleId: 'veh-1',
            date: DateTime.utc(2026, 11, 20),
            purpose: 'No Links',
          ),
        ],
        userId: 'user-1',
      );

      expect(result.success, isTrue);
      expect(httpCalled, isFalse);
    });

    test('syncEvidenceLinksToCloud aborts when requireAuth is true and unauthenticated',
        () async {
      var httpCalled = false;
      final mockClient = MockClient((request) async {
        httpCalled = true;
        return http.Response('[]', 200);
      });
      addTearDown(mockClient.close);

      final syncService = SyncEngineService(
        supabaseUrl: supabaseUrl,
        anonKey: anonKey,
        httpClient: mockClient,
      );

      final result = await syncService.syncEvidenceLinksToCloud(
        trips: [
          Trip(
            id: 'trip-1',
            vehicleId: 'veh-1',
            date: DateTime.utc(2026, 11, 20),
            purpose: 'Site',
            evidenceLinks: [
              TripEvidenceLink(id: 'lnk-1', tripId: 'trip-1'),
            ],
          ),
        ],
        requireAuth: true,
      );

      expect(result.success, isFalse);
      expect(httpCalled, isFalse);
      expect(result.errorMessage, contains('not authenticated'));
    });

    test('syncEvidenceLinksToCloud handles HTTP 500 non-blockingly', () async {
      final mockClient = MockClient((request) async {
        return http.Response('Internal Server Error', 500);
      });
      addTearDown(mockClient.close);

      final syncService = SyncEngineService(
        supabaseUrl: supabaseUrl,
        anonKey: anonKey,
        httpClient: mockClient,
      );

      final result = await syncService.syncEvidenceLinksToCloud(
        trips: [
          Trip(
            id: 'trip-1',
            vehicleId: 'veh-1',
            date: DateTime.utc(2026, 11, 20),
            purpose: 'Site',
            evidenceLinks: [
              TripEvidenceLink(id: 'lnk-1', tripId: 'trip-1'),
            ],
          ),
        ],
        userId: 'user-1',
      );

      expect(result.success, isFalse);
      expect(result.syncedExpenses, equals(0));
      expect(result.rejectedOrIgnored, equals(1));
      expect(result.errorMessage, contains('HTTP 500'));
    });

    test('syncEvidenceLinksToCloud handles network exception non-blockingly',
        () async {
      final mockClient = MockClient((request) async {
        throw const SocketException('Network unreachable');
      });
      addTearDown(mockClient.close);

      final syncService = SyncEngineService(
        supabaseUrl: supabaseUrl,
        anonKey: anonKey,
        httpClient: mockClient,
      );

      final result = await syncService.syncEvidenceLinksToCloud(
        trips: [
          Trip(
            id: 'trip-1',
            vehicleId: 'veh-1',
            date: DateTime.utc(2026, 11, 20),
            purpose: 'Site',
            evidenceLinks: [
              TripEvidenceLink(id: 'lnk-1', tripId: 'trip-1'),
            ],
          ),
        ],
        userId: 'user-1',
      );

      expect(result.success, isFalse);
      expect(result.syncedExpenses, equals(0));
      expect(result.rejectedOrIgnored, equals(1));
      expect(result.errorMessage, contains('Network unreachable'));
    });

    test('pullEvidenceLinksFromCloud deserializes Supabase snake_case JSON',
        () async {
      Uri? capturedUri;
      String? capturedAuthHeader;

      final mockClient = MockClient((request) async {
        capturedUri = request.url;
        capturedAuthHeader = request.headers['Authorization'];
        return http.Response(
          jsonEncode([
            {
              'id': 'link-uuid-1',
              'user_id': 'user-101',
              'trip_id': 'trip-uuid-1',
              'job_site_id': 'site-uuid-1',
              'expense_id': 'exp-uuid-1',
              'evidence_id': null,
              'confidence_score': 0.88,
              'association_method': 'temporal_proximity',
              'linked_at': '2026-11-25T09:15:00.000Z',
            },
            {
              'id': 'link-uuid-2',
              'user_id': 'user-101',
              'trip_id': 'trip-uuid-2',
              'job_site_id': null,
              'expense_id': null,
              'evidence_id': 'ev-uuid-2',
              'confidence_score': 1,
              'association_method': 'manual_user',
              'linked_at': '2026-11-25T14:00:00.000Z',
            },
          ]),
          200,
        );
      });
      addTearDown(mockClient.close);

      final syncService = SyncEngineService(
        supabaseUrl: supabaseUrl,
        anonKey: anonKey,
        httpClient: mockClient,
      );

      final links = await syncService.pullEvidenceLinksFromCloud(
        userToken: 'jwt_pull_token',
        userId: 'user-101',
      );

      expect(
        capturedUri.toString(),
        equals(
          '$supabaseUrl/rest/v1/trip_evidence_links?select=*&user_id=eq.user-101&order=linked_at.asc,id.asc&limit=500&offset=0',
        ),
      );
      expect(capturedAuthHeader, equals('Bearer jwt_pull_token'));
      expect(links.length, equals(2));

      expect(links[0].id, equals('link-uuid-1'));
      expect(links[0].tripId, equals('trip-uuid-1'));
      expect(links[0].jobSiteId, equals('site-uuid-1'));
      expect(links[0].expenseId, equals('exp-uuid-1'));
      expect(links[0].evidenceId, isNull);
      expect(links[0].confidenceScore, equals(0.88));
      expect(links[0].associationMethod, equals('temporal_proximity'));
      expect(links[0].provenance, equals(EvidenceLinkProvenance.inferred));
      expect(links[0].linkedAt, equals(DateTime.utc(2026, 11, 25, 9, 15)));

      expect(links[1].id, equals('link-uuid-2'));
      expect(links[1].tripId, equals('trip-uuid-2'));
      expect(links[1].jobSiteId, isNull);
      expect(links[1].expenseId, isNull);
      expect(links[1].evidenceId, equals('ev-uuid-2'));
      expect(links[1].confidenceScore, equals(1.0));
      expect(links[1].associationMethod, equals('manual_user'));
      expect(links[1].provenance, equals(EvidenceLinkProvenance.confirmed));
      expect(links[1].linkedAt, equals(DateTime.utc(2026, 11, 25, 14, 0)));
    });

    test('pullEvidenceLinksFromCloud skips malformed rows and returns valid ones',
        () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode([
            {'trip_id': 'missing-id'},
            {
              'id': 'valid-link-1',
              'trip_id': 'trip-uuid-1',
              'confidence_score': 0.9,
              'association_method': 'ocr_abn_match',
              'linked_at': '2026-11-26T10:00:00.000Z',
            },
          ]),
          200,
        );
      });
      addTearDown(mockClient.close);

      final syncService = SyncEngineService(
        supabaseUrl: supabaseUrl,
        anonKey: anonKey,
        httpClient: mockClient,
      );

      final links = await syncService.pullEvidenceLinksFromCloud(
        userId: 'user-101',
      );

      expect(links.length, equals(1));
      expect(links.first.id, equals('valid-link-1'));
    });

    test('pullEvidenceLinksFromCloud returns empty list on HTTP 500', () async {
      final mockClient = MockClient((request) async {
        return http.Response('Server Error', 500);
      });
      addTearDown(mockClient.close);

      final syncService = SyncEngineService(
        supabaseUrl: supabaseUrl,
        anonKey: anonKey,
        httpClient: mockClient,
      );

      final links = await syncService.pullEvidenceLinksFromCloud(
        userId: 'user-101',
      );

      expect(links, isEmpty);
    });

    test('pullEvidenceLinksFromCloud returns empty list on network exception',
        () async {
      final mockClient = MockClient((request) async {
        throw const SocketException('Connection reset');
      });
      addTearDown(mockClient.close);

      final syncService = SyncEngineService(
        supabaseUrl: supabaseUrl,
        anonKey: anonKey,
        httpClient: mockClient,
      );

      final links = await syncService.pullEvidenceLinksFromCloud(
        userId: 'user-101',
      );

      expect(links, isEmpty);
    });

    test(
        'restoreFromCloud remaps UUIDs to local IDs and restores deduction + corroboration links cleanly',
        () async {
      const userId = '11111111-1111-1111-1111-111111111111';
      final cloudVehId = SyncEngineService.cloudId('veh_local_1', userId);
      final cloudTripId = SyncEngineService.cloudId('trip_local_1', userId);
      final cloudFuelExpId =
          SyncEngineService.cloudId('exp_fuel_local', userId);
      final cloudBunningsExpId =
          SyncEngineService.cloudId('exp_bunnings_local', userId);
      final cloudSiteId = SyncEngineService.cloudId('site_local_1', userId);

      final mockClient = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/vehicles')) {
          return http.Response(
            jsonEncode([
              {
                'id': cloudVehId,
                'local_id': 'veh_local_1',
                'name': 'Hilux',
                'make': 'Toyota',
                'model': 'Hilux',
                'year': 2023,
                'is_primary': true,
              }
            ]),
            200,
          );
        }
        if (path.endsWith('/trips')) {
          return http.Response(
            jsonEncode([
              {
                'id': cloudTripId,
                'local_id': 'trip_local_1',
                'vehicle_id': cloudVehId,
                'distance_km': 25.0,
                'date': '2026-11-30T09:00:00Z',
                'purpose': 'Site visit & supplies',
                'start_odometer': 1000.0,
                'end_odometer': 1025.0,
                'classification': 'business',
              }
            ]),
            200,
          );
        }
        if (path.endsWith('/expenses')) {
          return http.Response(
            jsonEncode([
              {
                'id': cloudFuelExpId,
                'local_id': 'exp_fuel_local',
                'vehicle_id': cloudVehId,
                'amount': 95.0,
                'category': 'fuel',
                'date': '2026-11-30T09:10:00Z',
              },
              {
                'id': cloudBunningsExpId,
                'local_id': 'exp_bunnings_local',
                'vehicle_id': cloudVehId,
                'amount': 64.5,
                'category': 'toolsMaterials',
                'date': '2026-11-30T09:20:00Z',
              }
            ]),
            200,
          );
        }
        if (path.endsWith('/job_sites')) {
          return http.Response(
            jsonEncode([
              {
                'id': cloudSiteId,
                'local_id': 'site_local_1',
                'name': 'Bunnings Alexandria',
                'client_name': 'Bunnings',
                'address': 'Alexandria NSW',
                'latitude': -33.91,
                'longitude': 151.19,
              }
            ]),
            200,
          );
        }
        if (path.endsWith('/trip_evidence_links')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'link-fuel-uuid',
                'trip_id': cloudTripId,
                'expense_id': cloudFuelExpId,
                'job_site_id': null,
                'evidence_id': null,
                'confidence_score': 0.99,
                'association_method': 'fuel_terminal_corroboration',
                'linked_at': '2026-11-30T09:11:00Z',
              },
              {
                'id': 'link-bunnings-uuid',
                'trip_id': cloudTripId,
                'expense_id': cloudBunningsExpId,
                'job_site_id': cloudSiteId,
                'evidence_id': null,
                'confidence_score': 1.0,
                'association_method': 'manual_user',
                'linked_at': '2026-11-30T09:25:00Z',
              }
            ]),
            200,
          );
        }
        return http.Response('[]', 200);
      });
      addTearDown(mockClient.close);

      final syncService = SyncEngineService(
        supabaseUrl: supabaseUrl,
        anonKey: anonKey,
        httpClient: mockClient,
      );

      final result = await syncService.restoreFromCloud(userId: userId);

      expect(result.success, isTrue);
      expect(result.trips, hasLength(1));
      expect(result.evidenceLinks, hasLength(2));

      final restoredTrip = result.trips.single;
      expect(restoredTrip.id, 'trip_local_1');
      expect(restoredTrip.evidenceLinks, hasLength(2));

      final fuelLink = restoredTrip.evidenceLinks.firstWhere(
        (l) => l.expenseId == 'exp_fuel_local',
      );
      expect(fuelLink.tripId, 'trip_local_1');
      expect(fuelLink.linkKind, EvidenceLinkKind.corroboration);

      final bunningsLink = restoredTrip.evidenceLinks.firstWhere(
        (l) => l.expenseId == 'exp_bunnings_local',
      );
      expect(bunningsLink.tripId, 'trip_local_1');
      expect(bunningsLink.jobSiteId, 'site_local_1');
      expect(bunningsLink.linkKind, EvidenceLinkKind.deduction);

      // Statutory 2-bucket rule: deduction link is in linkedExpenseIds, corroboration is NOT.
      expect(restoredTrip.linkedExpenseIds, ['exp_bunnings_local']);
    });

    test(
        'restoreFromCloud remains non-blocking when trip_evidence_links returns 500',
        () async {
      const userId = '11111111-1111-1111-1111-111111111111';
      final cloudVehId = SyncEngineService.cloudId('veh_local_1', userId);
      final cloudTripId = SyncEngineService.cloudId('trip_local_1', userId);

      final mockClient = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/vehicles')) {
          return http.Response(
            jsonEncode([
              {
                'id': cloudVehId,
                'local_id': 'veh_local_1',
                'name': 'Hilux',
                'make': 'Toyota',
                'model': 'Hilux',
                'year': 2023,
                'is_primary': true,
              }
            ]),
            200,
          );
        }
        if (path.endsWith('/trips')) {
          return http.Response(
            jsonEncode([
              {
                'id': cloudTripId,
                'local_id': 'trip_local_1',
                'vehicle_id': cloudVehId,
                'distance_km': 10.0,
                'date': '2026-11-30T09:00:00Z',
                'purpose': 'Site visit',
                'start_odometer': 1000.0,
                'end_odometer': 1010.0,
                'classification': 'business',
              }
            ]),
            200,
          );
        }
        if (path.endsWith('/expenses') || path.endsWith('/job_sites')) {
          return http.Response('[]', 200);
        }
        if (path.endsWith('/trip_evidence_links')) {
          return http.Response('Internal Server Error', 500);
        }
        return http.Response('[]', 200);
      });
      addTearDown(mockClient.close);

      final syncService = SyncEngineService(
        supabaseUrl: supabaseUrl,
        anonKey: anonKey,
        httpClient: mockClient,
      );

      final result = await syncService.restoreFromCloud(userId: userId);

      expect(result.success, isTrue);
      expect(result.trips, hasLength(1));
      expect(result.evidenceLinks, isEmpty);
    });
  });
}
