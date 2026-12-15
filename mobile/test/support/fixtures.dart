Map<String, dynamic> orderJson({
  String id = 'wo-1',
  String status = 'IN_PROGRESS',
  int version = 3,
  String updatedAt = '2026-12-14T09:00:00.000Z',
  List<Map<String, dynamic>> parts = const [],
}) {
  return {
    'id': id,
    'number': 'WO-${id.toUpperCase()}',
    'status': status,
    'priority': 'HIGH',
    'faultCategory': 'REFRIGERATION',
    'problemDescription': 'Cooler does not hold temperature',
    'dueAt': null,
    'version': version,
    'diagnosticsText': null,
    'workPerformed': null,
    'laborMinutes': null,
    'completedAt': null,
    'createdAt': '2026-12-14T08:00:00.000Z',
    'updatedAt': updatedAt,
    'client': {'id': 'c-1', 'name': 'Fresh Market'},
    'location': {'id': 'l-1', 'name': 'Fresh Market Podil', 'address': 'Kyiv, Sahaidachnoho St 20'},
    'equipment': {'id': 'e-1', 'name': 'Walk-in cooler', 'type': 'REFRIGERATION_UNIT', 'serialNumber': 'SP-0001'},
    'technician': {'id': 't-1', 'fullName': 'Taras Technician'},
    'comments': <Map<String, dynamic>>[],
    'parts': List.of(parts),
  };
}

Map<String, dynamic> sparePartJson({String id = 'sp-1', String sku = 'GHG-085', num onHand = 12}) {
  return {'id': id, 'name': 'Door gasket', 'sku': sku, 'unit': 'PCS', 'quantityOnHand': onHand, 'isLow': false};
}

Map<String, dynamic> partLineJson({String id = 'pl-1', String sparePartId = 'sp-1', num quantity = 1}) {
  return {
    'id': id,
    'quantity': quantity,
    'writtenOff': false,
    'enoughStock': true,
    'sparePart': sparePartJson(id: sparePartId),
  };
}
