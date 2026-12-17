import 'dart:convert';
import 'dart:collection';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../core/constants/app_constants.dart';
import '../../data/models/job_site.dart';
import '../../data/models/trip.dart';
import '../../data/models/vehicle.dart';
import '../../data/models/vehicle_expense.dart';
import '../auth/supabase_auth_service.dart';
import '../storage/receipt_storage_service.dart';
import 'offline_outbox_store.dart';

class SyncResult {
  final bool success;
  final int syncedTrips;
  final int syncedExpenses;
  final int rejectedOrIgnored;
  final String? errorMessage;
  final List<String> warnings;

  SyncResult({
    required this.success,
    required this.syncedTrips,
    required this.syncedExpenses,
    required this.rejectedOrIgnored,
    this.errorMessage,
    this.warnings = const [],
  });
}

class SyncEngineService {
  final String supabaseUrl;
  final String anonKey;
  final http.Client _httpClient;
  final AuthUser? currentUser;
  final String? Function()? _tokenProvider;
  final ReceiptStorageService _receiptStorageService;
  final OfflineOutboxStore _outboxStore;

  bool get isAuthenticated => currentUser != null || currentAccessToken != null;
  ReceiptStorageService get receiptStorageService => _receiptStorageService;
  OfflineOutboxStore get outboxStore => _outboxStore;
  String? get currentAccessToken =>
      _tokenProvider != null ? _tokenProvider() : currentUser?.accessToken;

  SyncEngineService({
    String? supabaseUrl,
    String? anonKey,
    http.Client? httpClient,
    this.currentUser,
    String? Function()? tokenProvider,
    ReceiptStorageService? receiptStorageService,
    OfflineOutboxStore? outboxStore,
  })  : supabaseUrl = supabaseUrl ?? AppConstants.supabaseUrl,
        anonKey = anonKey ?? AppConstants.supabaseAnonKey,
        _httpClient = httpClient ?? http.Client(),
        _tokenProvider = tokenProvider,
        _receiptStorageService = receiptStorageService ??
            ReceiptStorageService(
              supabaseUrl: supabaseUrl,
              anonKey: anonKey,
              httpClient: httpClient,
            ),
        _outboxStore = outboxStore ?? OfflineOutboxStore();

  Map<String, String> _buildHeaders([String? userToken]) => {
        'apikey': anonKey,
        'Authorization': 'Bearer ${userToken ?? anonKey}',
        'Content-Type': 'application/json',
        'Prefer': 'resolution=merge-duplicates,return=representation',
      };

  Map<String, String> get headers => _buildHeaders();

  static String generateTripDedupKey(Trip trip) {
    final raw =
        '${trip.vehicleId}_${trip.date.toIso8601String()}_${trip.startOdometer}_${trip.endOdometer}_${trip.distanceKm}';
    return sha256.convert(utf8.encode(raw)).toString();
  }

  static String generateExpenseDedupKey(VehicleExpense expense) {
    final raw = '${expense.vehicleId ?? 'unassigned'}_${expense.id}';
    return sha256.convert(utf8.encode(raw)).toString();
  }

  /// Stable transport UUID for legacy local text IDs; preserve native UUIDs.
  static String cloudId(String localId, String? userId) {
    if (RegExp(
            r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(localId)) {
      return localId;
    }
    final hex = sha256
        .convert(utf8.encode('kiloclaim:${userId ?? "local"}:$localId'))
        .toString();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-5${hex.substring(13, 16)}-a${hex.substring(17, 20)}-${hex.substring(20, 32)}';
  }

  Map<String, dynamic> tripPayload(Trip t, String? effectiveUserId) {
    final isBiz = t.isBusiness && !t.isDeleted;
    return {
      'id': cloudId(t.id, effectiveUserId),
      'local_id': t.id,
      if (effectiveUserId != null) 'user_id': effectiveUserId,
      'vehicle_id': cloudId(t.vehicleId, effectiveUserId),
      'date': t.date.toUtc().toIso8601String(),
      'distance_km': t.distanceKm,
      'purpose': isBiz ? t.purpose : 'Personal',
      'start_odometer': t.startOdometer,
      'end_odometer': t.endOdometer,
      'classification': t.classification.name,
      'job_id': isBiz ? t.jobId : null,
      'job_reference': isBiz ? t.jobReference : null,
      'review': {
        if (isBiz) ...t.review,
        if (!isBiz && !t.isDeleted && t.review['confirmedAt'] != null)
          'confirmedAt': t.review['confirmedAt'],
        if (t.recordedEndDate != null)
          'journeyEndDate':
              t.recordedEndDate!.toIso8601String().split('T').first
      },
      'origin_address': isBiz && t.shareRoute
          ? t.originAddress
          : (t.originAddress != null && t.originAddress!.isNotEmpty
              ? 'Personal Location'
              : null),
      'destination_address': isBiz && t.shareRoute
          ? t.destinationAddress
          : (t.destinationAddress != null && t.destinationAddress!.isNotEmpty
              ? 'Personal Destination'
              : null),
      'tax_method': t.taxMethod.name,
      'evidence_source': t.evidenceSource,
      'client_dedup_id': t.clientDedupId ?? cloudId(t.id, effectiveUserId),
      'deleted_at': t.deletedAt?.toUtc().toIso8601String(),
    };
  }

  String tripDigest(Trip trip, String? owner) => sha256
      .convert(utf8.encode(jsonEncode(_canonical(tripPayload(trip, owner)))))
      .toString();

  // PostgreSQL JSONB may return keys in a different order from Dart.
  Object? _canonical(Object? value) {
    if (value is Map) {
      return SplayTreeMap<String, Object?>.from({
        for (final e in value.entries) e.key as String: _canonical(e.value)
      });
    }
    if (value is List) return value.map(_canonical).toList();
    if (value is double && value == value.truncateToDouble()) {
      return value.toInt();
    }
    return value;
  }

  Future<List<dynamic>> _pages(Uri uri, Map<String, String> headers) async {
    const limit = 500;
    final rows = <dynamic>[];
    final ids = <String>{};
    while (true) {
      final offset = rows.length;
      final res = await _httpClient.get(
          Uri.parse('$uri&limit=$limit&offset=$offset'),
          headers: {...headers, 'Prefer': 'count=exact'});
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw StateError('Restore failed (HTTP ${res.statusCode}).');
      }
      final page = jsonDecode(res.body) as List;
      final total =
          int.tryParse(res.headers['content-range']?.split('/').last ?? '');
      for (final row in page) {
        if (row is Map &&
            row['id'] is String &&
            !ids.add(row['id'] as String)) {
          throw StateError(
              'Records changed during restore. Retry backup restore.');
        }
      }
      rows.addAll(page);
      if (total != null ? rows.length >= total : page.length < limit) {
        return rows;
      }
      if (page.isEmpty) throw StateError('Incomplete backup.');
    }
  }

  Future<T> _retryTransient<T>(Future<T> Function() action,
      {int maxRetries = 2}) async {
    var attempt = 0;
    while (true) {
      try {
        return await action();
      } catch (e) {
        if (e is StateError || attempt >= maxRetries) rethrow;
        attempt++;
        await Future<void>.delayed(Duration(milliseconds: 250 * attempt));
      }
    }
  }

  Future<bool> _writeVersionedRecord({
    required String table,
    required String recordId,
    required String owner,
    required Map<String, dynamic> payload,
    required String? serverVersion,
    required String? token,
  }) async {
    final uri = Uri.parse('$supabaseUrl/rest/v1/$table');
    final headers = _buildHeaders(token);
    final body = {
      ...payload,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    final response = serverVersion == null
        ? await _httpClient.post(
            uri.replace(queryParameters: {'on_conflict': 'id'}),
            headers: {
              ...headers,
              'Prefer': 'resolution=ignore-duplicates,return=representation',
            },
            body: jsonEncode([body]),
          )
        : await _httpClient.patch(
            uri.replace(queryParameters: {
              'id': 'eq.${body['id']}',
              'user_id': 'eq.$owner',
              'updated_at': 'eq.$serverVersion',
            }),
            headers: {...headers, 'Prefer': 'return=representation'},
            body: jsonEncode(body),
          );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
          '$table save rejected (HTTP ${response.statusCode}).');
    }
    final rows = jsonDecode(response.body) as List;
    if (rows.isEmpty) {
      final check = await _httpClient.get(
        uri.replace(queryParameters: {
          'id': 'eq.${body['id']}',
          'user_id': 'eq.$owner',
          'select': '*',
        }),
        headers: headers,
      );
      final existing =
          check.statusCode == 200 ? jsonDecode(check.body) as List : const [];
      await _outboxStore.enqueueConflict(
        SyncConflict(
          id: '$table:$recordId',
          table: table,
          recordId: recordId,
          localPayload: body,
          remotePayload: existing.isNotEmpty
              ? Map<String, dynamic>.from(existing.single as Map)
              : const {},
          detectedAt: DateTime.now().toUtc(),
          reason: 'Server version mismatch on $table ($recordId).',
        ),
      );
      return false;
    }
    return true;
  }

  /// Replays queued offline mutations with optimistic version checks.
  Future<int> flushOutbox({String? userToken, String? userId}) async {
    final effectiveUserId = userId ?? currentUser?.id;
    final effectiveUserToken = userToken ?? currentAccessToken;
    if (effectiveUserId == null || effectiveUserToken == null) return 0;
    final mutations = await _outboxStore.loadMutations();
    var flushed = 0;
    for (final mutation in mutations) {
      try {
        final ok = await _retryTransient(
          () => _writeVersionedRecord(
            table: mutation.table,
            recordId: mutation.recordId,
            owner: mutation.ownerId,
            payload: mutation.payload,
            serverVersion: mutation.serverVersion,
            token: effectiveUserToken,
          ),
        );
        if (ok) {
          await _outboxStore.removeMutation(mutation.id);
          flushed++;
        } else {
          await _outboxStore.removeMutation(mutation.id);
        }
      } catch (e) {
        await _outboxStore.incrementAttempt(mutation.id);
        debugPrint(
            '[SyncEngineService] Outbox flush deferred for ${mutation.table}:${mutation.recordId}: $e');
      }
    }
    return flushed;
  }

  // New rows cannot overwrite another device's insert. Existing rows use
  // PostgREST's atomic version predicate, including for soft deletion.
  Future<Trip?> writeVersionedTrip(Trip trip, String owner, String? token,
      {void Function(Trip)? onConflict}) async {
    final body = {
      ...tripPayload(trip, owner),
      'updated_at': DateTime.now().toUtc().toIso8601String()
    };
    final version = trip.serverVersion;
    final uri = Uri.parse('$supabaseUrl/rest/v1/trips');
    final headers = _buildHeaders(token);
    final response = version == null
        ? await _httpClient.post(
            uri.replace(queryParameters: {'on_conflict': 'id'}),
            headers: {
              ...headers,
              'Prefer': 'resolution=ignore-duplicates,return=representation'
            },
            body: jsonEncode([body]))
        : await _httpClient.patch(
            uri.replace(queryParameters: {
              'id': 'eq.${body['id']}',
              'user_id': 'eq.$owner',
              'updated_at': 'eq.$version',
              'deleted_at': 'is.null'
            }),
            headers: {...headers, 'Prefer': 'return=representation'},
            body: jsonEncode(body));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
          'Trip save rejected (HTTP ${response.statusCode}). Check for a locked logbook.');
    }
    final rows = jsonDecode(response.body) as List;
    if (rows.isEmpty) {
      // A previous response can be lost after commit. Only acknowledge the
      // exact same payload. Never retry with an unconditional overwrite.
      final check = await _httpClient.get(
          uri.replace(queryParameters: {
            'id': 'eq.${body['id']}',
            'user_id': 'eq.$owner',
            'select': '*'
          }),
          headers: headers);
      if (check.statusCode != 200) return null;
      final existing = jsonDecode(check.body) as List;
      if (existing.length != 1 ||
          existing.single['vehicle_id'] != body['vehicle_id']) { return null; }
      final remote = Trip.fromJson({
        ...Map<String, dynamic>.from(existing.single),
        'id': trip.id,
        'vehicle_id': trip.vehicleId
      });
      if (tripDigest(remote, owner) != tripDigest(trip, owner)) {
        onConflict?.call(remote.copyWith(date: remote.date.toLocal()));
        return null;
      }
      rows.add(existing.single);
    }
    if (rows.length != 1 ||
        rows.single['id'] != body['id'] ||
        rows.single['updated_at'] == null) {
      return null;
    }
    return trip.copyWith(
        serverVersion: rows.single['updated_at'] as String,
        syncedDigest: tripDigest(trip, owner));
  }

  Future<SyncResult> syncToCloud({
    required Vehicle vehicle,
    required List<Trip> trips,
    required List<VehicleExpense> expenses,
    String? userToken,
    String? userId,
    bool requireAuth = false,
    void Function(Trip)? onTripSaved,
    void Function(Trip)? onTripConflict,
  }) async {
    final effectiveUserId = userId ?? currentUser?.id;
    final effectiveUserToken = userToken ?? currentAccessToken;

    if (requireAuth &&
        (!isAuthenticated ||
            (currentUser == null && currentAccessToken == null)) &&
        effectiveUserId == null) {
      return SyncResult(
        success: false,
        syncedTrips: 0,
        syncedExpenses: 0,
        rejectedOrIgnored: 0,
        errorMessage: 'User is not authenticated. Sync aborted.',
      );
    }

    try {
      final headers = _buildHeaders(effectiveUserToken);
      if (effectiveUserId != null) {
        final profileRes = await _httpClient.post(
            Uri.parse('$supabaseUrl/rest/v1/profiles?on_conflict=id'),
            headers: {
              ...headers,
              'Prefer': 'resolution=ignore-duplicates,return=minimal'
            },
            body: jsonEncode([
              {
                'id': effectiveUserId,
                'full_name': currentUser?.displayName ?? ''
              }
            ]));
        if (profileRes.statusCode < 200 || profileRes.statusCode >= 300) {
          return SyncResult(
              success: false,
              syncedTrips: 0,
              syncedExpenses: 0,
              rejectedOrIgnored: 0,
              errorMessage:
                  'profiles sync failed (HTTP ${profileRes.statusCode}).');
        }
      }
      final eligibleTrips = trips
          .where((t) =>
              t.vehicleId == vehicle.id &&
              (onTripSaved == null
                  ? !t.isDeleted
                  : t.syncedDigest != tripDigest(t, effectiveUserId)))
          .toList();
      final ignoredCount = trips.length - eligibleTrips.length;
      final telemetryWarnings = _detectTripTelemetryWarnings(eligibleTrips);
      final eligibleExpenses = expenses
          .where((e) =>
              !e.isDeleted &&
              (e.vehicleId == vehicle.id || e.vehicleId == null))
          .toList();

      final failures = <String>[];
      int syncedTripCount = 0;
      int syncedExpenseCount = 0;

      String? startOdoCloudPath = vehicle.startOdometerPhotoPath;
      if (startOdoCloudPath != null && startOdoCloudPath.isNotEmpty) {
        final f = File(startOdoCloudPath);
        if (f.existsSync()) {
          final uploaded = await _receiptStorageService.uploadOdometerPhoto(
            file: f,
            userId: effectiveUserId ?? 'anon',
            vehicleId: vehicle.id,
            isStart: true,
            userToken: effectiveUserToken,
          );
          if (uploaded != null) {
            startOdoCloudPath = uploaded;
          }
        }
      }

      String? endOdoCloudPath = vehicle.endOdometerPhotoPath;
      if (endOdoCloudPath != null && endOdoCloudPath.isNotEmpty) {
        final f = File(endOdoCloudPath);
        if (f.existsSync()) {
          final uploaded = await _receiptStorageService.uploadOdometerPhoto(
            file: f,
            userId: effectiveUserId ?? 'anon',
            vehicleId: vehicle.id,
            isStart: false,
            userToken: effectiveUserToken,
          );
          if (uploaded != null) {
            endOdoCloudPath = uploaded;
          }
        }
      }

      final vehicleUri =
          Uri.parse('$supabaseUrl/rest/v1/vehicles?on_conflict=id');
      final vehicleDedupId =
          vehicle.clientDedupId ?? cloudId(vehicle.id, effectiveUserId);
      final vehiclePayload = [
        {
          'id': cloudId(vehicle.id, effectiveUserId),
          'local_id': vehicle.id,
          if (effectiveUserId != null) 'user_id': effectiveUserId,
          'make': vehicle.make,
          'model': vehicle.model,
          'rego_plate': vehicle.regoPlate,
          'initial_odometer': vehicle.initialOdometer,
          'engine_capacity': vehicle.engineCapacity,
          'vehicle_type': vehicle.vehicleType.name,
          'bluetooth_device_name': vehicle.bluetoothDeviceName,
          'is_primary': vehicle.isPrimary,
          'tax_method': vehicle.taxMethod.name,
          'logbook_start_date': vehicle.logbookStartDate?.toIso8601String(),
          'client_dedup_id': vehicleDedupId,
          'start_odometer_photo_path': startOdoCloudPath,
          'start_odometer_verified_at':
              vehicle.startOdometerVerifiedAt?.toIso8601String(),
          'start_odometer_image_hash': vehicle.startOdometerImageHash,
          'end_odometer_photo_path': endOdoCloudPath,
          'end_odometer_verified_at':
              vehicle.endOdometerVerifiedAt?.toIso8601String(),
          'end_odometer_image_hash': vehicle.endOdometerImageHash,
          'updated_at': DateTime.now().toIso8601String(),
        }
      ];

      final vehicleResponse = await _httpClient.post(
        vehicleUri,
        headers: headers,
        body: jsonEncode(vehiclePayload),
      );

      if (vehicleResponse.statusCode < 200 ||
          vehicleResponse.statusCode >= 300) {
        return SyncResult(
            success: false,
            syncedTrips: 0,
            syncedExpenses: 0,
            rejectedOrIgnored: ignoredCount,
            errorMessage:
                'vehicles sync failed (HTTP ${vehicleResponse.statusCode}).');
      }

      if (eligibleTrips.isNotEmpty && effectiveUserId != null) {
        for (final trip in eligibleTrips) {
          try {
            final saved = await _retryTransient(() => writeVersionedTrip(
                trip, effectiveUserId, effectiveUserToken,
                onConflict: onTripConflict));
            if (saved == null) {
              await _outboxStore.enqueueConflict(
                SyncConflict(
                  id: 'trips:${trip.id}',
                  table: 'trips',
                  recordId: trip.id,
                  localPayload: tripPayload(trip, effectiveUserId),
                  remotePayload: const {},
                  detectedAt: DateTime.now().toUtc(),
                  reason:
                      'Trip changed on another device. Local edits kept. Review before retrying.',
                ),
              );
              failures.add(
                  'Trip changed on another device. Local edits kept. Review before retrying.');
              continue;
            }
            onTripSaved?.call(saved);
            syncedTripCount++;
          } catch (error) {
            if (error is! StateError) {
              await _outboxStore.enqueueMutation(
                OutboxMutation(
                  id: 'trips:${trip.id}',
                  table: 'trips',
                  recordId: trip.id,
                  ownerId: effectiveUserId,
                  payload: tripPayload(trip, effectiveUserId),
                  serverVersion: trip.serverVersion,
                  queuedAt: DateTime.now().toUtc(),
                ),
              );
            }
            failures.add(error is StateError
                ? error.message
                : 'Trip backup interrupted. Queued for retry when connected.');
          }
        }
      }

      if (eligibleExpenses.isNotEmpty) {
        final expensePayloads = <Map<String, dynamic>>[];
        for (final e in eligibleExpenses) {
          if (e.allocationError != null) {
            failures.add('expenses: ${e.allocationError}');
            continue;
          }
          final dedupId = e.clientDedupId ?? cloudId(e.id, effectiveUserId);
          String? cloudReceiptPath = e.receiptPath;
          String? computedSha256 = e.sha256Hash;

          if (cloudReceiptPath != null && cloudReceiptPath.isNotEmpty) {
            final localFile = File(cloudReceiptPath);
            if (localFile.existsSync()) {
              final uploadResult =
                  await _receiptStorageService.uploadExpenseReceiptWithHash(
                file: localFile,
                userId: effectiveUserId ?? 'anon',
                expenseId: e.id,
                userToken: effectiveUserToken,
              );
              if (uploadResult.remotePath != null) {
                cloudReceiptPath = uploadResult.remotePath;
                computedSha256 = e.sha256Hash ?? uploadResult.sha256Hash;
              } else {
                failures.add('expenses: receipt upload failed.');
                continue;
              }
            } else if (cloudReceiptPath.startsWith('/')) {
              failures.add('expenses: local receipt photo is missing.');
              continue;
            }
          }

          final cloudAudit = e.receiptAudit?.toJson();
          final localPages = e.receiptAudit?.currentFields['pagePaths'];
          if (cloudAudit != null &&
              localPages is List &&
              localPages.isNotEmpty) {
            final remotePages = <String>[];
            final transportHashes = <String?>[];
            var pageUploadFailed = false;
            for (var page = 0; page < localPages.length; page++) {
              final rawPath = localPages[page];
              if (rawPath is! String || rawPath.trim().isEmpty) {
                pageUploadFailed = true;
                break;
              }
              final path = rawPath;
              if (localPages.length == 1 &&
                  path == e.receiptPath &&
                  cloudReceiptPath != null &&
                  cloudReceiptPath.isNotEmpty) {
                remotePages.add(cloudReceiptPath);
                transportHashes.add(computedSha256);
                continue;
              }
              final local = File(path);
              if (await local.exists()) {
                final uploaded =
                    await _receiptStorageService.uploadExpenseReceiptWithHash(
                        file: local,
                        userId: effectiveUserId ?? 'anon',
                        expenseId: '${e.id}-page-${page + 1}',
                        userToken: effectiveUserToken);
                if (uploaded.remotePath == null) {
                  pageUploadFailed = true;
                  break;
                }
                remotePages.add(uploaded.remotePath!);
                transportHashes.add(uploaded.sha256Hash);
              } else if (!path.startsWith('/')) {
                remotePages.add(path);
                final saved =
                    e.receiptAudit?.currentFields['transportPageHashes'];
                transportHashes.add(saved is List && page < saved.length
                    ? saved[page] as String?
                    : null);
              } else {
                pageUploadFailed = true;
                break;
              }
            }
            if (pageUploadFailed) {
              failures.add('expenses: receipt page upload failed.');
              continue;
            }
            cloudAudit['currentFields'] = {
              ...e.receiptAudit!.currentFields,
              'pagePaths': remotePages,
              'transportPageHashes': transportHashes,
            };
          }

          expensePayloads.add({
            'id': cloudId(e.id, effectiveUserId),
            'local_id': e.id,
            if (effectiveUserId != null) 'user_id': effectiveUserId,
            'vehicle_id': e.vehicleId == null
                ? null
                : cloudId(e.vehicleId!, effectiveUserId),
            'expense_scope': e.expenseScope.name,
            'job_id': e.jobId,
            'linked_trip_id': e.linkedTripId == null
                ? null
                : cloudId(e.linkedTripId!, effectiveUserId),
            'date': e.date.toIso8601String(),
            'amount': e.amount,
            'gst_amount': e.gstAmount,
            'currency': e.currency,
            'supplier_abn': e.supplierAbn,
            'invoice_number': e.invoiceNumber,
            'category': e.category.name,
            'supplier': e.supplier ?? e.receiptAudit?.ocrMerchant,
            'allocations': e.allocations.map((line) => line.toJson()).toList(),
            'receipt_audit': cloudAudit,
            'is_vault_only': e.isVaultOnly,
            'vault_reason': e.vaultReason,
            'notes': e.notes,
            'receipt_storage_path': cloudReceiptPath,
            'sha256_hash': computedSha256,
            'business_percentage': e.businessPercentage,
            'client_dedup_id': dedupId,
            'deleted_at': e.deletedAt?.toIso8601String(),
            'updated_at': DateTime.now().toIso8601String(),
          });
        }

        if (expensePayloads.isNotEmpty) {
          final expUri =
              Uri.parse('$supabaseUrl/rest/v1/expenses?on_conflict=id');
          final expRes = await _httpClient.post(
            expUri,
            headers: headers,
            body: jsonEncode(expensePayloads),
          );

          if (expRes.statusCode >= 200 && expRes.statusCode < 300) {
            syncedExpenseCount = expensePayloads.length;
          } else {
            failures.add('expenses sync failed (HTTP ${expRes.statusCode}).');
          }
        }
      }

      return SyncResult(
        success: failures.isEmpty,
        errorMessage: failures.isEmpty ? null : failures.join(' '),
        syncedTrips: syncedTripCount,
        syncedExpenses: syncedExpenseCount,
        rejectedOrIgnored: ignoredCount,
        warnings: telemetryWarnings,
      );
    } catch (e) {
      return SyncResult(
        success: false,
        syncedTrips: 0,
        syncedExpenses: 0,
        rejectedOrIgnored: 0,
        errorMessage: e.toString(),
      );
    }
  }

  /// Detects GPS/BLE telemetry dropouts and odometer/continuity anomalies
  /// in [trips] without blocking offline-to-cloud backup.
  List<String> _detectTripTelemetryWarnings(List<Trip> trips) {
    if (trips.isEmpty) return const [];
    final warnings = <String>[];
    final sorted = [...trips]..sort((a, b) => a.date.compareTo(b.date));

    for (var i = 0; i < sorted.length; i++) {
      final t = sorted[i];
      if (t.distanceKm <= 0) {
        warnings.add(
          'Trip ${t.id} has zero or negative distance (${t.distanceKm} km); possible GPS/BLE dropout.',
        );
      }
      if (t.endOdometer < t.startOdometer) {
        warnings.add(
          'Trip ${t.id} has inverted odometer readings (${t.startOdometer} -> ${t.endOdometer}).',
        );
      }
      if (i > 0) {
        final prev = sorted[i - 1];
        if (t.startOdometer < prev.endOdometer) {
          warnings.add(
            'Trip ${t.id} has odometer continuity regression (${t.startOdometer} < ${prev.endOdometer} from trip ${prev.id}).',
          );
        }
      }
    }
    return warnings;
  }

  /// EVIDENCE GRAPH: Sync JobSites (POIs) to Supabase Cloud
  /// Conforms to `public.job_sites` table with non-blocking failure handling.
  Future<SyncResult> syncJobSitesToCloud({
    required List<JobSite> jobSites,
    String? userToken,
    String? userId,
    bool requireAuth = false,
  }) async {
    final effectiveUserId = userId ?? currentUser?.id;
    final effectiveUserToken = userToken ?? currentAccessToken;

    if (requireAuth &&
        (!isAuthenticated ||
            (currentUser == null && currentAccessToken == null)) &&
        effectiveUserId == null) {
      return SyncResult(
        success: false,
        syncedTrips: 0,
        syncedExpenses: 0,
        rejectedOrIgnored: 0,
        errorMessage: 'User is not authenticated. JobSite sync aborted.',
      );
    }

    if (jobSites.isEmpty) {
      return SyncResult(
        success: true,
        syncedTrips: 0,
        syncedExpenses: 0,
        rejectedOrIgnored: 0,
      );
    }

    try {
      final headers = _buildHeaders(effectiveUserToken);
      final payloads = jobSites
          .map((s) => {
                'id': cloudId(s.id, effectiveUserId),
                'local_id': s.id,
                if (effectiveUserId != null) 'user_id': effectiveUserId,
                'name': s.name,
                'client_name': s.clientName,
                'project_code': s.projectCode,
                'address': s.address,
                'latitude': s.latitude,
                'longitude': s.longitude,
                'radius_meters': s.radiusMeters,
                'is_active': s.isActive,
                'tracking_enabled': s.trackingEnabled,
                'created_at': s.createdAt.toIso8601String(),
                'updated_at': s.updatedAt.toIso8601String(),
              })
          .toList();

      final uri = Uri.parse('$supabaseUrl/rest/v1/job_sites?on_conflict=id');
      final res = await _httpClient.post(
        uri,
        headers: headers,
        body: jsonEncode(payloads),
      );

      final isSuccess = res.statusCode >= 200 && res.statusCode < 300;
      return SyncResult(
        success: isSuccess,
        syncedTrips: 0,
        syncedExpenses: isSuccess ? jobSites.length : 0,
        rejectedOrIgnored: isSuccess ? 0 : jobSites.length,
        errorMessage: isSuccess
            ? null
            : 'Supabase returned HTTP ${res.statusCode}: ${res.body}',
      );
    } catch (e, stack) {
      debugPrint(
          '[SyncEngine] Non-blocking error syncing job sites: $e\n$stack');
      return SyncResult(
        success: false,
        syncedTrips: 0,
        syncedExpenses: 0,
        rejectedOrIgnored: jobSites.length,
        errorMessage: e.toString(),
      );
    }
  }

  /// EVIDENCE GRAPH: Sync TripEvidenceLinks to Supabase Cloud
  /// Conforms to `public.trip_evidence_links` table with non-blocking failure handling.
  Future<SyncResult> syncEvidenceLinksToCloud({
    required List<Trip> trips,
    String? userToken,
    String? userId,
    bool requireAuth = false,
  }) async {
    final effectiveUserId = userId ?? currentUser?.id;
    final effectiveUserToken = userToken ?? currentAccessToken;

    if (requireAuth &&
        (!isAuthenticated ||
            (currentUser == null && currentAccessToken == null)) &&
        effectiveUserId == null) {
      return SyncResult(
        success: false,
        syncedTrips: 0,
        syncedExpenses: 0,
        rejectedOrIgnored: 0,
        errorMessage: 'User is not authenticated. Evidence links sync aborted.',
      );
    }

    final payloads = <Map<String, dynamic>>[];
    for (final trip in trips) {
      if (trip.isDeleted) continue;
      for (final link in trip.evidenceLinks) {
        final rawTripId = link.tripId.isNotEmpty ? link.tripId : trip.id;
        payloads.add({
          'id': cloudId(link.id, effectiveUserId),
          if (effectiveUserId != null) 'user_id': effectiveUserId,
          'trip_id': cloudId(rawTripId, effectiveUserId),
          'job_site_id': link.jobSiteId != null && link.jobSiteId!.isNotEmpty
              ? cloudId(link.jobSiteId!, effectiveUserId)
              : null,
          'expense_id': link.expenseId != null && link.expenseId!.isNotEmpty
              ? cloudId(link.expenseId!, effectiveUserId)
              : null,
          'evidence_id': link.evidenceId != null && link.evidenceId!.isNotEmpty
              ? cloudId(link.evidenceId!, effectiveUserId)
              : null,
          'confidence_score': link.confidenceScore,
          'association_method': link.associationMethod,
          'linked_at': link.linkedAt.toIso8601String(),
        });
      }
    }

    if (payloads.isEmpty) {
      return SyncResult(
        success: true,
        syncedTrips: 0,
        syncedExpenses: 0,
        rejectedOrIgnored: 0,
      );
    }

    try {
      final headers = _buildHeaders(effectiveUserToken);
      final uri =
          Uri.parse('$supabaseUrl/rest/v1/trip_evidence_links?on_conflict=id');
      final res = await _httpClient.post(
        uri,
        headers: headers,
        body: jsonEncode(payloads),
      );

      final isSuccess = res.statusCode >= 200 && res.statusCode < 300;
      return SyncResult(
        success: isSuccess,
        syncedTrips: 0,
        syncedExpenses: isSuccess ? payloads.length : 0,
        rejectedOrIgnored: isSuccess ? 0 : payloads.length,
        errorMessage: isSuccess
            ? null
            : 'Supabase returned HTTP ${res.statusCode}: ${res.body}',
      );
    } catch (e, stack) {
      debugPrint(
          '[SyncEngine] Non-blocking error syncing evidence links: $e\n$stack');
      return SyncResult(
        success: false,
        syncedTrips: 0,
        syncedExpenses: 0,
        rejectedOrIgnored: payloads.length,
        errorMessage: e.toString(),
      );
    }
  }

  /// EVIDENCE GRAPH: Pull TripEvidenceLinks from Supabase Cloud
  /// Queries `public.trip_evidence_links` and returns an empty list on error.
  Future<List<TripEvidenceLink>> pullEvidenceLinksFromCloud({
    String? userToken,
    String? userId,
  }) async {
    final effectiveUserId = userId ?? currentUser?.id;
    final effectiveUserToken = userToken ?? currentAccessToken;

    try {
      final headers = _buildHeaders(effectiveUserToken);
      final userFilter =
          effectiveUserId != null ? '&user_id=eq.$effectiveUserId' : '';
      final uri = Uri.parse(
          '$supabaseUrl/rest/v1/trip_evidence_links?select=*$userFilter&order=linked_at.asc,id.asc');
      final decoded = await _pages(uri, headers);
      final links = <TripEvidenceLink>[];
      for (final item in decoded) {
        try {
          final row = Map<String, dynamic>.from(item as Map);
          links.add(TripEvidenceLink.fromJson(row));
        } catch (e, stack) {
          debugPrint(
              '[SyncEngine] Warning parsing evidence link record: $e\n$stack');
        }
      }
      return links;
    } catch (e, stack) {
      debugPrint(
          '[SyncEngine] Non-blocking error pulling evidence links: $e\n$stack');
      return [];
    }
  }

  /// Soft-deletes an expense in Supabase so it does not resurrect on restore.
  Future<bool> softDeleteExpense({
    required String expenseId,
    required String userId,
    String? userToken,
  }) async {
    if (supabaseUrl.isEmpty || anonKey.isEmpty) return false;
    try {
      final token = userToken ?? anonKey;
      final cid = cloudId(expenseId, userId);
      final uri = Uri.parse(
        '$supabaseUrl/rest/v1/expenses?id=eq.$cid&user_id=eq.$userId',
      );
      final res = await _httpClient.patch(
        uri,
        headers: {
          'apikey': anonKey,
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
          'Prefer': 'return=minimal',
        },
        body: jsonEncode({'deleted_at': DateTime.now().toIso8601String()}),
      );
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('[SyncEngine] softDeleteExpense failed: $e');
      return false;
    }
  }

  /// RESTORE FROM CLOUD: Pulls existing vehicles, trips, and expenses
  /// Allows instant data recovery when reinstalling the app or switching devices.
  Future<CloudRestoreResult> restoreFromCloud({
    String? vehicleId,
    String? userToken,
    String? userId,
    bool requireAuth = false,
    Directory? localCacheDir,
  }) async {
    final effectiveUserId = userId ?? currentUser?.id;
    final effectiveUserToken = userToken ?? currentAccessToken;

    if (requireAuth &&
        (!isAuthenticated ||
            (currentUser == null && currentAccessToken == null)) &&
        effectiveUserId == null) {
      return CloudRestoreResult(
        success: false,
        vehicles: [],
        trips: [],
        expenses: [],
        corruptedRecordsCount: 0,
        errorMessage: 'User is not authenticated. Restore aborted.',
      );
    }

    try {
      final headers = _buildHeaders(effectiveUserToken);
      final userFilter =
          effectiveUserId != null ? '&user_id=eq.$effectiveUserId' : '';

      final vehUri =
          Uri.parse('$supabaseUrl/rest/v1/vehicles?select=*$userFilter');
      final vehRes = await _httpClient.get(vehUri, headers: headers);

      int failedRecords = 0;

      final vehicleIds = <String, String>{};
      final tripIds = <String, String>{};
      final List<Vehicle> restoredVehicles = [];
      if (vehRes.statusCode >= 200 && vehRes.statusCode < 300) {
        final List<dynamic> data = jsonDecode(vehRes.body);
        for (final item in data) {
          try {
            final row = Map<String, dynamic>.from(item as Map);
            vehicleIds[row['id'] as String] =
                (row['local_id'] ?? row['id']) as String;
            row['id'] = row['local_id'] ?? row['id'];
            restoredVehicles.add(Vehicle.fromJson(row));
          } catch (e, stack) {
            failedRecords++;
            debugPrint(
                '[SyncEngine] Warning parsing vehicle record: $e\n$stack');
          }
        }
      }

      if (vehRes.statusCode < 200 || vehRes.statusCode >= 300) failedRecords++;
      final tripFilter = vehicleId != null
          ? '&vehicle_id=eq.${cloudId(vehicleId, effectiveUserId)}'
          : '';
      final List<Trip> restoredTrips = [];
      try {
        final data = await _pages(
            Uri.parse(
                '$supabaseUrl/rest/v1/trips?select=*$userFilter$tripFilter&order=date.asc,id.asc'),
            headers);
        for (final item in data) {
          try {
            final row = Map<String, dynamic>.from(item as Map);
            tripIds[row['id'] as String] =
                (row['local_id'] ?? row['id']) as String;
            row['id'] = row['local_id'] ?? row['id'];
            row['vehicle_id'] = row['vehicle_id'] == null
                ? null
                : (vehicleIds[row['vehicle_id']] ?? row['vehicle_id']);
            final parsed = Trip.fromJson(row);
            restoredTrips.add(parsed.copyWith(date: parsed.date.toLocal()));
          } catch (e, stack) {
            failedRecords++;
            debugPrint('[SyncEngine] Warning parsing trip record: $e\n$stack');
          }
        }
      } catch (e, stack) {
        failedRecords++;
        debugPrint('[SyncEngineService] Failed restoring trips: $e\n$stack');
      }
      final expFilter = vehicleId != null
          ? '&vehicle_id=eq.${cloudId(vehicleId, effectiveUserId)}'
          : '';
      final expUri = Uri.parse(
          '$supabaseUrl/rest/v1/expenses?select=*$userFilter$expFilter&deleted_at=is.null&order=date.asc,id.asc');

      final List<VehicleExpense> restoredExpenses = [];
      final expenseIds = <String, String>{};
      try {
        final data = await _pages(expUri, headers);
        for (final item in data) {
          try {
            final row = Map<String, dynamic>.from(item as Map);
            final cloudExpId = row['id'] as String?;
            final localExpId = (row['local_id'] ?? row['id']) as String;
            if (cloudExpId != null) {
              expenseIds[cloudExpId] = localExpId;
            }
            row['id'] = localExpId;
            row['vehicle_id'] = row['vehicle_id'] == null
                ? null
                : (vehicleIds[row['vehicle_id']] ?? row['vehicle_id']);
            row['linked_trip_id'] =
                tripIds[row['linked_trip_id']] ?? row['linked_trip_id'];
            restoredExpenses.add(VehicleExpense.fromJson(row));
          } catch (e, stack) {
            failedRecords++;
            debugPrint(
                '[SyncEngine] Warning parsing expense record: $e\n$stack');
          }
        }
      } catch (e, stack) {
        failedRecords++;
        debugPrint(
            '[SyncEngineService] Failed restoring expenses: $e\n$stack');
      }
      for (var i = 0; i < restoredTrips.length; i++) {
        final trip = restoredTrips[i];
        restoredTrips[i] = trip.copyWith(
            linkedExpenseIds: restoredExpenses
                .where((e) => e.linkedTripId == trip.id && !e.isDeleted)
                .map((e) => e.id)
                .toList());
      }

      final jobSiteUri = Uri.parse(
          '$supabaseUrl/rest/v1/job_sites?select=*$userFilter&order=created_at.asc');
      final jobSiteRes = await _httpClient.get(jobSiteUri, headers: headers);

      final List<JobSite> restoredJobSites = [];
      final jobSiteIds = <String, String>{};
      if (jobSiteRes.statusCode >= 200 && jobSiteRes.statusCode < 300) {
        final List<dynamic> data = jsonDecode(jobSiteRes.body);
        for (final item in data) {
          try {
            final row = Map<String, dynamic>.from(item as Map);
            final cloudSiteId = row['id'] as String?;
            final localSiteId = (row['local_id'] ?? row['id']) as String;
            if (cloudSiteId != null) {
              jobSiteIds[cloudSiteId] = localSiteId;
            }
            row['id'] = localSiteId;
            restoredJobSites.add(JobSite.fromJson(row));
          } catch (e, stack) {
            failedRecords++;
            debugPrint(
                '[SyncEngine] Warning parsing job site record: $e\n$stack');
          }
        }
      }

      final pulledLinks = await pullEvidenceLinksFromCloud(
        userToken: effectiveUserToken,
        userId: effectiveUserId,
      );
      final expenseById = <String, VehicleExpense>{
        for (final e in restoredExpenses) e.id: e,
      };
      final tripIndexById = <String, int>{
        for (var i = 0; i < restoredTrips.length; i++) restoredTrips[i].id: i,
      };
      final List<TripEvidenceLink> restoredEvidenceLinks = [];
      final removedIds =
          restoredTrips.where((t) => t.isDeleted).map((t) => t.id).toSet();
      for (final rawLink in pulledLinks) {
        final localTripId = tripIds[rawLink.tripId] ?? rawLink.tripId;
        if (removedIds.contains(localTripId)) continue;
        final localExpenseId = rawLink.expenseId != null
            ? (expenseIds[rawLink.expenseId] ?? rawLink.expenseId)
            : null;
        final localJobSiteId = rawLink.jobSiteId != null
            ? (jobSiteIds[rawLink.jobSiteId] ?? rawLink.jobSiteId)
            : null;

        final matchedExpense =
            localExpenseId != null ? expenseById[localExpenseId] : null;
        final resolvedKind =
            (rawLink.associationMethod.contains('corroboration') ||
                    (matchedExpense?.category.isCarExpense ?? false))
                ? EvidenceLinkKind.corroboration
                : EvidenceLinkKind.deduction;

        final remapped = rawLink.copyWith(
          tripId: localTripId,
          expenseId: localExpenseId,
          jobSiteId: localJobSiteId,
          linkKind: resolvedKind,
        );
        restoredEvidenceLinks.add(remapped);

        final tripIdx = tripIndexById[localTripId];
        if (tripIdx == null) continue;

        final currentTrip = restoredTrips[tripIdx];
        final currentLinks =
            List<TripEvidenceLink>.from(currentTrip.evidenceLinks);
        final existingIdx = currentLinks.indexWhere((l) =>
            l.tripId == remapped.tripId &&
            l.expenseId == remapped.expenseId &&
            l.linkKind == remapped.linkKind);
        if (existingIdx >= 0) {
          currentLinks[existingIdx] = remapped;
        } else {
          currentLinks.add(remapped);
        }

        final currentExpenseIds =
            List<String>.from(currentTrip.linkedExpenseIds);
        if (resolvedKind == EvidenceLinkKind.deduction &&
            localExpenseId != null &&
            !(matchedExpense?.isDeleted ?? false) &&
            !currentExpenseIds.contains(localExpenseId)) {
          currentExpenseIds.add(localExpenseId);
        }

        restoredTrips[tripIdx] = currentTrip.copyWith(
          evidenceLinks: currentLinks,
          linkedExpenseIds: currentExpenseIds,
        );
      }

      if (localCacheDir != null) {
        for (int i = 0; i < restoredExpenses.length; i++) {
          final exp = restoredExpenses[i];
          final audit = exp.receiptAudit;
          final remotePages = audit?.currentFields['pagePaths'];
          if (audit != null && remotePages is List && remotePages.isNotEmpty) {
            final localPages = <String>[];
            final hashes = audit.currentFields['transportPageHashes'];
            var pagesFailed = false;
            for (var page = 0; page < remotePages.length; page++) {
              final rawPath = remotePages[page];
              if (rawPath is! String || rawPath.trim().isEmpty) {
                pagesFailed = true;
                break;
              }
              final path = rawPath;
              final rawExpected =
                  hashes is List && page < hashes.length ? hashes[page] : null;
              final expected = rawExpected is String ? rawExpected : null;
              if (await File(path).exists()) {
                if (expected != null &&
                    sha256.convert(await File(path).readAsBytes()).toString() !=
                        expected) {
                  pagesFailed = true;
                  break;
                }
                localPages.add(path);
                continue;
              }
              final target = ReceiptStorageService.getCachedReceiptFile(
                  cacheDirectory: localCacheDir,
                  sha256Hash: expected,
                  fallbackId: '${exp.id}-page-${page + 1}',
                  remotePath: path);
              final cached =
                  await _receiptStorageService.downloadAndCacheReceipt(
                      remotePath: path,
                      targetLocalPath: target.path,
                      userToken: effectiveUserToken,
                      expectedSha256: expected);
              if (cached == null) {
                pagesFailed = true;
                break;
              }
              localPages.add(cached.path);
            }
            if (pagesFailed) {
              failedRecords++;
            } else {
              final json = audit.toJson();
              json['currentFields'] = {
                ...audit.currentFields,
                'pagePaths': localPages
              };
              restoredExpenses[i] = exp.copyWith(
                  receiptPath: localPages.first,
                  receiptAudit: ReceiptAuditTrail.fromJson(json));
            }
            continue;
          }
          if (exp.receiptPath != null && exp.receiptPath!.isNotEmpty) {
            final f = File(exp.receiptPath!);
            if (!f.existsSync()) {
              final targetFile = ReceiptStorageService.getCachedReceiptFile(
                cacheDirectory: localCacheDir,
                sha256Hash: exp.sha256Hash,
                fallbackId: exp.id,
                remotePath: exp.receiptPath,
              );
              final cached =
                  await _receiptStorageService.downloadAndCacheReceipt(
                remotePath: exp.receiptPath!,
                targetLocalPath: targetFile.path,
                userToken: effectiveUserToken,
                expectedSha256: exp.sha256Hash,
              );
              if (cached != null) {
                restoredExpenses[i] = exp.copyWith(receiptPath: cached.path);
              } else {
                failedRecords++;
              }
            }
          }
        }

        for (int i = 0; i < restoredVehicles.length; i++) {
          var veh = restoredVehicles[i];
          if (veh.startOdometerPhotoPath != null &&
              veh.startOdometerPhotoPath!.isNotEmpty) {
            final f = File(veh.startOdometerPhotoPath!);
            if (!f.existsSync()) {
              final targetLocal =
                  '${localCacheDir.path}/odometer_${veh.id}_start.webp';
              final cached =
                  await _receiptStorageService.downloadAndCacheReceipt(
                remotePath: veh.startOdometerPhotoPath!,
                targetLocalPath: targetLocal,
                userToken: effectiveUserToken,
              );
              if (cached != null) {
                veh = veh.copyWith(startOdometerPhotoPath: cached.path);
              }
            }
          }
          if (veh.endOdometerPhotoPath != null &&
              veh.endOdometerPhotoPath!.isNotEmpty) {
            final f = File(veh.endOdometerPhotoPath!);
            if (!f.existsSync()) {
              final targetLocal =
                  '${localCacheDir.path}/odometer_${veh.id}_finish.webp';
              final cached =
                  await _receiptStorageService.downloadAndCacheReceipt(
                remotePath: veh.endOdometerPhotoPath!,
                targetLocalPath: targetLocal,
                userToken: effectiveUserToken,
              );
              if (cached != null) {
                veh = veh.copyWith(endOdometerPhotoPath: cached.path);
              }
            }
          }
          restoredVehicles[i] = veh;
        }
      }

      return CloudRestoreResult(
        success: failedRecords == 0,
        vehicles: restoredVehicles,
        trips: restoredTrips,
        expenses: restoredExpenses,
        jobSites: restoredJobSites,
        evidenceLinks: restoredEvidenceLinks,
        corruptedRecordsCount: failedRecords,
        errorMessage: failedRecords > 0
            ? '$failedRecords records or receipt files could not be restored completely. Available records were returned.'
            : null,
      );
    } catch (e, stack) {
      debugPrint('[SyncEngine] Warning during restoreFromCloud: $e\n$stack');
      return CloudRestoreResult(
        success: false,
        vehicles: [],
        trips: [],
        expenses: [],
        jobSites: [],
        evidenceLinks: [],
        corruptedRecordsCount: 0,
        errorMessage: e.toString(),
      );
    }
  }
}

class CloudRestoreResult {
  final bool success;
  final List<Vehicle> vehicles;
  final List<Trip> trips;
  final List<VehicleExpense> expenses;
  final List<JobSite> jobSites;
  final List<TripEvidenceLink> evidenceLinks;
  final int corruptedRecordsCount;
  final String? errorMessage;

  CloudRestoreResult({
    required this.success,
    required this.vehicles,
    required this.trips,
    required this.expenses,
    this.jobSites = const [],
    this.evidenceLinks = const [],
    this.corruptedRecordsCount = 0,
    this.errorMessage,
  });
}
