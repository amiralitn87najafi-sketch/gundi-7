import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gundiness/core/networking/firebase_auth_rest.dart';
import 'package:gundiness/core/networking/online_exceptions.dart';
import 'package:http/http.dart' as http;

/// Firebase Realtime Database over its REST API (get/put/patch/delete + stream).
class RtdbClient {
  RtdbClient(this.baseUrl, this._auth, {http.Client? client})
    : _client = client ?? http.Client();

  final String baseUrl;
  final FirebaseAuthRest _auth;
  final http.Client _client;

  Uri uri(String path, String token) =>
      Uri.parse('$baseUrl/$path.json')
          .replace(queryParameters: {'auth': token});

  Future<String> _token() async => (await _auth.ensureSession()).idToken;

  Future<http.Response> _call(Future<http.Response> Function() f) async {
    try {
      return await f().timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw NetworkException();
    } on IOException {
      throw NetworkException();
    } on http.ClientException {
      throw NetworkException();
    }
  }

  void _check(http.Response r) {
    if (r.statusCode >= 200 && r.statusCode < 300) return;
    var msg = r.body;
    try {
      final v = jsonDecode(r.body);
      if (v is Map && v['error'] != null) msg = '${v['error']}';
    } catch (_) {}
    throw RtdbException(r.statusCode, msg);
  }

  Future<Object?> get(String path) async {
    final t = await _token();
    final r = await _call(() => _client.get(uri(path, t)));
    _check(r);
    return r.body.isEmpty ? null : jsonDecode(r.body);
  }

  Future<void> put(String path, Object? body) async {
    final t = await _token();
    final r = await _call(
      () => _client.put(
        uri(path, t),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(body),
      ),
    );
    _check(r);
  }

  Future<void> patch(String path, Map<String, Object?> body) async {
    final t = await _token();
    final r = await _call(
      () => _client.patch(
        uri(path, t),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(body),
      ),
    );
    _check(r);
  }

  Future<void> delete(String path) async {
    final t = await _token();
    final r = await _call(() => _client.delete(uri(path, t)));
    _check(r);
  }
}
