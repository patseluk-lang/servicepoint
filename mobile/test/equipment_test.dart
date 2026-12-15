import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:servicepoint/core/api_client.dart';
import 'package:servicepoint/core/api_exception.dart';
import 'package:servicepoint/core/token_store.dart';
import 'package:servicepoint/features/equipment/equipment_repository.dart';
import 'package:servicepoint/features/equipment/equipment_screen.dart';
import 'package:servicepoint/models/equipment.dart';

import 'api_client_test.dart' show MemoryTokenStore;
import 'support/memory_local_store.dart';

const equipmentId = '5b1c2a3e-8f4d-4c1a-9e2b-7d6f5a4b3c21';

Map<String, dynamic> historyJson({String warrantyStatus = 'ACTIVE'}) {
  return {
    'equipment': {
      'id': equipmentId,
      'name': 'Walk-in cooler',
      'type': 'REFRIGERATION_UNIT',
      'manufacturer': 'Polair',
      'model': 'KXH-11.75',
      'serialNumber': 'SP-0001',
      'commissionedAt': '2024-05-01',
      'warrantyUntil': '2027-05-01',
      'warrantyStatus': warrantyStatus,
      'location': {
        'id': 'l-1',
        'name': 'Fresh Market Podil',
        'address': 'Kyiv, Sahaidachnoho St 20',
        'client': {'id': 'c-1', 'name': 'Fresh Market'},
      },
    },
    'activeWorkOrders': [
      {
        'id': 'wo-2',
        'number': 'WO-000002',
        'status': 'IN_PROGRESS',
        'priority': 'HIGH',
        'faultCategory': 'REFRIGERATION',
        'problemDescription': 'No cooling',
        'diagnosticsText': null,
        'workPerformed': null,
        'createdAt': '2026-12-14T08:00:00.000Z',
        'completedAt': null,
        'technician': {'id': 't-1', 'fullName': 'Taras Technician'},
      },
    ],
    'completedWorkOrders': [
      {
        'id': 'wo-1',
        'number': 'WO-000001',
        'status': 'COMPLETED',
        'priority': 'NORMAL',
        'faultCategory': 'MECHANICAL',
        'problemDescription': 'Door does not close',
        'diagnosticsText': 'Worn gasket',
        'workPerformed': 'Replaced the door gasket',
        'createdAt': '2026-11-01T08:00:00.000Z',
        'completedAt': '2026-11-01T12:00:00.000Z',
        'technician': null,
      },
    ],
    'installedParts': [
      {
        'sparePart': {'id': 'sp-1', 'name': 'Door gasket', 'sku': 'GHG-085', 'unit': 'PCS'},
        'quantity': 1,
        'workOrder': {'id': 'wo-1', 'number': 'WO-000001', 'completedAt': '2026-11-01T12:00:00.000Z'},
      },
    ],
  };
}

void main() {
  group('QR codes', () {
    test('a ServicePoint label gives the equipment id', () {
      expect(equipmentIdFromQr('servicepoint:equipment:$equipmentId'), equipmentId);
      expect(equipmentIdFromQr(' servicepoint:equipment:${equipmentId.toUpperCase()}\n'), equipmentId);
    });

    test('any other code is not taken for equipment', () {
      expect(equipmentIdFromQr(null), isNull);
      expect(equipmentIdFromQr('https://example.com'), isNull);
      expect(equipmentIdFromQr('servicepoint:equipment:123'), isNull);
      expect(equipmentIdFromQr('servicepoint:work-order:$equipmentId'), isNull);
    });
  });

  test('reads the equipment history the server returns', () {
    final history = EquipmentHistory.fromJson(historyJson());

    expect(history.equipment.clientName, 'Fresh Market');
    expect(history.activeWorkOrders.single.technicianName, 'Taras Technician');
    expect(history.completedWorkOrders.single.workPerformed, 'Replaced the door gasket');
    expect(history.installedParts.single.workOrderNumber, 'WO-000001');
    expect(warrantyText(history.equipment), 'Under warranty until 01.05.2027');
    expect(warrantyText(EquipmentHistory.fromJson(historyJson(warrantyStatus: 'EXPIRED')).equipment),
        'Warranty expired on 01.05.2027');
  });

  group('equipment on the phone', () {
    late MemoryLocalStore store;
    var online = true;

    EquipmentRepository repository() {
      final api = ApiClient(
        baseUrl: 'http://test/api',
        tokens: MemoryTokenStore(const Tokens(accessToken: 'a', refreshToken: 'r')),
        httpClient: MockClient((request) async {
          if (!online) {
            throw http.ClientException('no network');
          }
          return http.Response(jsonEncode(historyJson()), 200, headers: {'content-type': 'application/json'});
        }),
      );
      return EquipmentRepository(api, store, clock: () => DateTime.utc(2026, 12, 15, 9));
    }

    setUp(() {
      store = MemoryLocalStore();
      online = true;
    });

    test('history opened once is shown again without a connection', () async {
      final first = await repository().history(equipmentId);
      online = false;
      final second = await repository().history(equipmentId);

      expect(first.fromPhone, isFalse);
      expect(second.fromPhone, isTrue);
      expect(second.loadedAt, DateTime.utc(2026, 12, 15, 9));
      expect(second.history.equipment.serialNumber, 'SP-0001');
    });

    test('without a connection and a saved copy the error is reported', () async {
      online = false;

      expect(
        repository().history(equipmentId),
        throwsA(isA<ApiException>().having((e) => e.isNetworkError, 'isNetworkError', isTrue)),
      );
    });
  });
}
