import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gundiness/core/networking/online_exceptions.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class AuthSession {
  const AuthSession(this.uid, this.idToken, this.expiresAtMs);
  final String uid;
  final String idToken;
  final int expiresAtMs;
}

/// Firebase Authentication over its public REST API (anonymous accounts).
/// Plain HTTPS keeps the app free of native Firebase plugins.
class FirebaseAuthRest {
  FirebaseAuthRest(this._prefs, this._apiKey, {http.Client? client})
    : _client = client ?? http.Client();

  final SharedPreferences _prefs;
  final String _apiKey;
  final http.Client _client;
  Future<AuthSession>? _inflight;

  static const _kUid = 'fb_uid';
  static const _kRefresh = 'fb_refresh';
  static const _kId = 'fb_id';
  static const _kExp = 'fb_exp';
  static const _kKeyUsed = 'fb_key_used';

  /// Works offline: the uid of the last successful sign-in.
  String? get cachedUid => _prefs.getString(_kUid);

  Future<AuthSession> ensureSession() =>
      _inflight ??= _ensure().whenComplete(() {
        _inflight = null;
      });

  Future<AuthSession> _ensure() async {
    if (_prefs.getString(_kKeyUsed) != _apiKey) {
      for (final k in [_kUid, _kRefresh, _kId, _kExp]) {
        await _prefs.remove(k);
      }
      await _prefs.setString(_kKeyUsed, _apiKey);
    }
    final uid = _prefs.getString(_kUid);
    final id = _prefs.getString(_kId);
    final exp = _prefs.getInt(_kExp) ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (uid != null && id != null && exp - now > 5 * 60 * 1000) {
      return AuthSession(uid, id, exp);
    }
    final refresh = _prefs.getString(_kRefresh);
    if (refresh != null && refresh.isNotEmpty) {
      try {
        return await _refresh(refresh);
      } on AuthRestException {
        // fall through: refresh token rejected -> new anonymous account
      }
    }
    return _signUp();
  }

  Future<AuthSession> _signUp() async {
    final r = await _send(
      () => _client.post(
        Uri.parse(
          'https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=$_apiKey',
        ),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'returnSecureToken': true}),
      ),
    );
    final j = _decode(r);
    return _store(
      uid: j['localId'] as String,
      idToken: j['idToken'] as String,
      refresh: j['refreshToken'] as String,
      expiresIn: int.tryParse('${j['expiresIn']}') ?? 3600,
    );
  }

  Future<AuthSession> _refresh(String refreshToken) async {
    final r = await _send(
      () => _client.post(
        Uri.parse('https://securetoken.googleapis.com/v1/token?key=$_apiKey'),
        body: {'grant_type': 'refresh_token', 'refresh_token': refreshToken},
      ),
    );
    final j = _decode(r);
    return _store(
      uid: j['user_id'] as String,
      idToken: j['id_token'] as String,
      refresh: j['refresh_token'] as String,
      expiresIn: int.tryParse('${j['expires_in']}') ?? 3600,
    );
  }

  Future<AuthSession> _store({
    required String uid,
    required String idToken,
    required String refresh,
    required int expiresIn,
  }) async {
    final exp = DateTime.now().millisecondsSinceEpoch + expiresIn * 1000;
    await _prefs.setString(_kUid, uid);
    await _prefs.setString(_kId, idToken);
    await _prefs.setString(_kRefresh, refresh);
    await _prefs.setInt(_kExp, exp);
    return AuthSession(uid, idToken, exp);
  }

  Map<String, dynamic> _decode(http.Response r) {
    Map<String, dynamic>? j;
    try {
      final v = jsonDecode(r.body);
      if (v is Map<String, dynamic>) j = v;
    } catch (_) {}
    if (r.statusCode != 200 || j == null) {
      final err = j?['error'];
      final code = err is Map
          ? '${err['message']}'
          : (err?.toString() ?? 'HTTP ${r.statusCode}');
      throw AuthRestException(code, friendlyAuthError(code));
    }
    return j;
  }

  Future<http.Response> _send(Future<http.Response> Function() f) async {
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
}

String friendlyAuthError(String code) {
  final c = code.toUpperCase();
  if (c.contains('API KEY') || c.contains('API_KEY')) {
    return 'کلید API نادرست است؛ «Web API Key» پروژه را دوباره کپی کنید.';
  }
  if (c.contains('OPERATION_NOT_ALLOWED') ||
      c.contains('ADMIN_ONLY_OPERATION')) {
    return 'ورود ناشناس (Anonymous) در Firebase فعال نیست. در Authentication ← Sign-in method آن را فعال کنید.';
  }
  if (c.contains('CONFIGURATION_NOT_FOUND')) {
    return 'بخش Authentication در Firebase راه‌اندازی نشده است (دکمه Get started).';
  }
  if (c.contains('TOO_MANY_ATTEMPTS')) {
    return 'تعداد تلاش‌ها زیاد بود؛ چند دقیقه بعد دوباره امتحان کنید.';
  }
  return 'خطای ورود به Firebase: $code';
}
