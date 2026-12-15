import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_exception.dart';
import '../../models/equipment.dart';
import '../../models/spare_part.dart';
import '../../models/work_order.dart';
import '../work_orders/widgets.dart';
import '../work_orders/work_order_details_screen.dart';
import '../work_orders/work_orders_repository.dart';
import 'equipment_repository.dart';

String warrantyText(Equipment e) {
  return switch (e.warrantyStatus) {
    'ACTIVE' => 'Under warranty until ${formatDate(e.warrantyUntil!)}',
    'EXPIRED' => 'Warranty expired on ${formatDate(e.warrantyUntil!)}',
    _ => 'Warranty unknown',
  };
}

/// 2025-03-01 becomes 01.03.2025, the same order as the other dates in the app.
String formatDate(String isoDate) {
  final parts = isoDate.split('-');
  return parts.length == 3 ? '${parts[2]}.${parts[1]}.${parts[0]}' : isoDate;
}

class EquipmentScreen extends ConsumerWidget {
  const EquipmentScreen({super.key, required this.equipmentId});

  final String equipmentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(equipmentHistoryProvider(equipmentId));

    return Scaffold(
      appBar: AppBar(title: Text(async.value?.history.equipment.name ?? 'Equipment')),
      body: switch (async) {
        AsyncData(:final value) => RefreshIndicator(
            onRefresh: () => ref.refresh(equipmentHistoryProvider(equipmentId).future),
            child: _History(loaded: value),
          ),
        AsyncError(:final error) => LoadError(
            message: switch (error) {
              ApiException(isNetworkError: true) =>
                'No connection to the server, and this equipment has not been opened on the phone before.',
              ApiException(code: 'NOT_FOUND') => 'This equipment is not in ServicePoint.',
              ApiException(:final message) => message,
              _ => 'Could not load the equipment.',
            },
            onRetry: () => ref.invalidate(equipmentHistoryProvider(equipmentId)),
          ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _History extends ConsumerWidget {
  const _History({required this.loaded});

  final LoadedHistory loaded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = loaded.history;
    final e = history.equipment;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final myOrders = {for (final o in ref.watch(myWorkOrdersProvider).value ?? const <WorkOrder>[]) o.id};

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

    Widget repair(RepairRecord r) {
      // Only work orders assigned to this technician are on the phone and can be opened.
      final canOpen = myOrders.contains(r.id);
      final date = r.completedAt ?? r.createdAt;
      return Card(
        child: ListTile(
          title: Text('${r.number}  ${WorkOrderStatus.label(r.status)}'),
          subtitle: Text(
            [
              formatDateTime(date),
              r.workPerformed ?? r.problemDescription,
              if (r.technicianName != null) r.technicianName!,
            ].join('\n'),
          ),
          isThreeLine: true,
          trailing: canOpen ? const Icon(Icons.chevron_right) : null,
          onTap: canOpen
              ? () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => WorkOrderDetailsScreen(workOrderId: r.id)),
                  )
              : null,
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (loaded.fromPhone)
          Card(
            child: ListTile(
              leading: const Icon(Icons.cloud_off),
              title: Text('Offline. Saved on the phone ${formatDateTime(loaded.loadedAt)}'),
            ),
          ),
        section('Equipment', [
          Text(e.name, style: text.titleLarge),
          Text([e.manufacturer, e.model].whereType<String>().join(' ')),
          Text('S/N ${e.serialNumber}', style: text.bodySmall),
          if (e.commissionedAt != null) Text('In service since ${formatDate(e.commissionedAt!)}', style: text.bodySmall),
        ]),
        section('Warranty', [
          Text(warrantyText(e), style: e.warrantyStatus == 'EXPIRED' ? TextStyle(color: scheme.error) : null),
        ]),
        section('Location', [Text(e.clientName), Text(e.locationName), Text(e.locationAddress)]),
        section('Open work orders', [
          if (history.activeWorkOrders.isEmpty) const Text('None'),
          for (final r in history.activeWorkOrders) repair(r),
        ]),
        section('Repair history', [
          if (history.completedWorkOrders.isEmpty) const Text('No completed repairs yet'),
          for (final r in history.completedWorkOrders) repair(r),
        ]),
        section('Installed parts', [
          if (history.installedParts.isEmpty) const Text('None'),
          for (final p in history.installedParts)
            Text('${p.name} (${p.sku}): ${formatQuantity(p.quantity)} ${p.unit}, ${p.workOrderNumber}'),
        ]),
      ],
    );
  }
}
