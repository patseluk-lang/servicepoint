import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/api_exception.dart';
import '../../models/equipment.dart';
import '../../offline/local_store.dart';
import '../../providers.dart';

/// Equipment history, together with when it was loaded and whether it came from the phone.
class LoadedHistory {
  const LoadedHistory(this.history, {required this.loadedAt, required this.fromPhone});

  final EquipmentHistory history;
  final DateTime loadedAt;
  final bool fromPhone;
}

/// Loads equipment history from the server and keeps the last copy on the phone,
/// so a technician who has opened it once can see it again without a connection.
class EquipmentRepository {
  EquipmentRepository(this._api, this._store, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final ApiClient _api;
  final LocalStore _store;
  final DateTime Function() _clock;

  static String _key(String id) => 'equipment:$id';

  Future<LoadedHistory> history(String equipmentId) async {
    try {
      final json = await _api.get('/equipment/$equipmentId/history') as Map<String, dynamic>;
      final now = _clock();
      await _store.setMeta(_key(equipmentId), jsonEncode({'loadedAt': now.toUtc().toIso8601String(), 'data': json}));
      return LoadedHistory(EquipmentHistory.fromJson(json), loadedAt: now, fromPhone: false);
    } on ApiException catch (e) {
      final cached = await _store.meta(_key(equipmentId));
      if ((e.isNetworkError || e.statusCode >= 500) && cached != null) {
        final saved = jsonDecode(cached) as Map<String, dynamic>;
        return LoadedHistory(
          EquipmentHistory.fromJson(saved['data'] as Map<String, dynamic>),
          loadedAt: DateTime.parse(saved['loadedAt'] as String),
          fromPhone: true,
        );
      }
      rethrow;
    }
  }
}

final equipmentRepositoryProvider = Provider<EquipmentRepository>((ref) {
  return EquipmentRepository(ref.watch(apiClientProvider), ref.watch(localStoreProvider));
});

final equipmentHistoryProvider = FutureProvider.autoDispose.family<LoadedHistory, String>((ref, id) {
  return ref.watch(equipmentRepositoryProvider).history(id);
});
