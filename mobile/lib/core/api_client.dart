import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'api_exception.dart';
import 'idempotency.dart';
import 'token_store.dart';

/// A file sent as one multipart field. The server works out the file type from its contents.
class UploadFile {
  const UploadFile({required this.field, required this.bytes, required this.filename});

  final String field;
  final List<int> bytes;
  final String filename;
}

/// JSON client for the ServicePoint API.
///
/// Adds the access token to every request. When the server answers 401, it exchanges
/// the refresh token for a new pair once and repeats the request. If that fails too,
/// the session is over and [onSessionExpired] is called.
class ApiClient {
  ApiClient({
    required this.baseUrl,
    required this.tokens,
    http.Client? httpClient,
    this.onSessionExpired,
    this.timeout = const Duration(seconds: 15),
    this.uploadTimeout = const Duration(seconds: 60),
  }) : _http = httpClient ?? http.Client();

  final String baseUrl;
  final TokenStore tokens;
  final http.Client _http;
  final Duration timeout;

  /// Photos take longer than JSON requests on a slow mobile connection.
  final Duration uploadTimeout;
  void Function()? onSessionExpired;

  Future<bool>? _refreshing;

  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    return _decode(await _send('GET', path, query: query));
  }

  /// The body of a response as bytes, for files such as photos.
  Future<Uint8List> getBytes(String path) async {
    final response = await _send('GET', path);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _decode(response); // Throws the ApiException of the error response.
    }
    return response.bodyBytes;
  }

  /// [idempotencyKey] lets a caller repeat the same operation safely, for example from the offline queue.
  Future<dynamic> post(String path, {Object? body, bool idempotent = false, String? idempotencyKey}) async {
    final key = idempotencyKey ?? (idempotent ? newIdempotencyKey() : null);
    return _decode(await _send('POST', path, body: body, idempotencyKey: key));
  }

  Future<dynamic> postFile(String path, UploadFile file, {required String idempotencyKey}) async {
    return _decode(await _send('POST', path, file: file, idempotencyKey: idempotencyKey));
  }

  Future<dynamic> delete(String path, {Map<String, String>? query, String? idempotencyKey}) async {
    return _decode(await _send('DELETE', path, query: query, idempotencyKey: idempotencyKey));
  }

  /// Requests that do not need a session: login, refresh, logout.
  Future<dynamic> postPublic(String path, Object body) async {
    final response = await _raw('POST', path, body: body);
    return _decode(response);
  }

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    UploadFile? file,
    String? idempotencyKey,
  }) async {
    final current = await tokens.read();
    var response = await _raw(
      method,
      path,
      query: query,
      body: body,
      file: file,
      accessToken: current?.accessToken,
      idempotencyKey: idempotencyKey,
    );

    if (response.statusCode == 401 && current != null) {
      final refreshed = await _refreshOnce(current.refreshToken);
      if (!refreshed) {
        await tokens.clear();
        onSessionExpired?.call();
        throw const ApiException(
          statusCode: 401,
          code: 'SESSION_EXPIRED',
          message: 'Your session has expired. Please sign in again.',
        );
      }
      final renewed = await tokens.read();
      // The same idempotency key is reused, so a request that did reach the server is not repeated.
      response = await _raw(
        method,
        path,
        query: query,
        body: body,
        file: file,
        accessToken: renewed?.accessToken,
        idempotencyKey: idempotencyKey,
      );
    }
    return response;
  }

  // Parallel requests that all got 401 share one refresh call.
  Future<bool> _refreshOnce(String refreshToken) {
    return _refreshing ??= _refresh(refreshToken).whenComplete(() => _refreshing = null);
  }

  Future<bool> _refresh(String refreshToken) async {
    try {
      final response = await _raw('POST', '/auth/refresh', body: {'refreshToken': refreshToken});
      if (response.statusCode != 200) {
        return false;
      }
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      await tokens.save(
        Tokens(
          accessToken: json['accessToken'] as String,
          refreshToken: json['refreshToken'] as String,
        ),
      );
      return true;
    } on ApiException {
      return false;
    }
  }

  Future<http.Response> _raw(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    UploadFile? file,
    String? accessToken,
    String? idempotencyKey,
  }) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    final http.BaseRequest request;
    if (file != null) {
      request = http.MultipartRequest(method, uri)
        ..files.add(
          http.MultipartFile.fromBytes(file.field, file.bytes, filename: file.filename),
        );
    } else {
      final plain = http.Request(method, uri);
      if (body != null) {
        plain.headers['Content-Type'] = 'application/json';
        plain.body = jsonEncode(body);
      }
      request = plain;
    }
    request.headers['Accept'] = 'application/json';
    if (accessToken != null) {
      request.headers['Authorization'] = 'Bearer $accessToken';
    }
    if (idempotencyKey != null) {
      request.headers['Idempotency-Key'] = idempotencyKey;
    }

    try {
      final streamed = await _http.send(request).timeout(file != null ? uploadTimeout : timeout);
      return await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw const ApiException(statusCode: 0, code: 'TIMEOUT', message: 'The server did not answer in time.');
    } on http.ClientException {
      throw const ApiException(statusCode: 0, code: 'NETWORK_ERROR', message: 'No connection to the server.');
    }
  }

  dynamic _decode(http.Response response) {
    final hasBody = response.body.isNotEmpty;
    final json = hasBody ? jsonDecode(response.body) : null;
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return json;
    }

    final error = (json is Map<String, dynamic> ? json['error'] : null) as Map<String, dynamic>?;
    throw ApiException(
      statusCode: response.statusCode,
      code: error?['code'] as String? ?? 'HTTP_${response.statusCode}',
      message: error?['message'] as String? ?? 'Request failed with status ${response.statusCode}',
      details: (error?['details'] as Map<String, dynamic>?) ?? const {},
    );
  }
}
