import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../models/spare_part.dart';
import '../../models/work_order.dart';
import '../../providers.dart';

class WorkOrdersRepository {
  const WorkOrdersRepository(this._api);

  final ApiClient _api;

  /// The server returns only the work orders assigned to the signed-in technician.
  Future<List<WorkOrder>> fetchMine() async {
    final json = await _api.get('/work-orders', query: {'pageSize': '100', 'sort': 'updatedAt', 'order': 'desc'});
    final items = (json as Map<String, dynamic>)['items'] as List<dynamic>;
    return [for (final item in items) WorkOrder.fromJson(item as Map<String, dynamic>)];
  }

  Future<WorkOrder> fetch(String id) async {
    final json = await _api.get('/work-orders/$id');
    return WorkOrder.fromJson(json as Map<String, dynamic>);
  }

  /// accept, start, wait-parts or resume. Sends the version the technician is looking at.
  Future<WorkOrder> changeStatus(WorkOrder order, String action) {
    return _change(order, action, const {});
  }

  Future<WorkOrder> recordDiagnostics(WorkOrder order, String text) {
    return _change(order, 'diagnostics', {'text': text});
  }

  /// Adding a part that is already in the work order replaces its quantity.
  Future<WorkOrder> setPart(WorkOrder order, String sparePartId, double quantity) {
    return _change(order, 'parts', {'sparePartId': sparePartId, 'quantity': quantity});
  }

  Future<WorkOrder> removePart(WorkOrder order, String lineId) async {
    final json = await _api.delete('/work-orders/${order.id}/parts/$lineId', query: {'version': '${order.version}'});
    return WorkOrder.fromJson(json as Map<String, dynamic>);
  }

  Future<WorkOrder> complete(WorkOrder order, {required String workPerformed, required int laborMinutes}) {
    return _change(order, 'complete', {'workPerformed': workPerformed, 'laborMinutes': laborMinutes});
  }

  /// Comments are only added, so they need no version.
  Future<void> addComment(WorkOrder order, String text) async {
    await _api.post('/work-orders/${order.id}/comments', body: {'text': text}, idempotent: true);
  }

  Future<List<SparePart>> searchParts(String search) async {
    final query = {'pageSize': '100', if (search.trim().isNotEmpty) 'search': search.trim()};
    final json = await _api.get('/inventory', query: query);
    final items = (json as Map<String, dynamic>)['items'] as List<dynamic>;
    return [for (final item in items) SparePart.fromJson(item as Map<String, dynamic>)];
  }

  Future<WorkOrder> _change(WorkOrder order, String action, Map<String, Object> body) async {
    final json = await _api.post(
      '/work-orders/${order.id}/$action',
      body: {'version': order.version, ...body},
      idempotent: true,
    );
    return WorkOrder.fromJson(json as Map<String, dynamic>);
  }
}

final workOrdersRepositoryProvider = Provider<WorkOrdersRepository>((ref) {
  return WorkOrdersRepository(ref.watch(apiClientProvider));
});

final myWorkOrdersProvider = FutureProvider.autoDispose<List<WorkOrder>>((ref) {
  return ref.watch(workOrdersRepositoryProvider).fetchMine();
});

final workOrderProvider = FutureProvider.autoDispose.family<WorkOrder, String>((ref, id) {
  return ref.watch(workOrdersRepositoryProvider).fetch(id);
});
