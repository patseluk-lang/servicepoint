/// One unit of equipment with its repair history, as GET /equipment/:id/history returns it.
class EquipmentHistory {
  const EquipmentHistory({
    required this.equipment,
    required this.activeWorkOrders,
    required this.completedWorkOrders,
    required this.installedParts,
  });

  factory EquipmentHistory.fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>> list(String key) => (json[key] as List<dynamic>).cast<Map<String, dynamic>>();
    return EquipmentHistory(
      equipment: Equipment.fromJson(json['equipment'] as Map<String, dynamic>),
      activeWorkOrders: [for (final w in list('activeWorkOrders')) RepairRecord.fromJson(w)],
      completedWorkOrders: [for (final w in list('completedWorkOrders')) RepairRecord.fromJson(w)],
      installedParts: [for (final p in list('installedParts')) InstalledPart.fromJson(p)],
    );
  }

  final Equipment equipment;
  final List<RepairRecord> activeWorkOrders;
  final List<RepairRecord> completedWorkOrders;
  final List<InstalledPart> installedParts;
}

class Equipment {
  const Equipment({
    required this.id,
    required this.name,
    required this.type,
    required this.manufacturer,
    required this.model,
    required this.serialNumber,
    required this.warrantyStatus,
    required this.clientName,
    required this.locationName,
    required this.locationAddress,
    this.commissionedAt,
    this.warrantyUntil,
  });

  factory Equipment.fromJson(Map<String, dynamic> json) {
    final location = json['location'] as Map<String, dynamic>;
    return Equipment(
      id: json['id'] as String,
      name: json['name'] as String,
      type: json['type'] as String,
      manufacturer: json['manufacturer'] as String?,
      model: json['model'] as String?,
      serialNumber: json['serialNumber'] as String,
      warrantyStatus: json['warrantyStatus'] as String,
      commissionedAt: json['commissionedAt'] as String?,
      warrantyUntil: json['warrantyUntil'] as String?,
      clientName: (location['client'] as Map<String, dynamic>)['name'] as String,
      locationName: location['name'] as String,
      locationAddress: location['address'] as String,
    );
  }

  final String id;
  final String name;
  final String type;
  final String? manufacturer;
  final String? model;
  final String serialNumber;

  /// ACTIVE, EXPIRED or UNKNOWN, worked out by the server from warrantyUntil.
  final String warrantyStatus;

  /// Calendar dates as the server sends them, for example 2025-03-01.
  final String? commissionedAt;
  final String? warrantyUntil;
  final String clientName;
  final String locationName;
  final String locationAddress;
}

class RepairRecord {
  const RepairRecord({
    required this.id,
    required this.number,
    required this.status,
    required this.problemDescription,
    required this.createdAt,
    this.workPerformed,
    this.completedAt,
    this.technicianName,
  });

  factory RepairRecord.fromJson(Map<String, dynamic> json) {
    final technician = json['technician'] as Map<String, dynamic>?;
    final completed = json['completedAt'] as String?;
    return RepairRecord(
      id: json['id'] as String,
      number: json['number'] as String,
      status: json['status'] as String,
      problemDescription: json['problemDescription'] as String,
      workPerformed: json['workPerformed'] as String?,
      createdAt: DateTime.parse(json['createdAt'] as String),
      completedAt: completed == null ? null : DateTime.parse(completed),
      technicianName: technician?['fullName'] as String?,
    );
  }

  final String id;
  final String number;
  final String status;
  final String problemDescription;
  final String? workPerformed;
  final DateTime createdAt;
  final DateTime? completedAt;
  final String? technicianName;
}

class InstalledPart {
  const InstalledPart({
    required this.name,
    required this.sku,
    required this.unit,
    required this.quantity,
    required this.workOrderNumber,
  });

  factory InstalledPart.fromJson(Map<String, dynamic> json) {
    final part = json['sparePart'] as Map<String, dynamic>;
    return InstalledPart(
      name: part['name'] as String,
      sku: part['sku'] as String,
      unit: part['unit'] as String,
      quantity: (json['quantity'] as num).toDouble(),
      workOrderNumber: (json['workOrder'] as Map<String, dynamic>)['number'] as String,
    );
  }

  final String name;
  final String sku;
  final String unit;
  final double quantity;
  final String workOrderNumber;
}

final _qrPattern = RegExp(r'^servicepoint:equipment:([0-9a-fA-F-]{36})$');

/// The equipment id from a ServicePoint QR code, or null for any other code.
String? equipmentIdFromQr(String? raw) {
  if (raw == null) {
    return null;
  }
  return _qrPattern.firstMatch(raw.trim())?.group(1)?.toLowerCase();
}
