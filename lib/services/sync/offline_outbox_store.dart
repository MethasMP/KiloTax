import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// A pending offline mutation queued for retry when connectivity returns.
class OutboxMutation {
  final String id;
  final String table;
  final String recordId;
  final String ownerId;
  final Map<String, dynamic> payload;
  final String? serverVersion;
  final DateTime queuedAt;
  final int attempts;

  const OutboxMutation({
    required this.id,
    required this.table,
    required this.recordId,
    required this.ownerId,
    required this.payload,
    this.serverVersion,
    required this.queuedAt,
    this.attempts = 0,
  });

  OutboxMutation copyWith({
    Map<String, dynamic>? payload,
    String? serverVersion,
    DateTime? queuedAt,
    int? attempts,
  }) {
    return OutboxMutation(
      id: id,
      table: table,
      recordId: recordId,
      ownerId: ownerId,
      payload: payload ?? this.payload,
      serverVersion: serverVersion ?? this.serverVersion,
      queuedAt: queuedAt ?? this.queuedAt,
      attempts: attempts ?? this.attempts,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'table': table,
        'recordId': recordId,
        'ownerId': ownerId,
        'payload': payload,
        'serverVersion': serverVersion,
        'queuedAt': queuedAt.toUtc().toIso8601String(),
        'attempts': attempts,
      };

  factory OutboxMutation.fromJson(Map<String, dynamic> json) {
    return OutboxMutation(
      id: json['id'] as String,
      table: json['table'] as String,
      recordId: json['recordId'] as String,
      ownerId: json['ownerId'] as String,
      payload: Map<String, dynamic>.from(json['payload'] as Map),
      serverVersion: json['serverVersion'] as String?,
      queuedAt: DateTime.parse(json['queuedAt'] as String).toUtc(),
      attempts: (json['attempts'] as num?)?.toInt() ?? 0,
    );
  }
}

/// A Server-Wins sync conflict preserved locally for user review.
class SyncConflict {
  final String id;
  final String table;
  final String recordId;
  final Map<String, dynamic> localPayload;
  final Map<String, dynamic> remotePayload;
  final DateTime detectedAt;
  final String reason;

  const SyncConflict({
    required this.id,
    required this.table,
    required this.recordId,
    required this.localPayload,
    required this.remotePayload,
    required this.detectedAt,
    required this.reason,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'table': table,
        'recordId': recordId,
        'localPayload': localPayload,
        'remotePayload': remotePayload,
        'detectedAt': detectedAt.toUtc().toIso8601String(),
        'reason': reason,
      };

  factory SyncConflict.fromJson(Map<String, dynamic> json) {
    return SyncConflict(
      id: json['id'] as String,
      table: json['table'] as String,
      recordId: json['recordId'] as String,
      localPayload: Map<String, dynamic>.from(json['localPayload'] as Map),
      remotePayload: Map<String, dynamic>.from(json['remotePayload'] as Map),
      detectedAt: DateTime.parse(json['detectedAt'] as String).toUtc(),
      reason: json['reason'] as String,
    );
  }
}

/// Disk-backed JSON store for offline-first sync mutations and conflicts.
class OfflineOutboxStore {
  final Future<Directory> Function() _directoryProvider;
  final String _fileName;

  OfflineOutboxStore({
    Future<Directory> Function()? directoryProvider,
    String fileName = 'sync_outbox_v1.json',
  })  : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory,
        _fileName = fileName;

  Future<File> _getFile() async {
    final dir = await _directoryProvider();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}/$_fileName');
  }

  Future<Map<String, dynamic>> _readState() async {
    try {
      final file = await _getFile();
      if (!await file.exists()) {
        return {'mutations': <dynamic>[], 'conflicts': <dynamic>[]};
      }
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        return {'mutations': <dynamic>[], 'conflicts': <dynamic>[]};
      }
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return {
        'mutations': List<dynamic>.from(decoded['mutations'] as List? ?? []),
        'conflicts': List<dynamic>.from(decoded['conflicts'] as List? ?? []),
      };
    } catch (e, stack) {
      debugPrint('[OfflineOutboxStore] Failed reading outbox: $e\n$stack');
      return {'mutations': <dynamic>[], 'conflicts': <dynamic>[]};
    }
  }

  Future<void> _writeState(
    List<OutboxMutation> mutations,
    List<SyncConflict> conflicts,
  ) async {
    final file = await _getFile();
    final payload = jsonEncode({
      'mutations': mutations.map((m) => m.toJson()).toList(),
      'conflicts': conflicts.map((c) => c.toJson()).toList(),
    });
    await file.writeAsString(payload, flush: true);
  }

  Future<List<OutboxMutation>> loadMutations() async {
    final state = await _readState();
    return (state['mutations'] as List)
        .map((e) => OutboxMutation.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<List<SyncConflict>> loadConflicts() async {
    final state = await _readState();
    return (state['conflicts'] as List)
        .map((e) => SyncConflict.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> enqueueMutation(OutboxMutation mutation) async {
    final mutations = await loadMutations();
    final conflicts = await loadConflicts();
    final idx = mutations.indexWhere(
      (m) => m.table == mutation.table && m.recordId == mutation.recordId,
    );
    if (idx >= 0) {
      mutations[idx] = mutation;
    } else {
      mutations.add(mutation);
    }
    await _writeState(mutations, conflicts);
  }

  Future<void> removeMutation(String id) async {
    final mutations = await loadMutations();
    final conflicts = await loadConflicts();
    mutations.removeWhere((m) => m.id == id);
    await _writeState(mutations, conflicts);
  }

  Future<void> incrementAttempt(String id) async {
    final mutations = await loadMutations();
    final conflicts = await loadConflicts();
    final idx = mutations.indexWhere((m) => m.id == id);
    if (idx >= 0) {
      mutations[idx] = mutations[idx].copyWith(attempts: mutations[idx].attempts + 1);
      await _writeState(mutations, conflicts);
    }
  }

  Future<void> enqueueConflict(SyncConflict conflict) async {
    final mutations = await loadMutations();
    final conflicts = await loadConflicts();
    final idx = conflicts.indexWhere(
      (c) => c.table == conflict.table && c.recordId == conflict.recordId,
    );
    if (idx >= 0) {
      conflicts[idx] = conflict;
    } else {
      conflicts.add(conflict);
    }
    await _writeState(mutations, conflicts);
  }

  Future<void> resolveConflict(String id) async {
    final mutations = await loadMutations();
    final conflicts = await loadConflicts();
    conflicts.removeWhere((c) => c.id == id);
    await _writeState(mutations, conflicts);
  }

  Future<void> clearAll() async {
    await _writeState(const [], const []);
  }
}
