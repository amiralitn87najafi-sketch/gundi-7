import 'package:gundiness/core/engine/score_event.dart';

class PingPongConfig {
  const PingPongConfig({
    this.bestOf = 3,
    this.pointsPerSet = 11,
    this.winByTwo = true,
  });

  final int bestOf;
  final int pointsPerSet;
  final bool winByTwo;

  int get setsToWin => bestOf ~/ 2 + 1;

  Map<String, dynamic> toJson() => {
    'bestOf': bestOf,
    'pointsPerSet': pointsPerSet,
    'winByTwo': winByTwo,
  };

  factory PingPongConfig.fromJson(Map<String, dynamic> j) => PingPongConfig(
    bestOf: (j['bestOf'] as int?) ?? 3,
    pointsPerSet: (j['pointsPerSet'] as int?) ?? 11,
    winByTwo: (j['winByTwo'] as bool?) ?? true,
  );
}

class TimelineEntry {
  const TimelineEntry({
    required this.event,
    required this.voided,
    required this.setNumber,
    this.scoreAfter,
    this.endedSet = false,
  });

  final ScoreEvent event;
  final bool voided;
  final int setNumber;
  final List<int>? scoreAfter;
  final bool endedSet;
}

class PingPongState {
  const PingPongState({
    required this.finishedSets,
    required this.current,
    required this.setsWon,
    required this.winner,
    required this.timeline,
  });

  final List<List<int>> finishedSets;
  final List<int> current;
  final List<int> setsWon;
  final int? winner;
  final List<TimelineEntry> timeline;

  bool get finished => winner != null;
  int get currentSetNumber => finishedSets.length + 1;
}

class PingPongEngine {
  static Set<String> voidedIds(List<ScoreEvent> events) => {
    for (final e in events)
      if (e.type == ScoreEventType.undo && e.targetEventId != null)
        e.targetEventId!,
  };

  /// Point events that are not undone, in order.
  static List<ScoreEvent> activePoints(List<ScoreEvent> events) {
    final v = voidedIds(events);
    final list = events
        .where((e) => e.type == ScoreEventType.point && !v.contains(e.id))
        .toList();
    list.sort((a, b) => a.seq.compareTo(b.seq));
    return list;
  }

  static bool _setOver(PingPongConfig c, int mine, int other) {
    if (mine < c.pointsPerSet) return false;
    return !c.winByTwo || mine - other >= 2;
  }

  static bool canDecrement(PingPongState s, int side) =>
      !s.finished && s.current[side] > 0;

  static PingPongState replay(PingPongConfig c, List<ScoreEvent> events) {
    final sorted = [...events]..sort((a, b) => a.seq.compareTo(b.seq));
    final voided = voidedIds(sorted);
    final cur = <int>[0, 0];
    final sets = <List<int>>[];
    final won = <int>[0, 0];
    final entries = <TimelineEntry>[];
    int? winner;

    for (final e in sorted) {
      final setNo = sets.length + 1;
      if (e.type == ScoreEventType.undo) {
        entries.add(TimelineEntry(event: e, voided: false, setNumber: setNo));
        continue;
      }
      if (voided.contains(e.id)) {
        entries.add(TimelineEntry(event: e, voided: true, setNumber: setNo));
        continue;
      }
      if (winner != null) continue; // events after the match ended are ignored
      final s = e.side;
      if (s == null || s < 0 || s > 1) continue;
      final next = cur[s] + e.delta;
      cur[s] = next < 0 ? 0 : next;
      var ended = false;
      if (e.delta > 0 && _setOver(c, cur[s], cur[1 - s])) {
        sets.add([cur[0], cur[1]]);
        won[s]++;
        cur[0] = 0;
        cur[1] = 0;
        ended = true;
        if (won[s] >= c.setsToWin) winner = s;
      }
      entries.add(
        TimelineEntry(
          event: e,
          voided: false,
          setNumber: setNo,
          scoreAfter: ended ? [...sets.last] : [cur[0], cur[1]],
          endedSet: ended,
        ),
      );
    }

    return PingPongState(
      finishedSets: sets,
      current: cur,
      setsWon: won,
      winner: winner,
      timeline: entries,
    );
  }
}
