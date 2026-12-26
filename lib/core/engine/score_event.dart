import 'dart:convert';

/// point  : one point (ping-pong)
/// round  : one round with a delta for every side (card games, backgammon)
/// finish : manual end of a match
/// undo   : cancels an earlier action (never deletes it)
enum ScoreEventType { point, undo, round, finish }

/// One immutable fact in a match. State is always derived by replaying events.
class ScoreEvent {
  const ScoreEvent({
    required this.id,
    required this.matchId,
    required this.seq,
    required this.ts,
    required this.type,
    this.actorId,
    this.side,
    this.delta = 0,
    this.targetEventId,
    this.payload,
  });

  final String id;
  final String matchId;
  final int seq;
  final int ts;
  final ScoreEventType type;
  final String? actorId;
  final int? side;
  final int delta;
  final String? targetEventId;

  /// Extra data: for `round` -> {"deltas": [..], "label": "..."}.
  final Map<String, dynamic>? payload;

  ScoreEvent copyWith({int? seq, int? ts}) => ScoreEvent(
    id: id,
    matchId: matchId,
    seq: seq ?? this.seq,
    ts: ts ?? this.ts,
    type: type,
    actorId: actorId,
    side: side,
    delta: delta,
    targetEventId: targetEventId,
    payload: payload,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'match_id': matchId,
    'seq': seq,
    'ts': ts,
    'actor_id': actorId,
    'type': type.name,
    'side': side,
    'delta': delta,
    'target_event_id': targetEventId,
    'payload': payload == null ? null : jsonEncode(payload),
  };

  factory ScoreEvent.fromMap(Map<String, Object?> m) {
    final t = m['type'];
    Map<String, dynamic>? payload;
    final raw = m['payload'];
    if (raw is String && raw.isNotEmpty) {
      try {
        final v = jsonDecode(raw);
        if (v is Map<String, dynamic>) payload = v;
      } catch (_) {}
    }
    return ScoreEvent(
      id: m['id'] as String,
      matchId: m['match_id'] as String,
      seq: m['seq'] as int,
      ts: m['ts'] as int,
      actorId: m['actor_id'] as String?,
      type: ScoreEventType.values.firstWhere(
        (e) => e.name == t,
        orElse: () => ScoreEventType.point,
      ),
      side: m['side'] as int?,
      delta: (m['delta'] as int?) ?? 0,
      targetEventId: m['target_event_id'] as String?,
      payload: payload,
    );
  }
}

class EventLog {
  static Set<String> voidedIds(List<ScoreEvent> events) => {
    for (final e in events)
      if (e.type == ScoreEventType.undo && e.targetEventId != null)
        e.targetEventId!,
  };

  /// Actions that are not undone, oldest first. The last one is what Undo cancels.
  static List<ScoreEvent> activeActions(List<ScoreEvent> events) {
    final v = voidedIds(events);
    final list = events
        .where((e) => e.type != ScoreEventType.undo && !v.contains(e.id))
        .toList();
    list.sort((a, b) => a.seq.compareTo(b.seq));
    return list;
  }
}
