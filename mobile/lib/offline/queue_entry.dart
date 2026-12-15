import 'dart:convert';

/// One technician action waiting to be sent to the server.
///
/// The id is also the Idempotency-Key, so sending the same entry again never repeats the operation.
class QueueEntry {
  const QueueEntry({
    required this.id,
    required this.workOrderId,
    required this.type,
    required this.payload,
    required this.baseVersion,
    required this.createdAt,
    this.state = pending,
    this.errorCode,
    this.errorMessage,
    this.serverState,
  });

  static const pending = 'PENDING';
  static const conflict = 'CONFLICT';

  static const status = 'status';
  static const diagnostics = 'diagnostics';
  static const setPart = 'set_part';
  static const removePart = 'remove_part';
  static const complete = 'complete';
  static const comment = 'comment';
  static const photo = 'photo';

  final String id;
  final String workOrderId;
  final String type;
  final Map<String, dynamic> payload;

  /// The work order version this action was made on. Null for comments, which need no version.
  final int? baseVersion;
  final DateTime createdAt;
  final String state;
  final String? errorCode;
  final String? errorMessage;

  /// The work order as the server had it when the action was rejected.
  final Map<String, dynamic>? serverState;

  bool get isConflict => state == conflict;

  /// Comments and photos are only added, so the server does not bump the version for them.
  bool get changesVersion => type != comment && type != photo;

  QueueEntry copyWith({
    int? baseVersion,
    String? state,
    String? errorCode,
    String? errorMessage,
    Map<String, dynamic>? serverState,
    bool clearError = false,
  }) {
    return QueueEntry(
      id: id,
      workOrderId: workOrderId,
      type: type,
      payload: payload,
      baseVersion: baseVersion ?? this.baseVersion,
      createdAt: createdAt,
      state: state ?? this.state,
      errorCode: clearError ? null : errorCode ?? this.errorCode,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      serverState: clearError ? null : serverState ?? this.serverState,
    );
  }

  Map<String, Object?> toRow() {
    return {
      'id': id,
      'work_order_id': workOrderId,
      'type': type,
      'payload': jsonEncode(payload),
      'base_version': baseVersion,
      'created_at': createdAt.toUtc().toIso8601String(),
      'state': state,
      'error_code': errorCode,
      'error_message': errorMessage,
      'server_state': serverState == null ? null : jsonEncode(serverState),
    };
  }

  factory QueueEntry.fromRow(Map<String, Object?> row) {
    final server = row['server_state'] as String?;
    return QueueEntry(
      id: row['id'] as String,
      workOrderId: row['work_order_id'] as String,
      type: row['type'] as String,
      payload: jsonDecode(row['payload'] as String) as Map<String, dynamic>,
      baseVersion: row['base_version'] as int?,
      createdAt: DateTime.parse(row['created_at'] as String),
      state: row['state'] as String,
      errorCode: row['error_code'] as String?,
      errorMessage: row['error_message'] as String?,
      serverState: server == null ? null : jsonDecode(server) as Map<String, dynamic>,
    );
  }

  /// Short description for the sync status screen.
  String get label {
    return switch (type) {
      status => 'Status: ${payload['action']}',
      diagnostics => 'Diagnostics',
      setPart => 'Part ${(payload['sparePart'] as Map<String, dynamic>)['sku']}: ${payload['quantity']}',
      removePart => 'Remove part ${payload['sku'] ?? ''}',
      complete => 'Complete',
      comment => 'Comment',
      photo => 'Photo',
      _ => type,
    };
  }
}
