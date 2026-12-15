import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/spare_part.dart';
import '../../models/work_order.dart';
import '../../offline/queue_entry.dart';
import '../equipment/equipment_screen.dart';
import 'diagnostics_screen.dart';
import 'parts_screen.dart';
import 'photos.dart';
import 'sync_status_screen.dart';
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
  // A second tap before the screen shows the new status would queue the same action twice.
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final workOrderId = widget.workOrderId;
    final async = ref.watch(workOrderProvider(workOrderId));
    final queue = ref.watch(queueProvider).value ?? const <QueueEntry>[];
    final mine = queue.where((e) => e.workOrderId == workOrderId).toList();

    void open(Widget screen) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    }

    Future<void> changeStatus(WorkOrder order, String action) async {
      if (_busy) {
        return;
      }
      setState(() => _busy = true);
      try {
        await runLocalChange(ref, order.id, (repo) => repo.changeStatus(order, action));
      } finally {
        if (mounted) {
          setState(() => _busy = false);
        }
      }
    }

    Future<void> addComment(WorkOrder order) async {
      final text = await _askComment(context);
      if (text != null) {
        await runLocalChange(ref, order.id, (repo) => repo.addComment(order, text));
      }
    }

    final order = async.value;
    return Scaffold(
      appBar: AppBar(title: Text(order?.number ?? 'Work order')),
      body: switch (async) {
        AsyncData(value: null) => const Center(child: Text('This work order is no longer on the phone.')),
        AsyncData(value: final WorkOrder value) => _Details(
            order: value,
            queue: mine,
            onOpenSync: () => open(const SyncStatusScreen()),
            actions: value.isClosed
                ? const []
                : [
                    if (canRecordWork(value.status)) ...[
                      OutlinedButton.icon(
                        onPressed: () => open(DiagnosticsScreen(order: value)),
                        icon: const Icon(Icons.troubleshoot),
                        label: const Text('Diagnostics'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => open(PartsScreen(workOrderId: value.id)),
                        icon: const Icon(Icons.inventory_2_outlined),
                        label: Text('Parts used (${value.parts.length})'),
                      ),
                    ],
                    OutlinedButton.icon(
                      onPressed: () => addComment(value),
                      icon: const Icon(Icons.comment_outlined),
                      label: const Text('Add comment'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => takePhoto(ref, value),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('Add photo'),
                    ),
                  ],
          ),
        AsyncError() => LoadError(
            message: 'Could not read the work order on the phone.',
            onRetry: () => ref.invalidate(workOrderProvider(workOrderId)),
          ),
        _ => const Center(child: CircularProgressIndicator()),
      },
      bottomNavigationBar: switch (order) {
        final WorkOrder value when nextAction(value.status) != null => SafeArea(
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
                              onPressed: () => changeStatus(value, nextAction(value.status)!.action),
                              child: Text(nextAction(value.status)!.label, textAlign: TextAlign.center),
                            )
                          : FilledButton(
                              onPressed: () => changeStatus(value, nextAction(value.status)!.action),
                              child: Text(nextAction(value.status)!.label, textAlign: TextAlign.center),
                            ),
                    ),
                    if (value.status == WorkOrderStatus.inProgress) ...[
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => open(WorkReportScreen(order: value)),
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
  const _Details({required this.order, required this.queue, required this.actions, required this.onOpenSync});

  final WorkOrder order;
  final List<QueueEntry> queue;
  final List<Widget> actions;
  final VoidCallback onOpenSync;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final overdue = order.isOverdue(DateTime.now());
    final rejected = queue.any((e) => e.isConflict);

    Widget section(String title, List<Widget> children) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: text.titleSmall?.copyWith(color: scheme.primary)),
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
        if (queue.isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            color: rejected ? scheme.errorContainer : null,
            child: ListTile(
              leading: Icon(rejected ? Icons.sync_problem : Icons.cloud_upload_outlined),
              title: Text(
                rejected
                    ? 'The server rejected a change. Open sync to decide what to do.'
                    : '${queue.length} change(s) not sent to the server yet',
              ),
              onTap: onOpenSync,
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (actions.isNotEmpty) ...[
          Wrap(spacing: 8, runSpacing: 8, children: actions),
          const SizedBox(height: 20),
        ],
        section('Problem', [Text(order.problemDescription), Text(order.faultCategory, style: text.bodySmall)]),
        section('Equipment', [
          Text(order.equipmentName),
          Text('S/N ${order.equipmentSerial}', style: text.bodySmall),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => EquipmentScreen(equipmentId: order.equipmentId)),
              ),
              icon: const Icon(Icons.history),
              label: const Text('Equipment history'),
            ),
          ),
        ]),
        section('Location', [Text(order.clientName), Text(order.locationName), Text(order.locationAddress)]),
        section('Due', [
          Text(
            order.dueAt == null ? 'No due date' : formatDateTime(order.dueAt!),
            style: overdue ? TextStyle(color: scheme.error) : null,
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
        if (order.photos.isNotEmpty) section('Photos', [PhotoStrip(photos: order.photos)]),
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
