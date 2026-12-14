import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_exception.dart';
import '../../models/work_order.dart';
import 'widgets.dart';
import 'work_order_details_screen.dart';
import 'work_orders_repository.dart';

enum WorkOrderFilter {
  active('Active'),
  newOrders('New'),
  inWork('In work'),
  overdue('Overdue'),
  completed('Completed');

  const WorkOrderFilter(this.label);

  final String label;

  bool matches(WorkOrder order, DateTime now) {
    return switch (this) {
      WorkOrderFilter.active => !order.isClosed,
      WorkOrderFilter.newOrders => order.status == WorkOrderStatus.assigned,
      WorkOrderFilter.inWork => WorkOrderStatus.inWork.contains(order.status),
      WorkOrderFilter.overdue => order.isOverdue(now),
      WorkOrderFilter.completed => order.status == WorkOrderStatus.completed,
    };
  }
}

class WorkOrdersScreen extends ConsumerStatefulWidget {
  const WorkOrdersScreen({super.key, this.initialFilter = WorkOrderFilter.active});

  final WorkOrderFilter initialFilter;

  @override
  ConsumerState<WorkOrdersScreen> createState() => _WorkOrdersScreenState();
}

class _WorkOrdersScreenState extends ConsumerState<WorkOrdersScreen> {
  late WorkOrderFilter _filter = widget.initialFilter;

  @override
  Widget build(BuildContext context) {
    final orders = ref.watch(myWorkOrdersProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('My work orders')),
      body: Column(
        children: [
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                for (final f in WorkOrderFilter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(f.label),
                      selected: f == _filter,
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: switch (orders) {
              AsyncData(:final value) => _OrderList(
                  orders: value.where((o) => _filter.matches(o, DateTime.now())).toList(),
                  onRefresh: () => ref.refresh(myWorkOrdersProvider.future),
                ),
              AsyncError(:final error) => LoadError(
                  message: error is ApiException ? error.message : 'Could not load work orders.',
                  onRetry: () => ref.invalidate(myWorkOrdersProvider),
                ),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ),
        ],
      ),
    );
  }
}

class _OrderList extends StatelessWidget {
  const _OrderList({required this.orders, required this.onRefresh});

  final List<WorkOrder> orders;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: orders.isEmpty
          ? ListView(children: const [Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No work orders')))])
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: orders.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final order = orders[i];
                final overdue = order.isOverdue(now);
                return Card(
                  child: ListTile(
                    title: Text('${order.number}  ${order.equipmentName}'),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(order.locationName),
                        Text(
                          order.dueAt == null ? 'No due date' : 'Due ${formatDateTime(order.dueAt!)}',
                          style: overdue ? TextStyle(color: Theme.of(context).colorScheme.error) : null,
                        ),
                        const SizedBox(height: 4),
                        StatusText(order.status),
                      ],
                    ),
                    trailing: PriorityBadge(order.priority),
                    isThreeLine: true,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => WorkOrderDetailsScreen(workOrderId: order.id)),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
