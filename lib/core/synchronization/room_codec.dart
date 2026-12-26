import 'dart:convert';
import 'dart:math';

import 'package:gundiness/core/engine/score_event.dart';

/// 32 characters without look-alikes (no I, O, 0, 1).
const String kCodeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const int kCodeLength = 8;

/// Random 8-character join code (32^8 combinations).
String generateRoomCode({Random? rng, int length = kCodeLength}) {
  final r = rng ?? Random.secure();
  return String.fromCharCodes(
    List<int>.generate(
      length,
      (_) => kCodeAlphabet.codeUnitAt(r.nextInt(kCodeAlphabet.length)),
    ),
  );
}

/// "ABCD-EFGH" for display.
String formatRoomCode(String code) => code.length == kCodeLength
    ? '${code.substring(0, 4)}-${code.substring(4)}'
    : code;

/// Accepts lower case, spaces, dashes and Persian/Arabic digits.
String normalizeRoomCode(String input) {
  final b = StringBuffer();
  for (final r in input.runes) {
    if (r >= 0x06F0 && r <= 0x06F9) {
      b.writeCharCode(0x30 + (r - 0x06F0));
    } else if (r >= 0x0660 && r <= 0x0669) {
      b.writeCharCode(0x30 + (r - 0x0660));
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
}

bool isValidRoomCode(String code, {int length = kCodeLength}) =>
    code.length == length &&
    code.split('').every((c) => kCodeAlphabet.contains(c));

/// Event -> database node. `ts` is resolved by the server (clock-skew safe).
Map<String, Object?> eventToRemote(ScoreEvent e) => {
  'type': e.type.name,
  'ts': {'.sv': 'timestamp'},
  'actor': e.actorId ?? '',
  if (e.side != null) 'side': e.side,
  if (e.delta != 0) 'delta': e.delta,
  if (e.targetEventId != null) 'target': e.targetEventId,
  if (e.payload != null) 'p': jsonEncode(e.payload),
};

ScoreEvent? eventFromRemote(
  String id,
  String matchId,
  Object? raw, {
  int seq = 0,
}) {
  if (raw is! Map) return null;
  ScoreEventType? type;
  for (final t in ScoreEventType.values) {
    if (t.name == raw['type']) type = t;
  }
  final ts = raw['ts'];
  if (type == null || ts is! num) return null;
  Map<String, dynamic>? payload;
  final p = raw['p'];
  if (p is String && p.isNotEmpty) {
    try {
      final v = jsonDecode(p);
      if (v is Map<String, dynamic>) payload = v;
    } catch (_) {}
  }
  return ScoreEvent(
    id: id,
    matchId: matchId,
    seq: seq,
    ts: ts.toInt(),
    type: type,
    actorId: raw['actor'] as String?,
    side: (raw['side'] as num?)?.toInt(),
    delta: (raw['delta'] as num?)?.toInt() ?? 0,
    targetEventId: raw['target'] as String?,
    payload: payload,
  );
}

/// All remote events in one total order: (server time, id). `seq` is assigned
/// 1..n by that order so the scoring engines can replay them.
List<ScoreEvent> orderRemoteEvents(
  String matchId,
  Map<String, dynamic>? events,
) {
  if (events == null) return const [];
  final list = <ScoreEvent>[];
  events.forEach((id, raw) {
    final e = eventFromRemote(id, matchId, raw);
    if (e != null) list.add(e);
  });
  list.sort((a, b) {
    final c = a.ts.compareTo(b.ts);
    return c != 0 ? c : a.id.compareTo(b.id);
  });
  return [for (var i = 0; i < list.length; i++) list[i].copyWith(seq: i + 1)];
}

class RoomMeta {
  const RoomMeta({
    required this.hostUid,
    required this.gameType,
    required this.status,
    required this.expiresAt,
    required this.config,
    required this.sideCount,
    required this.title,
    required this.code,
    required this.sides,
    this.roomId = '',
  });

  final String hostUid;
  final String roomId;
  final String gameType;

  /// 'lobby' | 'playing' | 'finished'
  final String status;
  final int expiresAt;
  final Map<String, dynamic> config;
  final int sideCount;
  final String title;
  final String code;

  /// Frozen at start: who plays on which side.
  final List<RoomSideSnapshot> sides;

  bool get isLobby => status == 'lobby';
  bool get isPlaying => status == 'playing';
  bool get isFinished => status == 'finished';

  RoomMeta copyWith({String? status, List<RoomSideSnapshot>? sides}) =>
      RoomMeta(
        hostUid: hostUid,
        gameType: gameType,
        status: status ?? this.status,
        expiresAt: expiresAt,
        config: config,
        sideCount: sideCount,
        title: title,
        code: code,
        sides: sides ?? this.sides,
        roomId: roomId,
      );

  /// Same shape the database uses (config / sidesJson are JSON strings).
  Map<String, Object?> toMap() => {
    'hostUid': hostUid,
    'roomId': roomId,
    'gameType': gameType,
    'status': status,
    'expiresAt': expiresAt,
    'config': jsonEncode(config),
    'sideCount': sideCount,
    'title': title,
    'code': code,
    'sidesJson': encodeSides(sides),
  };

  static RoomMeta? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final host = raw['hostUid'];
    final game = raw['gameType'];
    if (host is! String || game is! String) return null;
    Map<String, dynamic> config = {};
    try {
      final v = jsonDecode((raw['config'] as String?) ?? '{}');
      if (v is Map<String, dynamic>) config = v;
    } catch (_) {}
    return RoomMeta(
      hostUid: host,
      gameType: game,
      status: (raw['status'] as String?) ?? 'lobby',
      expiresAt: (raw['expiresAt'] as num?)?.toInt() ?? 0,
      config: config,
      sideCount: (raw['sideCount'] as num?)?.toInt() ?? 2,
      title: (raw['title'] as String?) ?? '',
      code: (raw['code'] as String?) ?? '',
      sides: decodeSides(raw['sidesJson'] as String?),
      roomId: (raw['roomId'] as String?) ?? '',
    );
  }
}

class RoomMember {
  const RoomMember({
    required this.uid,
    required this.name,
    required this.animal,
    required this.beat,
    this.side,
    this.online,
  });

  final String uid;
  final String name;
  final String animal;
  final int beat;
  final int? side;

  /// Set by the host in local rooms (null in internet rooms: presence is
  /// derived from heartbeats there).
  final bool? online;

  RoomMember copyWith({int? side, bool clearSide = false, bool? online}) =>
      RoomMember(
        uid: uid,
        name: name,
        animal: animal,
        beat: beat,
        side: clearSide ? null : (side ?? this.side),
        online: online ?? this.online,
      );

  Map<String, Object?> toMap() => {
    'uid': uid,
    'name': name,
    'animal': animal,
    if (side != null) 'side': side,
    'online': online ?? false,
  };

  static RoomMember? fromMap(Object? raw) {
    if (raw is! Map || raw['uid'] is! String) return null;
    return RoomMember(
      uid: raw['uid'] as String,
      name: (raw['name'] as String?) ?? '',
      animal: (raw['animal'] as String?) ?? '',
      beat: 0,
      side: (raw['side'] as num?)?.toInt(),
      online: raw['online'] as bool?,
    );
  }
}

List<RoomMember> parseMembers(Object? raw) {
  if (raw is! Map) return const [];
  final out = <RoomMember>[];
  raw.forEach((uid, v) {
    if (v is Map) {
      out.add(
        RoomMember(
          uid: '$uid',
          name: (v['name'] as String?) ?? '',
          animal: (v['animal'] as String?) ?? '',
          beat: (v['beat'] as num?)?.toInt() ?? 0,
          side: (v['side'] as num?)?.toInt(),
        ),
      );
    }
  });
  out.sort((a, b) => a.uid.compareTo(b.uid));
  return out;
}

class SideMember {
  const SideMember(this.uid, this.name, this.animal);
  final String uid;
  final String name;
  final String animal;
}

class RoomSideSnapshot {
  const RoomSideSnapshot(this.name, this.members);
  final String name;
  final List<SideMember> members;
}

String encodeSides(List<RoomSideSnapshot> sides) => jsonEncode([
  for (final s in sides)
    {
      'n': s.name,
      'm': [
        for (final m in s.members) {'u': m.uid, 'n': m.name, 'a': m.animal},
      ],
    },
]);

List<RoomSideSnapshot> decodeSides(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final v = jsonDecode(raw);
    if (v is! List) return const [];
    return [
      for (final s in v)
        if (s is Map)
          RoomSideSnapshot((s['n'] as String?) ?? '', [
            for (final m in (s['m'] as List? ?? const []))
              if (m is Map)
                SideMember(
                  (m['u'] as String?) ?? '',
                  (m['n'] as String?) ?? '',
                  (m['a'] as String?) ?? '',
                ),
          ]),
    ];
  } catch (_) {
    return const [];
  }
}

/// Online/offline from heartbeat counters, using only the observer's clock
/// (no dependence on other phones' clocks).
class PresenceTracker {
  PresenceTracker({this.window = const Duration(seconds: 45)});
  final Duration window;
  final Map<String, int> _beat = {};
  final Map<String, DateTime> _changed = {};

  void observe(Iterable<RoomMember> members, DateTime now) {
    for (final m in members) {
      if (_beat[m.uid] != m.beat) {
        _beat[m.uid] = m.beat;
        _changed[m.uid] = now;
      }
    }
  }

  bool isOnline(String uid, DateTime now) {
    final t = _changed[uid];
    return t != null && now.difference(t) <= window;
  }
}
