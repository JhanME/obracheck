import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  ApiException(this.statusCode, this.code, this.message);
  final int statusCode;
  final String code;
  final String message;

  @override
  String toString() => message;
}

/// Cliente HTTP delgado contra el contrato de `docs/backend-api-spec.md`.
class ApiClient {
  ApiClient({required this.baseUrl, http.Client? client})
      : _http = client ?? http.Client();

  final String baseUrl;
  final http.Client _http;

  static const _timeout = Duration(seconds: 30);

  Uri _uri(String path, [Map<String, dynamic>? query]) {
    final q = <String, dynamic>{};
    query?.forEach((k, v) {
      if (v == null) return;
      q[k] = v is Iterable ? v.map((e) => e.toString()).toList() : v.toString();
    });
    return Uri.parse('$baseUrl$path').replace(queryParameters: q.isEmpty ? null : q);
  }

  /// Demo sin login: el backend asume un único usuario demo.
  Map<String, String> get _headers => {'Accept': 'application/json'};

  Future<dynamic> get(String path, {Map<String, dynamic>? query, Duration? timeout}) =>
      _send(() => _http.get(_uri(path, query), headers: _headers), timeout: timeout);

  Future<dynamic> post(String path, [Object? body, Duration? timeout]) => _send(
      () => _http.post(_uri(path),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: body == null ? null : jsonEncode(body)),
      timeout: timeout);

  Future<dynamic> put(String path, Object body) => _send(() => _http.put(
      _uri(path),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode(body)));

  Future<dynamic> patch(String path, Object body) => _send(() => _http.patch(
      _uri(path),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode(body)));

  Future<dynamic> delete(String path) =>
      _send(() => _http.delete(_uri(path), headers: _headers));

  Future<dynamic> postMultipart(
    String path, {
    required Map<String, String> fields,
    required String fileField,
    required String filePath,
  }) {
    return _send(() async {
      final req = http.MultipartRequest('POST', _uri(path))
        ..headers.addAll(_headers)
        ..fields.addAll(fields)
        ..files.add(await http.MultipartFile.fromPath(fileField, filePath));
      return http.Response.fromStream(await _http.send(req));
    });
  }

  Future<dynamic> _send(Future<http.Response> Function() call, {Duration? timeout}) async {
    final http.Response res;
    try {
      res = await call().timeout(timeout ?? _timeout);
    } catch (_) {
      throw ApiException(0, 'network_error',
          'No pudimos conectarnos. Revisa tu conexión e inténtalo de nuevo.');
    }
    final body = res.bodyBytes.isEmpty ? null : _tryDecode(res.bodyBytes);
    if (res.statusCode >= 200 && res.statusCode < 300) return body;

    final err = body is Map ? body['error'] : null;
    throw ApiException(
      res.statusCode,
      err is Map ? (err['code']?.toString() ?? 'error') : 'error',
      err is Map && err['message'] != null
          ? err['message'].toString()
          : 'Ocurrió un error (${res.statusCode}).',
    );
  }

  dynamic _tryDecode(List<int> bytes) {
    try {
      return jsonDecode(utf8.decode(bytes, allowMalformed: true));
    } catch (_) {
      return null;
    }
  }
}
