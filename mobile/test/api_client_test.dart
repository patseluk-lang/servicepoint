import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:servicepoint/core/api_client.dart';
import 'package:servicepoint/core/api_exception.dart';
import 'package:servicepoint/core/token_store.dart';

class MemoryTokenStore implements TokenStore {
  MemoryTokenStore([this.tokens]);

  Tokens? tokens;

  @override
  Future<Tokens?> read() async => tokens;

  @override
  Future<void> save(Tokens value) async => tokens = value;

  @override
  Future<void> clear() async => tokens = null;
}

http.Response json(int status, Object body) {
  return http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});
}

void main() {
  test('sends the access token and decodes the body', () async {
    final store = MemoryTokenStore(const Tokens(accessToken: 'a1', refreshToken: 'r1'));
    final api = ApiClient(
      baseUrl: 'http://test/api',
      tokens: store,
      httpClient: MockClient((request) async {
        expect(request.url.toString(), 'http://test/api/me');
        expect(request.headers['Authorization'], 'Bearer a1');
        return json(200, {'id': 'u1'});
      }),
    );

    expect(await api.get('/me'), {'id': 'u1'});
  });

  test('refreshes the tokens once on 401 and repeats the request with the same idempotency key', () async {
    final store = MemoryTokenStore(const Tokens(accessToken: 'old', refreshToken: 'r1'));
    final keys = <String?>[];
    final api = ApiClient(
      baseUrl: 'http://test/api',
      tokens: store,
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/auth/refresh') {
          expect(jsonDecode(request.body), {'refreshToken': 'r1'});
          return json(200, {'accessToken': 'new', 'refreshToken': 'r2'});
        }
        keys.add(request.headers['Idempotency-Key']);
        if (request.headers['Authorization'] == 'Bearer old') {
          return json(401, {'error': {'code': 'INVALID_TOKEN', 'message': 'expired', 'details': {}}});
        }
        return json(200, {'ok': true});
      }),
    );

    final result = await api.post('/work-orders/1/accept', body: {'version': 1}, idempotent: true);

    expect(result, {'ok': true});
    expect(store.tokens!.refreshToken, 'r2');
    expect(keys, hasLength(2));
    expect(keys.first, isNotNull);
    expect(keys.first, keys.last);
  });

  test('ends the session when the refresh token is rejected', () async {
    final store = MemoryTokenStore(const Tokens(accessToken: 'old', refreshToken: 'bad'));
    var expired = false;
    final api = ApiClient(
      baseUrl: 'http://test/api',
      tokens: store,
      onSessionExpired: () => expired = true,
      httpClient: MockClient((request) async {
        return json(401, {'error': {'code': 'INVALID_TOKEN', 'message': 'expired', 'details': {}}});
      }),
    );

    await expectLater(
      api.get('/me'),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 'SESSION_EXPIRED')),
    );
    expect(expired, isTrue);
    expect(store.tokens, isNull);
  });

  test('turns an API error into ApiException with code and details', () async {
    final api = ApiClient(
      baseUrl: 'http://test/api',
      tokens: MemoryTokenStore(const Tokens(accessToken: 'a', refreshToken: 'r')),
      httpClient: MockClient((request) async {
        return json(409, {
          'error': {'code': 'VERSION_CONFLICT', 'message': 'changed', 'details': {'current': {'version': 4}}},
        });
      }),
    );

    await expectLater(
      api.post('/work-orders/1/start', body: {'version': 3}),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 409)
            .having((e) => e.code, 'code', 'VERSION_CONFLICT')
            .having((e) => e.details['current'], 'current', {'version': 4}),
      ),
    );
  });

  test('reports a network failure as statusCode 0', () async {
    final api = ApiClient(
      baseUrl: 'http://test/api',
      tokens: MemoryTokenStore(),
      httpClient: MockClient((request) async => throw http.ClientException('connection refused')),
    );

    await expectLater(
      api.get('/health'),
      throwsA(isA<ApiException>().having((e) => e.isNetworkError, 'isNetworkError', isTrue)),
    );
  });
}
