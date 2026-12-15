import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/work_orders/work_orders_repository.dart';
import '../providers.dart';

class SyncState {
  const SyncState({
    this.running = false,
    this.offline = false,
    this.pending = 0,
    this.conflicts = 0,
    this.lastSyncAt,
  });

  final bool running;
  final bool offline;
  final int pending;
  final int conflicts;
  final DateTime? lastSyncAt;

  SyncState copyWith({bool? running, bool? offline, int? pending, int? conflicts, DateTime? lastSyncAt}) {
    return SyncState(
      running: running ?? this.running,
      offline: offline ?? this.offline,
      pending: pending ?? this.pending,
      conflicts: conflicts ?? this.conflicts,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
    );
  }
}

/// Runs a sync when the app opens, after every action and every 30 seconds.
class SyncController extends Notifier<SyncState> {
  static const interval = Duration(seconds: 30);

  @override
  SyncState build() {
    final timer = Timer.periodic(interval, (_) => sync());
    ref.onDispose(timer.cancel);
    Future.microtask(sync);
    return const SyncState();
  }

  Future<void> sync() async {
    if (state.running || await ref.read(tokenStoreProvider).read() == null) {
      return;
    }
    state = state.copyWith(running: true);
    final result = await ref.read(syncEngineProvider).run();
    final store = ref.read(localStoreProvider);
    final queue = await store.queue();
    final last = await store.meta('lastSyncAt');

    ref.invalidate(myWorkOrdersProvider);
    ref.invalidate(workOrderProvider);
    ref.invalidate(queueProvider);

    state = SyncState(
      offline: result.offline,
      pending: queue.where((e) => !e.isConflict).length,
      conflicts: queue.where((e) => e.isConflict).length,
      lastSyncAt: last == null ? null : DateTime.parse(last),
    );
  }

  /// Updates the counters after a change made on the phone, before the next sync finishes.
  Future<void> refreshCounters() async {
    final queue = await ref.read(localStoreProvider).queue();
    state = state.copyWith(
      pending: queue.where((e) => !e.isConflict).length,
      conflicts: queue.where((e) => e.isConflict).length,
    );
  }
}

final syncProvider = NotifierProvider<SyncController, SyncState>(SyncController.new);
