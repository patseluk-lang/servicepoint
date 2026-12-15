import 'queue_entry.dart';

/// What the app keeps on the phone: the last server copy of each work order, the queue of
/// actions not yet sent, the spare parts catalogue and a few settings.
abstract interface class LocalStore {
  Future<List<Map<String, dynamic>>> serverOrders();
  Future<Map<String, dynamic>?> serverOrder(String id);
  Future<void> saveServerOrder(Map<String, dynamic> order);
  Future<void> deleteServerOrder(String id);

  /// Entries in the order they were created.
  Future<List<QueueEntry>> queue();
  Future<void> addEntry(QueueEntry entry);
  Future<void> updateEntry(QueueEntry entry);
  Future<void> deleteEntries(Iterable<String> ids);

  Future<List<Map<String, dynamic>>> parts();
  Future<void> replaceParts(List<Map<String, dynamic>> parts);

  Future<String?> meta(String key);
  Future<void> setMeta(String key, String? value);

  Future<void> clearAll();
}
