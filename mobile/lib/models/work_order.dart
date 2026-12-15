class WorkOrderStatus {
  static const newOrder = 'NEW';
  static const assigned = 'ASSIGNED';
  static const accepted = 'ACCEPTED';
  static const inProgress = 'IN_PROGRESS';
  static const waitingForParts = 'WAITING_FOR_PARTS';
  static const completed = 'COMPLETED';
  static const cancelled = 'CANCELLED';

  static const closed = {completed, cancelled};
  static const inWork = {accepted, inProgress, waitingForParts};

  static String label(String status) {
    return switch (status) {
      newOrder => 'New',
      assigned => 'Assigned',
      accepted => 'Accepted',
      inProgress => 'In progress',
      waitingForParts => 'Waiting for parts',
      completed => 'Completed',
      cancelled => 'Cancelled',
      _ => status,
    };
  }
}

class Comment {
  const Comment({required this.id, required this.text, required this.author, required this.createdAt});

  factory Comment.fromJson(Map<String, dynamic> json) {
    return Comment(
      id: json['id'] as String,
      text: json['text'] as String,
      author: (json['user'] as Map<String, dynamic>)['fullName'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
    );
  }

  final String id;
  final String text;
  final String author;
  final DateTime createdAt;
}

/// A photo of a work order: on the server (id), or taken on the phone and not sent yet (localPath).
class Photo {
  const Photo({required this.id, required this.createdAt, required this.author, this.localPath});

  factory Photo.fromJson(Map<String, dynamic> json) {
    return Photo(
      id: json['id'] as String,
      localPath: json['localPath'] as String?,
      createdAt: DateTime.parse(json['createdAt'] as String),
      author: (json['user'] as Map<String, dynamic>)['fullName'] as String,
    );
  }

  final String id;
  final String? localPath;
  final DateTime createdAt;
  final String author;

  bool get isSent => localPath == null;
}

class PartLine {
  const PartLine({
    required this.id,
    required this.sparePartId,
    required this.name,
    required this.sku,
    required this.unit,
    required this.quantity,
    required this.writtenOff,
    required this.enoughStock,
  });

  factory PartLine.fromJson(Map<String, dynamic> json) {
    final part = json['sparePart'] as Map<String, dynamic>;
    return PartLine(
      id: json['id'] as String,
      sparePartId: part['id'] as String,
      name: part['name'] as String,
      sku: part['sku'] as String,
      unit: part['unit'] as String,
      quantity: (json['quantity'] as num).toDouble(),
      writtenOff: json['writtenOff'] as bool,
      enoughStock: json['enoughStock'] as bool,
    );
  }

  final String id;
  final String sparePartId;
  final String name;
  final String sku;
  final String unit;
  final double quantity;
  final bool writtenOff;
  final bool enoughStock;
}

/// A work order as the API returns it. List responses leave out comments and parts.
class WorkOrder {
  const WorkOrder({
    required this.id,
    required this.number,
    required this.status,
    required this.priority,
    required this.faultCategory,
    required this.problemDescription,
    required this.version,
    required this.updatedAt,
    required this.clientName,
    required this.locationName,
    required this.locationAddress,
    required this.equipmentId,
    required this.equipmentName,
    required this.equipmentSerial,
    this.dueAt,
    this.diagnosticsText,
    this.workPerformed,
    this.laborMinutes,
    this.completedAt,
    this.technicianName,
    this.comments = const [],
    this.parts = const [],
    this.photos = const [],
  });

  factory WorkOrder.fromJson(Map<String, dynamic> json) {
    final client = json['client'] as Map<String, dynamic>;
    final location = json['location'] as Map<String, dynamic>;
    final equipment = json['equipment'] as Map<String, dynamic>;
    final technician = json['technician'] as Map<String, dynamic>?;
    DateTime? date(String key) => json[key] == null ? null : DateTime.parse(json[key] as String);

    return WorkOrder(
      id: json['id'] as String,
      number: json['number'] as String,
      status: json['status'] as String,
      priority: json['priority'] as String,
      faultCategory: json['faultCategory'] as String,
      problemDescription: json['problemDescription'] as String,
      version: json['version'] as int,
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      clientName: client['name'] as String,
      locationName: location['name'] as String,
      locationAddress: location['address'] as String,
      equipmentId: equipment['id'] as String,
      equipmentName: equipment['name'] as String,
      equipmentSerial: equipment['serialNumber'] as String,
      dueAt: date('dueAt'),
      diagnosticsText: json['diagnosticsText'] as String?,
      workPerformed: json['workPerformed'] as String?,
      laborMinutes: json['laborMinutes'] as int?,
      completedAt: date('completedAt'),
      technicianName: technician?['fullName'] as String?,
      comments: [
        for (final c in (json['comments'] as List<dynamic>? ?? const [])) Comment.fromJson(c as Map<String, dynamic>),
      ],
      parts: [
        for (final p in (json['parts'] as List<dynamic>? ?? const [])) PartLine.fromJson(p as Map<String, dynamic>),
      ],
      photos: [
        for (final a in (json['attachments'] as List<dynamic>? ?? const [])) Photo.fromJson(a as Map<String, dynamic>),
      ],
    );
  }

  final String id;
  final String number;
  final String status;
  final String priority;
  final String faultCategory;
  final String problemDescription;
  final int version;
  final DateTime updatedAt;
  final String clientName;
  final String locationName;
  final String locationAddress;
  final String equipmentId;
  final String equipmentName;
  final String equipmentSerial;
  final DateTime? dueAt;
  final String? diagnosticsText;
  final String? workPerformed;
  final int? laborMinutes;
  final DateTime? completedAt;
  final String? technicianName;
  final List<Comment> comments;
  final List<PartLine> parts;
  final List<Photo> photos;

  bool get isClosed => WorkOrderStatus.closed.contains(status);

  bool isOverdue(DateTime now) => !isClosed && dueAt != null && dueAt!.isBefore(now);
}
