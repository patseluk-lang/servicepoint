import '../../models/work_order.dart';

class DashboardStats {
  const DashboardStats({
    required this.newOrders,
    required this.inWork,
    required this.overdue,
    required this.completedToday,
  });

  /// New: assigned but not accepted yet. In work: accepted, in progress or waiting for parts.
  factory DashboardStats.from(List<WorkOrder> orders, DateTime now) {
    bool isToday(DateTime? d) {
      if (d == null) return false;
      final local = d.toLocal();
      return local.year == now.year && local.month == now.month && local.day == now.day;
    }

    return DashboardStats(
      newOrders: orders.where((o) => o.status == WorkOrderStatus.assigned).length,
      inWork: orders.where((o) => WorkOrderStatus.inWork.contains(o.status)).length,
      overdue: orders.where((o) => o.isOverdue(now)).length,
      completedToday: orders.where((o) => o.status == WorkOrderStatus.completed && isToday(o.completedAt)).length,
    );
  }

  final int newOrders;
  final int inWork;
  final int overdue;
  final int completedToday;
}
