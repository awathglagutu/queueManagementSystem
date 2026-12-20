import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'session.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final Map<String, String> fieldErrors;

  ApiException(this.message, {this.statusCode, this.fieldErrors = const {}});

  bool get isNetworkError => statusCode == null;

  @override
  String toString() => message;
}

class ApiResult {
  final dynamic data;
  final String message;
  ApiResult(this.data, this.message);
}

/// Thin HTTP/JSON wrapper. Routes are sent as ?route=... so the API works without URL rewriting.
class ApiClient {
  ApiClient._();
  static final ApiClient instance = ApiClient._();

  static const Duration timeout = Duration(seconds: 15);
  final http.Client _http = http.Client();

  /// Called when an authenticated request returns 401 (expired/invalid token).
  void Function()? onUnauthorized;

  Future<ApiResult> get(String path, {Map<String, String>? query}) => _send('GET', path, query: query);
  Future<ApiResult> post(String path, [Object? body]) => _send('POST', path, body: body ?? {});
  Future<ApiResult> put(String path, [Object? body]) => _send('PUT', path, body: body ?? {});
  Future<ApiResult> delete(String path) => _send('DELETE', path);

  Uri _uri(String path, Map<String, String>? query) {
    final base = Uri.parse(Session.instance.baseUrl);
    if (!base.hasScheme || base.host.isEmpty) throw const FormatException('bad url');
    return base.replace(queryParameters: {...base.queryParameters, 'route': path, ...?query});
  }

  Future<ApiResult> _send(String method, String path, {Object? body, Map<String, String>? query}) async {
    final token = Session.instance.token;
    http.Response res;
    try {
      final req = http.Request(method, _uri(path, query));
      req.headers['Accept'] = 'application/json';
      req.headers['Content-Type'] = 'application/json';
      if (token != null) {
        req.headers['Authorization'] = 'Bearer $token';
        req.headers['X-Auth-Token'] = token; // fallback for hosts that strip Authorization
      }
      if (body != null) req.body = jsonEncode(body);
      final streamed = await _http.send(req).timeout(timeout);
      res = await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      throw ApiException('The server took too long to respond. Please try again.');
    } on SocketException {
      throw ApiException('Cannot reach the server. Check your network connection and the API address.');
    } on HandshakeException {
      throw ApiException('Secure connection failed. Check the https:// address or use http:// on campus.');
    } on http.ClientException catch (e) {
      throw ApiException('Network error: ${e.message}');
    } on FormatException {
      throw ApiException('The API address is not valid. Tap the gear icon on the login screen to fix it.');
    } on IOException {
      throw ApiException('Network error. Please check your connection and try again.');
    }

    Map<String, dynamic> json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw ApiException('Unexpected response from server (HTTP ${res.statusCode}). Is the API address correct?',
          statusCode: res.statusCode);
    }

    final message = json['message']?.toString() ?? '';
    if (res.statusCode >= 200 && res.statusCode < 300 && json['success'] == true) {
      return ApiResult(json['data'], message);
    }

    final errors = <String, String>{};
    final rawErrors = json['errors'];
    if (rawErrors is Map) {
      rawErrors.forEach((k, v) => errors['$k'] = '$v');
    }
    if (res.statusCode == 401 && token != null) {
      onUnauthorized?.call();
    }
    throw ApiException(message.isEmpty ? 'Request failed (HTTP ${res.statusCode}).' : message,
        statusCode: res.statusCode, fieldErrors: errors);
  }
}
