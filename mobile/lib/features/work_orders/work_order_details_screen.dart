import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_exception.dart';
import '../../models/work_order.dart';
import 'widgets.dart';
import 'work_orders_repository.dart';

/// The next status action a technician can take, by current status.
({String action, String label})? nextAction(String status) {
  return switch (status) {
    WorkOrderStatus.assigned => (action: 'accept', label: 'Accept'),
    WorkOrderStatus.accepted => (action: 'start', label: 'Start work'),
    WorkOrderStatus.inProgress => (action: 'wait-parts', label: 'Waiting for parts'),
    WorkOrderStatus.waitingForParts => (action: 'resume', label: 'Resume work'),
    _ => null,
  };
}

class WorkOrderDetailsScreen extends ConsumerStatefulWidget {
  const WorkOrderDetailsScreen({super.key, required this.workOrderId});

  final String workOrderId;

  @override
  ConsumerState<WorkOrderDetailsScreen> createState() => _WorkOrderDetailsScreenState();
}

class _WorkOrderDetailsScreenState extends ConsumerState<WorkOrderDetailsScreen> {
  bool _busy = false;

  Future<void> _runAction(WorkOrder order, String action) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(workOrdersRepositoryProvider).changeStatus(order, action);
    } on ApiException catch (e) {
      final text = e.code == 'VERSION_CONFLICT'
          ? 'Someone else changed this work order. The latest version is shown.'
          : e.message;
      messenger.showSnackBar(SnackBar(content: Text(text)));
    } finally {
      ref.invalidate(workOrderProvider(order.id));
      ref.invalidate(myWorkOrdersProvider);
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(workOrderProvider(widget.workOrderId));

    return Scaffold(
      appBar: AppBar(title: Text(async.value?.number ?? 'Work order')),
      body: switch (async) {
        AsyncData(:final value) => _Details(order: value),
        AsyncError(:final error) => LoadError(
            message: error is ApiException ? error.message : 'Could not load the work order.',
            onRetry: () => ref.invalidate(workOrderProvider(widget.workOrderId)),
          ),
        _ => const Center(child: CircularProgressIndicator()),
      },
      bottomNavigationBar: switch (async) {
        AsyncData(:final value) when nextAction(value.status) != null => SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: _busy ? null : () => _runAction(value, nextAction(value.status)!.action),
                child: _busy
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(nextAction(value.status)!.label),
              ),
            ),
          ),
        _ => null,
      },
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({required this.order});

  final WorkOrder order;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final overdue = order.isOverdue(DateTime.now());

    Widget section(String title, List<Widget> children) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: text.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary)),
            const SizedBox(height: 4),
            ...children,
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(child: Text(WorkOrderStatus.label(order.status), style: text.titleLarge)),
            PriorityBadge(order.priority),
          ],
        ),
        const SizedBox(height: 16),
        section('Problem', [Text(order.problemDescription), Text(order.faultCategory, style: text.bodySmall)]),
        section('Equipment', [Text(order.equipmentName), Text('S/N ${order.equipmentSerial}', style: text.bodySmall)]),
        section('Location', [Text(order.clientName), Text(order.locationName), Text(order.locationAddress)]),
        section('Due', [
          Text(
            order.dueAt == null ? 'No due date' : formatDateTime(order.dueAt!),
            style: overdue ? TextStyle(color: Theme.of(context).colorScheme.error) : null,
          ),
        ]),
        if (order.diagnosticsText != null) section('Diagnostics', [Text(order.diagnosticsText!)]),
        if (order.parts.isNotEmpty)
          section('Parts', [
            for (final p in order.parts)
              Text(
                '${p.name} (${p.sku}): ${p.quantity} ${p.unit}${p.enoughStock ? '' : ', not enough in stock'}',
              ),
          ]),
        if (order.workPerformed != null)
          section('Work performed', [
            Text(order.workPerformed!),
            if (order.laborMinutes != null) Text('${order.laborMinutes} min', style: text.bodySmall),
          ]),
        if (order.comments.isNotEmpty)
          section('Comments', [
            for (final c in order.comments)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('${c.author}, ${formatDateTime(c.createdAt)}\n${c.text}'),
              ),
          ]),
      ],
    );
  }
}
