import 'dart:io';

import 'package:path/path.dart' as paths;

import '../core/api_client.dart';
import '../core/api_exception.dart';
import '../core/error_text.dart';
import 'local_store.dart';
import 'photo_store.dart';
import 'queue_entry.dart';

class SyncResult {
  const SyncResult({this.sent = 0, this.newConflicts = 0, this.offline = false, this.sessionExpired = false});

  final int sent;
  final int newConflicts;

  /// The server could not be reached; the queue stays as it is and is sent next time.
  final bool offline;
  final bool sessionExpired;
}

/// Sends the offline queue to the server, then downloads the current work orders and catalogue.
///
/// Rules:
/// - entries go out one by one in the order they were made, each with its own Idempotency-Key;
/// - a network error or a server error stops the run and leaves the entry for the next attempt;
/// - an entry the server rejects becomes a conflict, and the later entries of the same work order wait;
/// - a work order with entries in the queue is never overwritten by the download.
class SyncEngine {
  SyncEngine({required this.api, required this.store, this.photos, DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final ApiClient api;
  final LocalStore store;

  /// Where sent photos are kept for viewing. Without it a sent photo file is left where it was.
  final PhotoStore? photos;
  final DateTime Function() _clock;

  Future<SyncResult> run() async {
    var sent = 0;
    var conflicts = 0;

    final entries = await store.queue();
    final blocked = {for (final e in entries) if (e.isConflict) e.workOrderId};

    for (final entry in entries) {
      if (entry.isConflict || blocked.contains(entry.workOrderId)) {
        continue;
      }
      try {
        await _send(entry);
        await store.deleteEntries([entry.id]);
        sent++;
      } on ApiException catch (e) {
        if (e.code == 'SESSION_EXPIRED') {
          return SyncResult(sent: sent, newConflicts: conflicts, sessionExpired: true);
        }
        if (e.isNetworkError || e.statusCode >= 500) {
          return SyncResult(sent: sent, newConflicts: conflicts, offline: true);
        }
        await _markConflict(entry, e);
        blocked.add(entry.workOrderId);
        conflicts++;
      }
    }

    try {
      await _download();
    } on ApiException catch (e) {
      return SyncResult(
        sent: sent,
        newConflicts: conflicts,
        offline: e.isNetworkError || e.statusCode >= 500,
        sessionExpired: e.code == 'SESSION_EXPIRED',
      );
    }
    await store.setMeta('lastSyncAt', _clock().toUtc().toIso8601String());
    return SyncResult(sent: sent, newConflicts: conflicts);
  }

  Future<void> _send(QueueEntry entry) async {
    final base = '/work-orders/${entry.workOrderId}';
    final p = entry.payload;
    final version = {'version': entry.baseVersion};

    final dynamic response = switch (entry.type) {
      QueueEntry.status => await api.post('$base/${p['action']}', body: version, idempotencyKey: entry.id),
      QueueEntry.diagnostics =>
        await api.post('$base/diagnostics', body: {...version, 'text': p['text']}, idempotencyKey: entry.id),
      QueueEntry.setPart => await api.post(
          '$base/parts',
          body: {...version, 'sparePartId': p['sparePartId'], 'quantity': p['quantity']},
          idempotencyKey: entry.id,
        ),
      QueueEntry.removePart => await api.delete(
          '$base/parts/${await _serverLineId(entry)}',
          query: {'version': '${entry.baseVersion}'},
          idempotencyKey: entry.id,
        ),
      QueueEntry.complete => await api.post(
          '$base/complete',
          body: {...version, 'workPerformed': p['workPerformed'], 'laborMinutes': p['laborMinutes']},
          idempotencyKey: entry.id,
        ),
      QueueEntry.comment => await api.post('$base/comments', body: {'text': p['text']}, idempotencyKey: entry.id),
      QueueEntry.photo => await _sendPhoto(base, entry),
      _ => throw ApiException(statusCode: 400, code: 'UNKNOWN_ACTION', message: 'Unknown action ${entry.type}'),
    };

    if (entry.type == QueueEntry.comment || entry.type == QueueEntry.photo) {
      // The answer is the comment or photo itself, so fetch the work order to keep the local copy current.
      await store.saveServerOrder(await api.get(base) as Map<String, dynamic>);
    } else {
      await store.saveServerOrder(response as Map<String, dynamic>);
    }
  }

  Future<Map<String, dynamic>> _sendPhoto(String base, QueueEntry entry) async {
    final path = entry.payload['path'] as String;
    final file = File(path);
    if (!await file.exists()) {
      throw const ApiException(statusCode: 400, code: 'PHOTO_MISSING', message: 'The photo file is no longer on the phone');
    }
    final attachment = await api.postFile(
      '$base/attachments',
      UploadFile(field: 'file', bytes: await file.readAsBytes(), filename: paths.basename(path)),
      idempotencyKey: entry.id,
    ) as Map<String, dynamic>;
    await photos?.adopt(path, attachment['id'] as String);
    return attachment;
  }

  // A part added offline has only a local line id. By the time its removal is sent, the
  // server has created the line, and it is found in the server copy by the spare part.
  Future<String> _serverLineId(QueueEntry entry) async {
    final lineId = entry.payload['lineId'] as String;
    if (!lineId.startsWith('local-')) {
      return lineId;
    }
    final order = await store.serverOrder(entry.workOrderId);
    for (final line in (order?['parts'] as List<dynamic>? ?? const [])) {
      final map = line as Map<String, dynamic>;
      if ((map['sparePart'] as Map<String, dynamic>)['id'] == entry.payload['sparePartId']) {
        return map['id'] as String;
      }
    }
    throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'The part line is no longer in the work order');
  }

  Future<void> _markConflict(QueueEntry entry, ApiException e) async {
    var current = e.details['current'] as Map<String, dynamic>?;
    if (current == null) {
      try {
        current = await api.get('/work-orders/${entry.workOrderId}') as Map<String, dynamic>;
      } on ApiException {
        current = null;
      }
    }
    if (current != null) {
      await store.saveServerOrder(current);
    }
    await store.updateEntry(
      entry.copyWith(
        state: QueueEntry.conflict,
        errorCode: e.code,
        errorMessage: describeActionError(e),
        serverState: current,
      ),
    );
  }

  Future<void> _download() async {
    final list = await api.get('/work-orders', query: {'pageSize': '100', 'sort': 'updatedAt', 'order': 'desc'});
    final items = ((list as Map<String, dynamic>)['items'] as List<dynamic>).cast<Map<String, dynamic>>();
    final queued = {for (final e in await store.queue()) e.workOrderId};
    final assigned = <String>{};

    for (final item in items) {
      final id = item['id'] as String;
      assigned.add(id);
      if (queued.contains(id)) {
        continue;
      }
      final local = await store.serverOrder(id);
      if (local == null || local['updatedAt'] != item['updatedAt'] || local['parts'] == null) {
        await store.saveServerOrder(await api.get('/work-orders/$id') as Map<String, dynamic>);
      }
    }

    // Work orders taken away from this technician disappear, unless they still have unsent actions.
    for (final local in await store.serverOrders()) {
      final id = local['id'] as String;
      if (!assigned.contains(id) && !queued.contains(id)) {
        await store.deleteServerOrder(id);
      }
    }

    final catalogue = await api.get('/inventory', query: {'pageSize': '100'});
    await store.replaceParts(((catalogue as Map<String, dynamic>)['items'] as List<dynamic>).cast<Map<String, dynamic>>());
  }

  /// The technician drops the rejected action and everything after it for this work order.
  static Future<void> discard(LocalStore store, String workOrderId) async {
    final entries = (await store.queue()).where((e) => e.workOrderId == workOrderId).toList();
    await store.deleteEntries(entries.map((e) => e.id));
  }

  /// The technician sends the same actions again on top of the version now on the server.
  static Future<void> reapply(LocalStore store, String workOrderId) async {
    final entries = (await store.queue()).where((e) => e.workOrderId == workOrderId).toList();
    final server = await store.serverOrder(workOrderId);
    if (server == null) {
      return;
    }
    var version = server['version'] as int;
    for (final entry in entries) {
      await store.updateEntry(
        entry.copyWith(
          state: QueueEntry.pending,
          baseVersion: entry.changesVersion ? version : null,
          clearError: true,
        ),
      );
      if (entry.changesVersion) {
        version++;
      }
    }
  }
}
