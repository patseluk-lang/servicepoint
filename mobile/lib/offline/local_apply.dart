import 'dart:convert';

import 'queue_entry.dart';

const _statusAfter = {
  'accept': 'ACCEPTED',
  'start': 'IN_PROGRESS',
  'wait-parts': 'WAITING_FOR_PARTS',
  'resume': 'IN_PROGRESS',
};

/// What the technician sees: the last server copy with the not yet sent actions applied on top.
Map<String, dynamic> applyEntries(Map<String, dynamic> serverOrder, Iterable<QueueEntry> entries) {
  var order = jsonDecode(jsonEncode(serverOrder)) as Map<String, dynamic>;
  for (final entry in entries) {
    order = applyEntry(order, entry);
  }
  return order;
}

/// Applies one action to a copy of the work order the same way the server would.
/// Each action except a comment raises the version by one, as on the server.
Map<String, dynamic> applyEntry(Map<String, dynamic> order, QueueEntry entry) {
  final result = Map<String, dynamic>.of(order);
  final payload = entry.payload;
  final parts = [for (final p in (order['parts'] as List<dynamic>? ?? const [])) Map<String, dynamic>.of(p as Map<String, dynamic>)];

  switch (entry.type) {
    case QueueEntry.status:
      result['status'] = _statusAfter[payload['action']] ?? order['status'];
    case QueueEntry.diagnostics:
      result['diagnosticsText'] = payload['text'];
    case QueueEntry.setPart:
      final part = Map<String, dynamic>.of(payload['sparePart'] as Map<String, dynamic>);
      final quantity = (payload['quantity'] as num).toDouble();
      final onHand = (part['quantityOnHand'] as num).toDouble();
      final line = {
        'id': 'local-${entry.id}',
        'quantity': quantity,
        'writtenOff': false,
        'enoughStock': onHand >= quantity,
        'sparePart': part,
      };
      final index = parts.indexWhere((l) => (l['sparePart'] as Map<String, dynamic>)['id'] == part['id']);
      if (index >= 0) {
        parts[index] = {...parts[index], 'quantity': quantity, 'enoughStock': onHand >= quantity};
      } else {
        parts.add(line);
      }
      result['parts'] = parts;
    case QueueEntry.removePart:
      parts.removeWhere(
        (l) => l['id'] == payload['lineId'] || (l['sparePart'] as Map<String, dynamic>)['id'] == payload['sparePartId'],
      );
      result['parts'] = parts;
    case QueueEntry.complete:
      result['status'] = 'COMPLETED';
      result['workPerformed'] = payload['workPerformed'];
      result['laborMinutes'] = payload['laborMinutes'];
      result['completedAt'] = entry.createdAt.toUtc().toIso8601String();
      result['parts'] = [for (final l in parts) {...l, 'writtenOff': true}];
    case QueueEntry.comment:
      final comments = [...(order['comments'] as List<dynamic>? ?? const [])];
      comments.add({
        'id': 'local-${entry.id}',
        'text': payload['text'],
        'createdAt': entry.createdAt.toUtc().toIso8601String(),
        'user': {'id': '', 'fullName': payload['author'] ?? 'Me'},
      });
      result['comments'] = comments;
    case QueueEntry.photo:
      final attachments = [...(order['attachments'] as List<dynamic>? ?? const [])];
      attachments.add({
        'id': 'local-${entry.id}',
        'localPath': payload['path'],
        'createdAt': entry.createdAt.toUtc().toIso8601String(),
        'user': {'id': '', 'fullName': payload['author'] ?? 'Me'},
      });
      result['attachments'] = attachments;
  }

  if (entry.changesVersion) {
    result['version'] = (order['version'] as int) + 1;
  }
  return result;
}
