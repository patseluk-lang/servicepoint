import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:servicepoint/core/api_client.dart';
import 'package:servicepoint/core/token_store.dart';
import 'package:servicepoint/features/work_orders/work_orders_repository.dart';
import 'package:servicepoint/models/work_order.dart';
import 'package:servicepoint/offline/photo_store.dart';
import 'package:servicepoint/offline/queue_entry.dart';
import 'package:servicepoint/offline/sync_engine.dart';

import 'api_client_test.dart' show MemoryTokenStore;
import 'support/fixtures.dart';
import 'support/memory_local_store.dart';

http.Response jsonResponse(int status, Object body) {
  return http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});
}

void main() {
  late Directory temp;
  late MemoryLocalStore store;
  late PhotoStore photos;
  late WorkOrdersRepository repo;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('servicepoint-photos-');
    store = MemoryLocalStore();
    photos = PhotoStore(Directory('${temp.path}/photos'));
    repo = WorkOrdersRepository(store, authorName: 'Taras Technician');
    await store.saveServerOrder(orderJson());
  });

  tearDown(() => temp.delete(recursive: true));

  Future<String> cameraShot() async {
    final shot = File('${temp.path}/camera.jpg');
    await shot.writeAsBytes([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]);
    return photos.keep(shot.path);
  }

  test('a photo taken offline shows at once and does not change the version', () async {
    final path = await cameraShot();

    await repo.addPhoto((await repo.find('wo-1'))!, path);

    final order = (await repo.find('wo-1'))!;
    expect(order.photos.single.localPath, path);
    expect(order.photos.single.isSent, isFalse);
    expect(order.version, 3);
    expect(store.entries.single.baseVersion, isNull);
  });

  test('sync uploads the photo with its key and keeps the file as the server copy', () async {
    final path = await cameraShot();
    await repo.addPhoto((await repo.find('wo-1'))!, path);
    final key = store.entries.single.id;
    final requests = <http.Request>[];
    final serverOrder = orderJson()
      ..['attachments'] = [
        {
          'id': 'att-1',
          'workOrderId': 'wo-1',
          'mimeType': 'image/jpeg',
          'sizeBytes': 7,
          'createdAt': '2026-12-15T10:00:00.000Z',
          'user': {'id': 't-1', 'fullName': 'Taras Technician'},
        },
      ];

    final api = ApiClient(
      baseUrl: 'http://test/api',
      tokens: MemoryTokenStore(const Tokens(accessToken: 'a', refreshToken: 'r')),
      httpClient: MockClient((request) async {
        requests.add(request);
        final path = request.url.path;
        if (request.method == 'POST' && path.endsWith('/attachments')) {
          return jsonResponse(201, (serverOrder['attachments'] as List).single as Object);
        }
        if (path.endsWith('/work-orders')) {
          return jsonResponse(200, {'items': [serverOrder]});
        }
        if (path.endsWith('/inventory')) {
          return jsonResponse(200, {'items': <Object>[]});
        }
        return jsonResponse(200, serverOrder);
      }),
    );

    final result = await SyncEngine(api: api, store: store, photos: photos).run();

    final upload = requests.first;
    expect(result.sent, 1);
    expect(upload.headers['Idempotency-Key'], key);
    expect(upload.headers['content-type'], startsWith('multipart/form-data'));
    expect(store.entries, isEmpty);
    expect(await File(path).exists(), isFalse);
    expect(await photos.cached('att-1').readAsBytes(), [0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]);
    final order = WorkOrder.fromJson(store.orders['wo-1']!);
    expect(order.photos.single.isSent, isTrue);
  });

  test('a photo file that disappeared becomes a conflict instead of blocking the queue', () async {
    final path = await cameraShot();
    await repo.addPhoto((await repo.find('wo-1'))!, path);
    await File(path).delete();
    final api = ApiClient(
      baseUrl: 'http://test/api',
      tokens: MemoryTokenStore(const Tokens(accessToken: 'a', refreshToken: 'r')),
      httpClient: MockClient((request) async {
        final p = request.url.path;
        if (p.endsWith('/work-orders')) {
          return jsonResponse(200, {'items': [orderJson()]});
        }
        if (p.endsWith('/inventory')) {
          return jsonResponse(200, {'items': <Object>[]});
        }
        return jsonResponse(200, orderJson());
      }),
    );

    await SyncEngine(api: api, store: store, photos: photos).run();

    expect(store.entries.single.state, QueueEntry.conflict);
    expect(store.entries.single.errorCode, 'PHOTO_MISSING');
  });
}
