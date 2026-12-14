import 'package:flutter_test/flutter_test.dart';
import 'package:servicepoint/features/work_orders/dashboard_stats.dart';
import 'package:servicepoint/models/work_order.dart';

Map<String, dynamic> orderJson({
  String id = 'wo-1',
  String status = 'ASSIGNED',
  String? dueAt,
  String? completedAt,
}) {
  return {
    'id': id,
    'number': 'WO-000001',
    'status': status,
    'priority': 'HIGH',
    'faultCategory': 'REFRIGERATION',
    'problemDescription': 'Cooler does not hold temperature',
    'dueAt': dueAt,
    'version': 3,
    'diagnosticsText': null,
    'workPerformed': null,
    'laborMinutes': null,
    'completedAt': completedAt,
    'createdAt': '2026-12-14T08:00:00.000Z',
    'updatedAt': '2026-12-14T09:00:00.000Z',
    'client': {'id': 'c-1', 'name': 'Fresh Market'},
    'location': {'id': 'l-1', 'name': 'Fresh Market Podil', 'address': 'Kyiv, Sahaidachnoho St 20'},
    'equipment': {'id': 'e-1', 'name': 'Walk-in cooler', 'type': 'REFRIGERATION_UNIT', 'serialNumber': 'SP-0001'},
    'technician': {'id': 't-1', 'fullName': 'Taras Technician'},
    'createdBy': {'id': 'd-1', 'fullName': 'Dana Dispatcher'},
  };
}

void main() {
  group('WorkOrder.fromJson', () {
    test('reads a list item without comments and parts', () {
      final order = WorkOrder.fromJson(orderJson(dueAt: '2026-12-15T10:00:00.000Z'));

      expect(order.number, 'WO-000001');
      expect(order.version, 3);
      expect(order.equipmentSerial, 'SP-0001');
      expect(order.technicianName, 'Taras Technician');
      expect(order.dueAt, DateTime.utc(2026, 12, 15, 10));
      expect(order.comments, isEmpty);
      expect(order.parts, isEmpty);
    });

    test('reads comments and part lines of a detail response', () {
      final json = orderJson()
        ..['comments'] = [
          {
            'id': 'cm-1',
            'text': 'Come after 14:00',
            'createdAt': '2026-12-14T09:30:00.000Z',
            'user': {'id': 'd-1', 'fullName': 'Dana Dispatcher'},
          },
        ]
        ..['parts'] = [
          {
            'id': 'pl-1',
            'quantity': 1.5,
            'writtenOff': false,
            'enoughStock': false,
            'sparePart': {'id': 'sp-1', 'name': 'Copper tube', 'sku': 'CU-014', 'unit': 'M', 'quantityOnHand': 1},
          },
        ];

      final order = WorkOrder.fromJson(json);

      expect(order.comments.single.author, 'Dana Dispatcher');
      expect(order.parts.single.quantity, 1.5);
      expect(order.parts.single.enoughStock, isFalse);
    });

    test('a closed work order is never overdue', () {
      final now = DateTime.utc(2026, 12, 14, 12);
      final open = WorkOrder.fromJson(orderJson(dueAt: '2026-12-14T10:00:00.000Z'));
      final done = WorkOrder.fromJson(orderJson(status: 'COMPLETED', dueAt: '2026-12-14T10:00:00.000Z'));

      expect(open.isOverdue(now), isTrue);
      expect(done.isOverdue(now), isFalse);
    });
  });

  test('DashboardStats counts new, in work, overdue and completed today', () {
    final now = DateTime(2026, 12, 14, 15);
    final todayUtc = now.toUtc().toIso8601String();
    final yesterdayUtc = now.subtract(const Duration(days: 1)).toUtc().toIso8601String();
    final orders = [
      orderJson(id: '1', status: 'ASSIGNED'),
      orderJson(id: '2', status: 'ASSIGNED', dueAt: yesterdayUtc),
      orderJson(id: '3', status: 'IN_PROGRESS'),
      orderJson(id: '4', status: 'WAITING_FOR_PARTS'),
      orderJson(id: '5', status: 'COMPLETED', completedAt: todayUtc),
      orderJson(id: '6', status: 'COMPLETED', completedAt: yesterdayUtc),
      orderJson(id: '7', status: 'CANCELLED', dueAt: yesterdayUtc),
    ].map(WorkOrder.fromJson).toList();

    final stats = DashboardStats.from(orders, now);

    expect(stats.newOrders, 2);
    expect(stats.inWork, 2);
    expect(stats.overdue, 1);
    expect(stats.completedToday, 1);
  });
}
