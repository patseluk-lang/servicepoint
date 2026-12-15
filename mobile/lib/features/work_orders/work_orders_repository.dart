import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/idempotency.dart';
import '../../models/spare_part.dart';
import '../../models/work_order.dart';
import '../../offline/local_apply.dart';
import '../../offline/local_store.dart';
import '../../offline/queue_entry.dart';
import '../../offline/sync_controller.dart';
import '../../providers.dart';
import '../auth/auth_controller.dart';

/// Reads and changes work orders on the phone. Every change goes into the offline queue first;
/// the sync sends it to the server when there is a connection.
class WorkOrdersRepository {
  WorkOrdersRepository(this._store, {required this.authorName, DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final LocalStore _store;
  final String authorName;
  final DateTime Function() _clock;

  Future<List<WorkOrder>> mine() async {
    final queue = await _store.queue();
    final orders = [
      for (final server in await _store.serverOrders())
        WorkOrder.fromJson(applyEntries(server, queue.where((e) => e.workOrderId == server['id']))),
    ];
    orders.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return orders;
  }

  Future<WorkOrder?> find(String id) async {
    final server = await _store.serverOrder(id);
    if (server == null) {
      return null;
    }
    final queue = await _store.queue();
    return WorkOrder.fromJson(applyEntries(server, queue.where((e) => e.workOrderId == id)));
  }

  Future<List<SparePart>> searchParts(String search) async {
    final text = search.trim().toLowerCase();
    final parts = [for (final json in await _store.parts()) SparePart.fromJson(json)];
    final found = text.isEmpty
        ? parts
        : parts.where((p) => p.name.toLowerCase().contains(text) || p.sku.toLowerCase().contains(text)).toList();
    found.sort((a, b) => a.name.compareTo(b.name));
    return found;
  }

  /// accept, start, wait-parts or resume.
  Future<void> changeStatus(WorkOrder order, String action) {
    return _queue(order, QueueEntry.status, {'action': action});
  }

  Future<void> recordDiagnostics(WorkOrder order, String text) {
    return _queue(order, QueueEntry.diagnostics, {'text': text});
  }

  /// Adding a part that is already in the work order replaces its quantity.
  Future<void> setPart(WorkOrder order, SparePart part, double quantity) {
    return _queue(order, QueueEntry.setPart, {
      'sparePartId': part.id,
      'quantity': quantity,
      'sparePart': {
        'id': part.id,
        'name': part.name,
        'sku': part.sku,
        'unit': part.unit,
        'quantityOnHand': part.quantityOnHand,
      },
    });
  }

  Future<void> removePart(WorkOrder order, PartLine line) {
    return _queue(order, QueueEntry.removePart, {'lineId': line.id, 'sparePartId': line.sparePartId, 'sku': line.sku});
  }

  Future<void> complete(WorkOrder order, {required String workPerformed, required int laborMinutes}) {
    return _queue(order, QueueEntry.complete, {'workPerformed': workPerformed, 'laborMinutes': laborMinutes});
  }

  Future<void> addComment(WorkOrder order, String text) {
    return _queue(order, QueueEntry.comment, {'text': text, 'author': authorName});
  }

  /// [path] is a photo already copied into the app folder by PhotoStore.keep.
  Future<void> addPhoto(WorkOrder order, String path) {
    return _queue(order, QueueEntry.photo, {'path': path, 'author': authorName});
  }

  Future<void> _queue(WorkOrder order, String type, Map<String, dynamic> payload) {
    final entry = QueueEntry(
      id: newIdempotencyKey(),
      workOrderId: order.id,
      type: type,
      payload: payload,
      // The version the technician is looking at, local changes included. The server raises
      // the version once per change, so the queued changes line up with it one after another.
      baseVersion: type == QueueEntry.comment || type == QueueEntry.photo ? null : order.version,
      createdAt: _clock(),
    );
    return _store.addEntry(entry);
  }
}

final workOrdersRepositoryProvider = Provider<WorkOrdersRepository>((ref) {
  final user = ref.watch(authProvider).value;
  return WorkOrdersRepository(ref.watch(localStoreProvider), authorName: user?.fullName ?? 'Me');
});

final myWorkOrdersProvider = FutureProvider.autoDispose<List<WorkOrder>>((ref) {
  return ref.watch(workOrdersRepositoryProvider).mine();
});

final workOrderProvider = FutureProvider.autoDispose.family<WorkOrder?, String>((ref, id) {
  return ref.watch(workOrdersRepositoryProvider).find(id);
});

final queueProvider = FutureProvider.autoDispose<List<QueueEntry>>((ref) {
  return ref.watch(localStoreProvider).queue();
});

/// Runs a change on the phone, refreshes what the screens show and starts a sync.
Future<void> runLocalChange(WidgetRef ref, String workOrderId, Future<void> Function(WorkOrdersRepository) change) async {
  await change(ref.read(workOrdersRepositoryProvider));
  ref.invalidate(workOrderProvider(workOrderId));
  ref.invalidate(myWorkOrdersProvider);
  ref.invalidate(queueProvider);
  final sync = ref.read(syncProvider.notifier);
  await sync.refreshCounters();
  // The screen does not wait for the server: the change is already saved on the phone.
  unawaited(sync.sync());
}
