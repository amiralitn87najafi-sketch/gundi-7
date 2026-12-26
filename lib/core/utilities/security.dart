import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

const int _iterations = 10000;

String generateSalt() {
  final r = Random.secure();
  return base64UrlEncode(List<int>.generate(16, (_) => r.nextInt(256)));
}

/// PBKDF2-HMAC-SHA256 (single 32-byte block).
Uint8List _pbkdf2(String password, List<int> salt, int iterations) {
  final hmac = Hmac(sha256, utf8.encode(password));
  var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
  final t = List<int>.from(u);
  for (var i = 1; i < iterations; i++) {
    u = hmac.convert(u).bytes;
    for (var j = 0; j < t.length; j++) {
      t[j] ^= u[j];
    }
  }
  return Uint8List.fromList(t);
}

String _pbkdf2Entry(List<String> args) {
  final out = _pbkdf2(args[0], base64Url.decode(args[1]), _iterations);
  return base64UrlEncode(out);
}

/// Hashes in a background isolate so the UI never stutters.
Future<String> hashPassword(String password, String salt) =>
    compute(_pbkdf2Entry, <String>[password, salt]);

bool constantTimeEquals(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}
