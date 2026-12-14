import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_exception.dart';
import '../../models/spare_part.dart';
import '../../models/work_order.dart';
import 'action_errors.dart';
import 'diagnostics_screen.dart';
import 'order_refresh.dart';
import 'parts_screen.dart';
import 'widgets.dart';
import 'work_orders_repository.dart';
import 'work_report_screen.dart';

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

/// Diagnostics and parts are recorded only while the work is going on.
bool canRecordWork(String status) {
  return status == WorkOrderStatus.inProgress || status == WorkOrderStatus.waitingForParts;
}

class WorkOrderDetailsScreen extends ConsumerStatefulWidget {
  const WorkOrderDetailsScreen({super.key, required this.workOrderId});

  final String workOrderId;

  @override
  ConsumerState<WorkOrderDetailsScreen> createState() => _WorkOrderDetailsScreenState();
}

class _WorkOrderDetailsScreenState extends ConsumerState<WorkOrderDetailsScreen> {
  bool _busy = false;

  Future<void> _changeStatus(WorkOrder order, String action) async {
    setState(() => _busy = true);
    try {
      await ref.read(workOrdersRepositoryProvider).changeStatus(order, action);
    } on ApiException catch (e) {
      if (mounted) {
        showActionError(context, e);
      }
    } finally {
      refreshOrder(ref, order.id);
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _addComment(WorkOrder order) async {
    final text = await _askComment(context);
    if (text == null) {
      return;
    }
    try {
      await ref.read(workOrdersRepositoryProvider).addComment(order, text);
    } on ApiException catch (e) {
      if (mounted) {
        showActionError(context, e);
      }
    } finally {
      refreshOrder(ref, order.id);
    }
  }

  void _open(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(workOrderProvider(widget.workOrderId));

    return Scaffold(
      appBar: AppBar(title: Text(async.value?.number ?? 'Work order')),
      body: switch (async) {
        AsyncData(:final value) => _Details(
            order: value,
            actions: value.isClosed
                ? const []
                : [
                    if (canRecordWork(value.status)) ...[
                      OutlinedButton.icon(
                        onPressed: () => _open(DiagnosticsScreen(order: value)),
                        icon: const Icon(Icons.troubleshoot),
                        label: const Text('Diagnostics'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _open(PartsScreen(workOrderId: value.id)),
                        icon: const Icon(Icons.inventory_2_outlined),
                        label: Text('Parts used (${value.parts.length})'),
                      ),
                    ],
                    OutlinedButton.icon(
                      onPressed: () => _addComment(value),
                      icon: const Icon(Icons.comment_outlined),
                      label: const Text('Add comment'),
                    ),
                  ],
          ),
        AsyncError(:final error) => LoadError(
            message: error is ApiException ? error.message : 'Could not load the work order.',
            onRetry: () => refreshOrder(ref, widget.workOrderId),
          ),
        _ => const Center(child: CircularProgressIndicator()),
      },
      bottomNavigationBar: switch (async) {
        AsyncData(:final value) when nextAction(value.status) != null => SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              // Both buttons get the same height even when a label wraps on a large system font.
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: value.status == WorkOrderStatus.inProgress
                          ? OutlinedButton(
                              onPressed: _busy ? null : () => _changeStatus(value, nextAction(value.status)!.action),
                              child: Text(nextAction(value.status)!.label, textAlign: TextAlign.center),
                            )
                          : FilledButton(
                              onPressed: _busy ? null : () => _changeStatus(value, nextAction(value.status)!.action),
                              child: _busy
                                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                  : Text(nextAction(value.status)!.label, textAlign: TextAlign.center),
                            ),
                    ),
                    if (value.status == WorkOrderStatus.inProgress) ...[
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: _busy ? null : () => _open(WorkReportScreen(order: value)),
                          child: const Text('Complete', textAlign: TextAlign.center),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        _ => null,
      },
    );
  }
}

Future<String?> _askComment(BuildContext context) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Comment'),
      content: TextField(controller: controller, autofocus: true, minLines: 2, maxLines: 6, maxLength: 2000),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final text = controller.text.trim();
            Navigator.of(context).pop(text.isEmpty ? null : text);
          },
          child: const Text('Add'),
        ),
      ],
    ),
  );
}

class _Details extends StatelessWidget {
  const _Details({required this.order, required this.actions});

  final WorkOrder order;
  final List<Widget> actions;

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
        if (actions.isNotEmpty) ...[
          Wrap(spacing: 8, runSpacing: 8, children: actions),
          const SizedBox(height: 20),
        ],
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
                '${p.name} (${p.sku}): ${formatQuantity(p.quantity)} ${p.unit}'
                '${p.writtenOff ? ', written off' : p.enoughStock ? '' : ', not enough in stock'}',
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
