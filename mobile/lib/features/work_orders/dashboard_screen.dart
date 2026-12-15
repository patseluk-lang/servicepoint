import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../offline/sync_controller.dart';
import '../equipment/qr_scanner_screen.dart';
import '../auth/auth_controller.dart';
import '../auth/profile_screen.dart';
import 'dashboard_stats.dart';
import 'sync_status_screen.dart';
import 'widgets.dart';
import 'work_orders_repository.dart';
import 'work_orders_screen.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).value;
    final orders = ref.watch(myWorkOrdersProvider);
    final sync = ref.watch(syncProvider);

    void openList(WorkOrderFilter filter) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WorkOrdersScreen(initialFilter: filter)));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('ServicePoint'),
        actions: [
          IconButton(
            tooltip: 'Scan equipment',
            icon: const Icon(Icons.qr_code_scanner),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const QrScannerScreen())),
          ),
          SyncButton(state: sync),
          IconButton(
            tooltip: 'Profile',
            icon: const Icon(Icons.account_circle_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ProfileScreen())),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(syncProvider.notifier).sync(),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Hello, ${user?.fullName ?? ''}', style: Theme.of(context).textTheme.titleLarge),
            if (sync.offline || sync.conflicts > 0) ...[
              const SizedBox(height: 12),
              SyncSummary(state: sync),
            ],
            const SizedBox(height: 16),
            switch (orders) {
              AsyncData(:final value) when value.isEmpty && sync.lastSyncAt == null => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('No work orders on the phone yet. Pull down to sync.', textAlign: TextAlign.center),
                ),
              AsyncData(:final value) => _StatsGrid(stats: DashboardStats.from(value, DateTime.now()), onOpen: openList),
              AsyncError() => LoadError(
                  message: 'Could not read work orders on the phone.',
                  onRetry: () => ref.invalidate(myWorkOrdersProvider),
                ),
              _ => const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
            },
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => openList(WorkOrderFilter.active),
              icon: const Icon(Icons.list_alt),
              label: const Text('My work orders'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sync state in the app bar. Opens the queue screen.
class SyncButton extends StatelessWidget {
  const SyncButton({super.key, required this.state});

  final SyncState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final waiting = state.pending + state.conflicts;
    final icon = switch (state) {
      SyncState(running: true) => const Icon(Icons.sync),
      SyncState(conflicts: > 0) => Icon(Icons.sync_problem, color: scheme.error),
      SyncState(offline: true) => const Icon(Icons.cloud_off),
      SyncState(pending: > 0) => const Icon(Icons.cloud_upload_outlined),
      _ => const Icon(Icons.cloud_done_outlined),
    };
    return IconButton(
      tooltip: 'Sync',
      icon: waiting > 0 ? Badge(label: Text('$waiting'), child: icon) : icon,
      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SyncStatusScreen())),
    );
  }
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.stats, required this.onOpen});

  final DashboardStats stats;
  final void Function(WorkOrderFilter) onOpen;

  @override
  Widget build(BuildContext context) {
    final cards = [
      ('New', stats.newOrders, WorkOrderFilter.newOrders, Icons.assignment_outlined),
      ('In work', stats.inWork, WorkOrderFilter.inWork, Icons.build_outlined),
      ('Overdue', stats.overdue, WorkOrderFilter.overdue, Icons.alarm),
      ('Completed today', stats.completedToday, WorkOrderFilter.completed, Icons.check_circle_outline),
    ];

    // Cards take the height of their content, so large system font sizes do not overflow.
    Widget card((String, int, WorkOrderFilter, IconData) data) {
      final (title, count, filter, icon) = data;
      return Expanded(
        child: Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onOpen(filter),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon),
                  const SizedBox(height: 8),
                  Text('$count', style: Theme.of(context).textTheme.headlineMedium),
                  Text(title),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget row(int first) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [card(cards[first]), const SizedBox(width: 12), card(cards[first + 1])],
        ),
      );
    }

    return Column(children: [row(0), const SizedBox(height: 12), row(2)]);
  }
}
