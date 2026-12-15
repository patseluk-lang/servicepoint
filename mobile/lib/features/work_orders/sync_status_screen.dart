import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/work_order.dart';
import '../../offline/queue_entry.dart';
import '../../offline/sync_controller.dart';
import '../../offline/sync_engine.dart';
import '../../providers.dart';
import 'widgets.dart';
import 'work_orders_repository.dart';

/// The offline queue: what is waiting to be sent and what the server rejected.
class SyncStatusScreen extends ConsumerWidget {
  const SyncStatusScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncProvider);
    final queue = ref.watch(queueProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sync'),
        actions: [
          IconButton(
            tooltip: 'Sync now',
            icon: const Icon(Icons.sync),
            onPressed: sync.running ? null : () => ref.read(syncProvider.notifier).sync(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SyncSummary(state: sync),
          const SizedBox(height: 16),
          switch (queue) {
            AsyncData(:final value) when value.isEmpty =>
              const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Everything is sent'))),
            AsyncData(:final value) => Column(children: [for (final group in _byOrder(value)) _OrderQueue(entries: group)]),
            AsyncError() => const Text('Could not read the queue on the phone.'),
            _ => const Center(child: CircularProgressIndicator()),
          },
        ],
      ),
    );
  }

  static List<List<QueueEntry>> _byOrder(List<QueueEntry> entries) {
    final groups = <String, List<QueueEntry>>{};
    for (final e in entries) {
      groups.putIfAbsent(e.workOrderId, () => []).add(e);
    }
    return groups.values.toList();
  }
}

class SyncSummary extends StatelessWidget {
  const SyncSummary({super.key, required this.state});

  final SyncState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color, text) = switch (state) {
      SyncState(running: true) => (Icons.sync, scheme.primary, 'Syncing...'),
      SyncState(conflicts: > 0) => (Icons.sync_problem, scheme.error, '${state.conflicts} change(s) rejected by the server'),
      SyncState(offline: true) => (
          Icons.cloud_off,
          scheme.outline,
          'Offline. ${state.pending} change(s) saved on the phone will be sent when the connection is back.',
        ),
      SyncState(pending: > 0) => (Icons.cloud_upload_outlined, scheme.primary, '${state.pending} change(s) waiting to be sent'),
      _ => (Icons.cloud_done_outlined, scheme.primary, 'All changes are sent'),
    };
    final last = state.lastSyncAt == null ? 'Never synced' : 'Last sync ${formatDateTime(state.lastSyncAt!)}';

    return Card(
      child: ListTile(
        leading: Icon(icon, color: color),
        title: Text(text),
        subtitle: Text(last),
      ),
    );
  }
}

class _OrderQueue extends ConsumerWidget {
  const _OrderQueue({required this.entries});

  final List<QueueEntry> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orderId = entries.first.workOrderId;
    final conflict = entries.where((e) => e.isConflict).firstOrNull;
    final server = conflict?.serverState;
    final serverOrder = server == null ? null : WorkOrder.fromJson(server);
    // Sending the same changes again makes sense only after a version conflict on an open work order.
    final canReapply = conflict?.errorCode == 'VERSION_CONFLICT' && serverOrder != null && !serverOrder.isClosed;

    Future<void> resolve(Future<void> Function() action) async {
      await action();
      ref.invalidate(queueProvider);
      ref.invalidate(myWorkOrdersProvider);
      ref.invalidate(workOrderProvider(orderId));
      await ref.read(syncProvider.notifier).refreshCounters();
      await ref.read(syncProvider.notifier).sync();
    }

    final store = ref.read(localStoreProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(serverOrder?.number ?? 'Work order', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            for (final e in entries)
              Text(
                '${e.isConflict ? 'Rejected' : 'Waiting'}: ${e.label}',
                style: e.isConflict ? TextStyle(color: Theme.of(context).colorScheme.error) : null,
              ),
            if (conflict != null) ...[
              const SizedBox(height: 8),
              Text(conflict.errorMessage ?? 'The server rejected this change.'),
              if (serverOrder != null)
                Text(
                  'On the server now: ${WorkOrderStatus.label(serverOrder.status)}, version ${serverOrder.version}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () => resolve(() => SyncEngine.discard(store, orderId)),
                    child: const Text('Discard my changes'),
                  ),
                  if (canReapply)
                    FilledButton(
                      onPressed: () => resolve(() => SyncEngine.reapply(store, orderId)),
                      child: const Text('Apply my changes again'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
