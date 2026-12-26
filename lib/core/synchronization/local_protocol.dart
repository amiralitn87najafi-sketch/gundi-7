import 'package:gundiness/core/engine/score_event.dart';

const int kProtoVersion = 1;

/// Events per message (Nearby payloads are limited to ~32 KB).
const int kBatch = 25;

Map<String, dynamic> eventToWire(ScoreEvent e) => {
  'id': e.id,
  'type': e.type.name,
  'actor': e.actorId ?? '',
  'seq': e.seq,
  'ts': e.ts,
  if (e.side != null) 'side': e.side,
  if (e.delta != 0) 'delta': e.delta,
  if (e.targetEventId != null) 'target': e.targetEventId,
  if (e.payload != null) 'p': e.payload,
};

ScoreEvent? eventFromWire(String matchId, Object? raw) {
  if (raw is! Map) return null;
  final id = raw['id'];
  if (id is! String || id.isEmpty) return null;
  ScoreEventType? type;
  for (final t in ScoreEventType.values) {
    if (t.name == raw['type']) type = t;
  }
  if (type == null) return null;
  final p = raw['p'];
  return ScoreEvent(
    id: id,
    matchId: matchId,
    seq: (raw['seq'] as num?)?.toInt() ?? 0,
    ts: (raw['ts'] as num?)?.toInt() ?? 0,
    type: type,
    actorId: raw['actor'] as String?,
    side: (raw['side'] as num?)?.toInt(),
    delta: (raw['delta'] as num?)?.toInt() ?? 0,
    targetEventId: raw['target'] as String?,
    payload: p is Map ? Map<String, dynamic>.from(p) : null,
  );
}

/// Who may write which event. Same rules as `database.rules.json`:
///  - only while the match is being played;
///  - the actor must be the sender;
///  - the host may write anything;
///  - a player may score (point / winner-type round) only for their own side
///    and undo only their own actions; everything else is host-only.
/// Returns null when allowed, otherwise a short reason code.
String? authorizeEvent({
  required bool isHost,
  required String uid,
  required int? memberSide,
  required bool playing,
  required ScoreEvent e,
  required String? targetActor,
}) {
  if (!playing) return 'closed';
  if (e.actorId != uid) return 'actor';
  if (isHost) return null;
  switch (e.type) {
    case ScoreEventType.undo:
      return targetActor == uid ? null : 'forbidden';
    case ScoreEventType.point:
    case ScoreEventType.round:
      return (e.side != null && e.side == memberSide) ? null : 'forbidden';
    case ScoreEventType.finish:
      return 'forbidden';
  }
}
