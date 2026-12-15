import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:servicepoint/core/api_client.dart';
import 'package:servicepoint/core/token_store.dart';
import 'package:servicepoint/features/work_orders/work_orders_repository.dart';
import 'package:servicepoint/models/spare_part.dart';
import 'package:servicepoint/models/work_order.dart';
import 'package:servicepoint/offline/local_apply.dart';
import 'package:servicepoint/offline/queue_entry.dart';
import 'package:servicepoint/offline/sync_engine.dart';

import 'api_client_test.dart' show MemoryTokenStore;
import 'support/fixtures.dart';
import 'support/memory_local_store.dart';

http.Response jsonResponse(int status, Object body) {
  return http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});
}

/// A small stand-in for the API: keeps work orders, checks versions and records every request.
class FakeServer {
  FakeServer(List<Map<String, dynamic>> orders) {
    for (final o in orders) {
      this.orders[o['id'] as String] = o;
    }
  }

  final orders = <String, Map<String, dynamic>>{};
  final requests = <http.Request>[];
  var catalogue = [sparePartJson()];
  var offline = false;
  var lineCounter = 0;

  Future<http.Response> handle(http.Request request) async {
    if (offline) {
      throw http.ClientException('no network');
    }
    requests.add(request);
    final segments = request.url.pathSegments.skip(1).toList();

    if (request.method == 'GET' && segments.join('/') == 'work-orders') {
      return jsonResponse(200, {'items': orders.values.toList()});
    }
    if (request.method == 'GET' && segments.join('/') == 'inventory') {
      return jsonResponse(200, {'items': catalogue});
    }
    final order = orders[segments[1]]!;
    if (request.method == 'GET') {
      return jsonResponse(200, order);
    }

    final body = request.body.isEmpty ? <String, dynamic>{} : jsonDecode(request.body) as Map<String, dynamic>;
    if (segments.last == 'comments') {
      (order['comments'] as List).add({
        'id': 'cm-${request.headers['Idempotency-Key']}',
        'text': body['text'],
        'createdAt': '2026-12-15T10:00:00.000Z',
        'user': {'id': 't-1', 'fullName': 'Taras Technician'},
      });
      return jsonResponse(201, {'id': 'cm-1'});
    }

    final version = body['version'] ?? int.parse(request.url.queryParameters['version']!);
    if (version != order['version']) {
      return jsonResponse(409, {
        'error': {
          'code': 'VERSION_CONFLICT',
          'message': 'The work order was changed by someone else',
          'details': {'current': order},
        },
      });
    }

    final action = request.method == 'DELETE' ? 'remove' : segments.last;
    switch (action) {
      case 'accept':
        order['status'] = 'ACCEPTED';
      case 'start' || 'resume':
        order['status'] = 'IN_PROGRESS';
      case 'wait-parts':
        order['status'] = 'WAITING_FOR_PARTS';
      case 'diagnostics':
        order['diagnosticsText'] = body['text'];
      case 'parts':
        (order['parts'] as List).add(
          partLineJson(id: 'pl-${++lineCounter}', sparePartId: body['sparePartId'] as String, quantity: body['quantity'] as num),
        );
      case 'remove':
        (order['parts'] as List).removeWhere((l) => (l as Map)['id'] == segments.last);
      case 'complete':
        order['status'] = 'COMPLETED';
    }
    order['version'] = (order['version'] as int) + 1;
    order['updatedAt'] = '2026-12-15T10:00:0${order['version']}.000Z';
    return jsonResponse(200, order);
  }

  List<http.Request> writes() => requests.where((r) => r.method != 'GET').toList();
}

void main() {
  late MemoryLocalStore store;
  late WorkOrdersRepository repo;

  ApiClient client(FakeServer server) {
    return ApiClient(
      baseUrl: 'http://test/api',
      tokens: MemoryTokenStore(const Tokens(accessToken: 'a', refreshToken: 'r')),
      httpClient: MockClient(server.handle),
    );
  }

  Future<WorkOrder> local(String id) async => (await repo.find(id))!;

  final part = SparePart.fromJson(sparePartJson());

  setUp(() {
    store = MemoryLocalStore();
    repo = WorkOrdersRepository(store, authorName: 'Taras Technician');
  });

  group('changes on the phone', () {
    test('show at once and keep the version chain the server will follow', () async {
      await store.saveServerOrder(orderJson(status: 'ACCEPTED', version: 3));

      await repo.changeStatus(await local('wo-1'), 'start');
      await repo.recordDiagnostics(await local('wo-1'), 'Fan motor is dead');
      await repo.addComment(await local('wo-1'), 'Need a new motor');

      final order = await local('wo-1');
      expect(order.status, 'IN_PROGRESS');
      expect(order.diagnosticsText, 'Fan motor is dead');
      expect(order.version, 5);
      expect(order.comments.single.author, 'Taras Technician');
      expect([for (final e in store.entries) e.baseVersion], [3, 4, null]);
    });

    test('a part added and removed offline leaves the work order as it was', () async {
      await store.saveServerOrder(orderJson());

      await repo.setPart(await local('wo-1'), part, 2);
      final line = (await local('wo-1')).parts.single;
      expect(line.id, startsWith('local-'));
      expect(line.quantity, 2);

      await repo.removePart(await local('wo-1'), line);
      expect((await local('wo-1')).parts, isEmpty);
    });

    test('completing offline marks parts as written off in the local view', () {
      final server = orderJson(parts: [partLineJson()]);
      final entry = QueueEntry(
        id: 'k1',
        workOrderId: 'wo-1',
        type: QueueEntry.complete,
        payload: {'workPerformed': 'Replaced gasket', 'laborMinutes': 40},
        baseVersion: 3,
        createdAt: DateTime.utc(2026, 12, 15, 10),
      );

      final view = WorkOrder.fromJson(applyEntries(server, [entry]));

      expect(view.status, 'COMPLETED');
      expect(view.parts.single.writtenOff, isTrue);
      expect(server['status'], 'IN_PROGRESS', reason: 'the server copy itself is not changed');
    });
  });

  group('sync', () {
    test('sends the queue in order with its own keys, then empties it', () async {
      final server = FakeServer([orderJson(status: 'ACCEPTED')]);
      await store.saveServerOrder(orderJson(status: 'ACCEPTED'));
      await repo.changeStatus(await local('wo-1'), 'start');
      await repo.recordDiagnostics(await local('wo-1'), 'Fan motor is dead');
      final keys = [for (final e in store.entries) e.id];

      final result = await SyncEngine(api: client(server), store: store).run();

      expect(result.sent, 2);
      expect(store.entries, isEmpty);
      expect([for (final r in server.writes()) r.url.pathSegments.last], ['start', 'diagnostics']);
      expect([for (final r in server.writes()) r.headers['Idempotency-Key']], keys);
      expect(store.orders['wo-1']!['version'], 5);
      expect(store.values['lastSyncAt'], isNotNull);
    });

    test('without a network keeps every entry for the next attempt', () async {
      final server = FakeServer([orderJson(status: 'ACCEPTED')])..offline = true;
      await store.saveServerOrder(orderJson(status: 'ACCEPTED'));
      await repo.changeStatus(await local('wo-1'), 'start');

      final result = await SyncEngine(api: client(server), store: store).run();

      expect(result.offline, isTrue);
      expect(store.entries.single.state, QueueEntry.pending);
      expect((await local('wo-1')).status, 'IN_PROGRESS');
    });

    test('a rejected change blocks only its own work order', () async {
      // The dispatcher changed wo-1 on the server while the technician was offline.
      final server = FakeServer([orderJson(version: 4), orderJson(id: 'wo-2')]);
      await store.saveServerOrder(orderJson());
      await store.saveServerOrder(orderJson(id: 'wo-2'));
      await repo.recordDiagnostics(await local('wo-1'), 'first');
      await repo.recordDiagnostics(await local('wo-1'), 'second');
      await repo.recordDiagnostics(await local('wo-2'), 'other order');

      final result = await SyncEngine(api: client(server), store: store).run();

      expect(result.newConflicts, 1);
      expect(server.writes().length, 2, reason: 'the rejected one and the other work order');
      expect(store.entries.length, 2);
      expect(store.entries.first.state, QueueEntry.conflict);
      expect(store.entries.first.errorCode, 'VERSION_CONFLICT');
      expect(store.entries.first.serverState!['version'], 4);
      expect(store.entries.last.state, QueueEntry.pending);
    });

    test('applying again rebases the versions and the changes go through', () async {
      final server = FakeServer([orderJson(version: 4)]);
      await store.saveServerOrder(orderJson());
      await repo.recordDiagnostics(await local('wo-1'), 'first');
      await repo.recordDiagnostics(await local('wo-1'), 'second');
      final engine = SyncEngine(api: client(server), store: store);
      await engine.run();

      await SyncEngine.reapply(store, 'wo-1');
      expect([for (final e in store.entries) e.baseVersion], [4, 5]);
      await engine.run();

      expect(store.entries, isEmpty);
      expect(server.orders['wo-1']!['diagnosticsText'], 'second');
    });

    test('discarding drops the rejected work order changes', () async {
      final server = FakeServer([orderJson(version: 4)]);
      await store.saveServerOrder(orderJson());
      await repo.recordDiagnostics(await local('wo-1'), 'first');
      await SyncEngine(api: client(server), store: store).run();

      await SyncEngine.discard(store, 'wo-1');

      expect(store.entries, isEmpty);
      expect((await local('wo-1')).version, 4);
    });

    test('removing a part added offline uses the line id the server created', () async {
      final server = FakeServer([orderJson()]);
      await store.saveServerOrder(orderJson());
      await repo.setPart(await local('wo-1'), part, 1);
      await repo.removePart(await local('wo-1'), (await local('wo-1')).parts.single);

      await SyncEngine(api: client(server), store: store).run();

      final delete = server.writes().last;
      expect(delete.method, 'DELETE');
      expect(delete.url.pathSegments.last, 'pl-1');
      expect(server.orders['wo-1']!['parts'], isEmpty);
    });

    test('the download does not overwrite a work order with unsent changes', () async {
      final server = FakeServer([orderJson(version: 4)])..offline = true;
      await store.saveServerOrder(orderJson());
      await repo.recordDiagnostics(await local('wo-1'), 'mine');
      final engine = SyncEngine(api: client(server), store: store);
      await engine.run();

      // Back online, but the entry is rejected and stays in the queue.
      server.offline = false;
      await engine.run();

      expect((await local('wo-1')).diagnosticsText, 'mine');
    });

    test('the download removes orders taken away and saves the catalogue', () async {
      final server = FakeServer([orderJson(id: 'wo-2')]);
      await store.saveServerOrder(orderJson());

      await SyncEngine(api: client(server), store: store).run();

      expect(store.orders.keys, ['wo-2']);
      expect(store.catalogue.single['sku'], 'GHG-085');
      expect(await repo.searchParts('ghg'), hasLength(1));
    });
  });
}
