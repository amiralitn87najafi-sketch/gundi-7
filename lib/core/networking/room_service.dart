import 'dart:convert';

import 'package:gundiness/core/networking/firebase_auth_rest.dart';
import 'package:gundiness/core/networking/online_config.dart';
import 'package:gundiness/core/networking/online_exceptions.dart';
import 'package:gundiness/core/networking/rtdb_client.dart';
import 'package:gundiness/core/synchronization/room_codec.dart';
import 'package:gundiness/core/synchronization/room_link.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class RoomRef {
  const RoomRef(this.roomId, this.code);
  final String roomId;
  final String code;
}

/// Creates / joins rooms and opens live links. All data goes through the
/// Realtime Database REST API with an anonymous Firebase Auth identity.
class RoomService {
  RoomService(this.config, SharedPreferences prefs)
    : auth = FirebaseAuthRest(prefs, config.apiKey) {
    rtdb = RtdbClient(config.databaseUrl, auth);
  }

  final OnlineConfig config;
  final FirebaseAuthRest auth;
  late final RtdbClient rtdb;

  static const _roomLifetime = Duration(hours: 24);

  Future<String> myUid() async =>
      auth.cachedUid ?? (await auth.ensureSession()).uid;

  /// Human-readable result of a connection test (null = everything works).
  Future<String?> testConnection() async {
    if (!config.isConfigured) return 'کلید API و آدرس دیتابیس را وارد کنید.';
    try {
      await auth.ensureSession();
    } on AuthRestException catch (e) {
      return e.message;
    } on NetworkException catch (e) {
      return e.message;
    }
    try {
      await rtdb.get('codes/connection-test');
      return null;
    } on RtdbException catch (e) {
      if (e.status == 404) {
        return 'آدرس دیتابیس درست نیست (یا دیتابیس در منطقه دیگری است).';
      }
      if (e.denied) {
        return 'ورود موفق بود اما دیتابیس دسترسی نداد: قوانین (Rules) را منتشر (Publish) کنید.';
      }
      return 'خطای دیتابیس (${e.status}).';
    } on NetworkException catch (e) {
      return e.message;
    }
  }

  Future<RoomRef> createRoom({
    required String gameType,
    required Map<String, dynamic> rules,
    required int sideCount,
    required String title,
    required String name,
    required String animal,
  }) async {
    final uid = await myUid();
    final roomId = const Uuid().v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    final expires = now + _roomLifetime.inMilliseconds;
    await rtdb.put('rooms/$roomId/meta', {
      'hostUid': uid,
      'gameType': gameType,
      'status': 'lobby',
      'expiresAt': expires,
      'config': jsonEncode(rules),
      'sideCount': sideCount,
      'title': title,
      'createdAt': now,
    });
    String? code;
    for (var attempt = 0; attempt < 5 && code == null; attempt++) {
      final c = generateRoomCode();
      try {
        await rtdb.put('codes/$c', {
          'roomId': roomId,
          'hostUid': uid,
          'expiresAt': expires,
        });
        code = c;
      } on RtdbException catch (e) {
        if (!e.denied || attempt == 4) rethrow; // denied = code already taken
      }
    }
    await rtdb.patch('rooms/$roomId/meta', {'code': code!});
    await rtdb.patch('rooms/$roomId/members/$uid', {
      'name': name,
      'animal': animal,
      'beat': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'joinedAt': {'.sv': 'timestamp'},
    });
    return RoomRef(roomId, code);
  }

  Future<RoomRef> joinByCode(
    String input, {
    required String name,
    required String animal,
  }) async {
    final code = normalizeRoomCode(input);
    if (!isValidRoomCode(code)) {
      throw RoomException('کد باید ۸ نویسه (حرف انگلیسی و عدد) باشد.');
    }
    final uid = await myUid();
    final node = await rtdb.get('codes/$code');
    if (node is! Map) throw RoomException('اتاقی با این کد پیدا نشد.');
    final expires = (node['expiresAt'] as num?)?.toInt() ?? 0;
    final roomId = node['roomId'];
    if (roomId is! String) throw RoomException('کد نامعتبر است.');
    if (DateTime.now().millisecondsSinceEpoch > expires) {
      throw RoomException('مهلت این کد تمام شده است.');
    }
    try {
      await rtdb.patch('rooms/$roomId/members/$uid', {
        'name': name,
        'animal': animal,
        'beat': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        'joinedAt': {'.sv': 'timestamp'},
      });
    } on RtdbException catch (e) {
      if (e.denied) {
        throw RoomException(
          'ورود به این اتاق ممکن نیست (مسابقه تمام شده یا کد منقضی شده).',
        );
      }
      rethrow;
    }
    return RoomRef(roomId, code);
  }

  Future<RoomLink> openLink(String roomId) async {
    final uid = await myUid();
    return RoomLink(roomId: roomId, rtdb: rtdb, auth: auth, uid: uid)..start();
  }
}

/// Friendly text for any error thrown by the online layer.
String onlineErrorText(Object e) {
  if (e is String) return e;
  if (e is RoomException) return e.message;
  if (e is NetworkException) return e.message;
  if (e is AuthRestException) return e.message;
  if (e is RtdbException) {
    if (e.denied) return 'دسترسی رد شد؛ قوانین (Rules) دیتابیس را بررسی کنید.';
    if (e.status == 404) return 'آدرس دیتابیس درست نیست.';
    return 'خطای سرور (${e.status}).';
  }
  return 'خطای غیرمنتظره: $e';
}
