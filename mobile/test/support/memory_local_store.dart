import 'package:servicepoint/offline/local_store.dart';
import 'package:servicepoint/offline/queue_entry.dart';

/// LocalStore kept in memory, so offline logic can be tested without a device database.
class MemoryLocalStore implements LocalStore {
  final orders = <String, Map<String, dynamic>>{};
  final entries = <QueueEntry>[];
  var catalogue = <Map<String, dynamic>>[];
  final values = <String, String>{};

  @override
  Future<List<Map<String, dynamic>>> serverOrders() async => orders.values.toList();

  @override
  Future<Map<String, dynamic>?> serverOrder(String id) async => orders[id];

  @override
  Future<void> saveServerOrder(Map<String, dynamic> order) async => orders[order['id'] as String] = order;

  @override
  Future<void> deleteServerOrder(String id) async => orders.remove(id);

  @override
  Future<List<QueueEntry>> queue() async => List.of(entries);

  @override
  Future<void> addEntry(QueueEntry entry) async => entries.add(entry);

  @override
  Future<void> updateEntry(QueueEntry entry) async {
    final index = entries.indexWhere((e) => e.id == entry.id);
    entries[index] = entry;
  }

  @override
  Future<void> deleteEntries(Iterable<String> ids) async {
    final remove = ids.toSet();
    entries.removeWhere((e) => remove.contains(e.id));
  }

  @override
  Future<List<Map<String, dynamic>>> parts() async => List.of(catalogue);

  @override
  Future<void> replaceParts(List<Map<String, dynamic>> parts) async => catalogue = List.of(parts);

  @override
  Future<String?> meta(String key) async => values[key];

  @override
  Future<void> setMeta(String key, String? value) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<void> clearAll() async {
    orders.clear();
    entries.clear();
    catalogue = [];
    values.clear();
  }
}
