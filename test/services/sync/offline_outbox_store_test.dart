import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/services/sync/offline_outbox_store.dart';

void main() {
  late Directory tempDir;
  late OfflineOutboxStore store;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('outbox_store_test_');
    store = OfflineOutboxStore(directoryProvider: () async => tempDir);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('enqueues, deduplicates, increments attempts, and removes mutations',
      () async {
    final m1 = OutboxMutation(
      id: 'trips:t1',
      table: 'trips',
      recordId: 't1',
      ownerId: 'u1',
      payload: {'id': 't1', 'distance_km': 12.5},
      serverVersion: '2026-12-16T00:00:00Z',
      queuedAt: DateTime.utc(2026, 12, 16),
    );
    await store.enqueueMutation(m1);

    final m1Updated = m1.copyWith(payload: {'id': 't1', 'distance_km': 15.0});
    await store.enqueueMutation(m1Updated);

    var loaded = await store.loadMutations();
    expect(loaded.length, 1);
    expect(loaded.single.payload['distance_km'], 15.0);

    await store.incrementAttempt('trips:t1');
    loaded = await store.loadMutations();
    expect(loaded.single.attempts, 1);

    // Verify persistence across a fresh store instance.
    final store2 = OfflineOutboxStore(directoryProvider: () async => tempDir);
    final loaded2 = await store2.loadMutations();
    expect(loaded2.length, 1);
    expect(loaded2.single.attempts, 1);

    await store2.removeMutation('trips:t1');
    expect(await store.loadMutations(), isEmpty);
  });

  test('enqueues, deduplicates, and resolves sync conflicts', () async {
    final c1 = SyncConflict(
      id: 'trips:t2',
      table: 'trips',
      recordId: 't2',
      localPayload: {'id': 't2', 'purpose': 'Site A'},
      remotePayload: {'id': 't2', 'purpose': 'Site B'},
      detectedAt: DateTime.utc(2026, 12, 16),
      reason: 'Server version mismatch',
    );
    await store.enqueueConflict(c1);
    await store.enqueueConflict(c1);

    final conflicts = await store.loadConflicts();
    expect(conflicts.length, 1);
    expect(conflicts.single.remotePayload['purpose'], 'Site B');

    await store.resolveConflict('trips:t2');
    expect(await store.loadConflicts(), isEmpty);
  });
}
