import 'package:flutter/material.dart';

import '../../services/sync/offline_outbox_store.dart';

/// Displays pending [SyncConflict] items and lets the user resolve each one.
class SyncConflictDialog extends StatefulWidget {
  final OfflineOutboxStore store;

  const SyncConflictDialog({super.key, required this.store});

  static Future<void> show(BuildContext context, OfflineOutboxStore store) {
    return showDialog<void>(
      context: context,
      builder: (_) => SyncConflictDialog(store: store),
    );
  }

  @override
  State<SyncConflictDialog> createState() => _SyncConflictDialogState();
}

class _SyncConflictDialogState extends State<SyncConflictDialog> {
  List<SyncConflict> _conflicts = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await widget.store.loadConflicts();
    if (!mounted) return;
    setState(() {
      _conflicts = items;
      _loading = false;
    });
  }

  Future<void> _resolve(SyncConflict conflict) async {
    await widget.store.resolveConflict(conflict.id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sync Conflicts'),
      content: SizedBox(
        width: 360,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _conflicts.isEmpty
                ? const Text('All sync conflicts have been resolved.')
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: _conflicts.length,
                    separatorBuilder: (_, __) => const Divider(),
                    itemBuilder: (_, index) {
                      final c = _conflicts[index];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${c.table.toUpperCase()} · ${c.recordId}',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            c.reason,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              TextButton(
                                onPressed: () => _resolve(c),
                                child: const Text('Keep Server'),
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
