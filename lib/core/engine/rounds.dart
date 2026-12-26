import 'package:gundiness/core/engine/score_event.dart';

class ResultType {
  const ResultType(this.label, this.points);
  final String label;
  final int points;

  Map<String, dynamic> toJson() => {'label': label, 'points': points};
  factory ResultType.fromJson(Map<String, dynamic> j) =>
      ResultType((j['label'] as String?) ?? '', (j['points'] as int?) ?? 0);
}

/// Rules for round-based games (Hokm, Chaharbarg/Pasur, Shelem, Backgammon, custom).
/// Entry styles:
///  - resultTypes not empty -> "winner + result type" (Hokm, Backgammon)
///  - contract == true      -> contract helper (Shelem)
///  - otherwise             -> free points per side (+ optional quick-add chips)
class RoundsConfig {
  const RoundsConfig({
    this.preset = 'custom',
    this.title,
    this.sideCount = 2,
    this.endMode = 'target',
    this.target = 100,
    this.roundsLimit = 10,
    this.lowerWins = false,
    this.allowNegative = true,
    this.resultTypes = const [],
    this.quickAdds = const [],
    this.contract = false,
    this.minBid = 100,
    this.maxBid = 165,
    this.bidStep = 5,
    this.totalPoints = 165,
    this.slamPoints = 330,
  });

  final String preset;
  final String? title;
  final int sideCount;

  /// 'target' | 'rounds' | 'manual'
  final String endMode;
  final int target;
  final int roundsLimit;
  final bool lowerWins;
  final bool allowNegative;
  final List<ResultType> resultTypes;
  final List<ResultType> quickAdds;
  final bool contract;
  final int minBid;
  final int maxBid;
  final int bidStep;
  final int totalPoints;
  final int slamPoints;

  String get entryStyle =>
      resultTypes.isNotEmpty ? 'winnerType' : (contract ? 'contract' : 'free');

  /// Defaults per game (Hokm 1/2/3 points to 7; Shelem bids 100-165, slam 330).
  /// Chaharbarg/Shelem targets and Backgammon target are editable defaults.
  factory RoundsConfig.forGame(String gameId) {
    switch (gameId) {
      case 'hokm':
        return const RoundsConfig(
          preset: 'hokm',
          sideCount: 2,
          target: 7,
          allowNegative: false,
          resultTypes: [
            ResultType('برد دست', 1),
            ResultType('کوت', 2),
            ResultType('کوت حاکم', 3),
          ],
        );
      case 'backgammon':
        return const RoundsConfig(
          preset: 'backgammon',
          sideCount: 2,
          target: 5,
          allowNegative: false,
          resultTypes: [ResultType('برد معمولی', 1), ResultType('مارس', 2)],
        );
      case 'shelem':
        return const RoundsConfig(
          preset: 'shelem',
          sideCount: 2,
          target: 1200,
          contract: true,
        );
      case 'chaharbarg':
        return const RoundsConfig(
          preset: 'chaharbarg',
          sideCount: 2,
          target: 100,
          quickAdds: [
            ResultType('خاج بیشتر', 7),
            ResultType('ده خشت', 3),
            ResultType('دوی خاج', 2),
            ResultType('آس', 1),
            ResultType('سرباز', 1),
            ResultType('سور', 5),
          ],
        );
      default:
        return const RoundsConfig(preset: 'custom', sideCount: 2, target: 100);
    }
  }

  RoundsConfig copyWith({
    String? title,
    int? sideCount,
    String? endMode,
    int? target,
    int? roundsLimit,
    bool? lowerWins,
    bool? allowNegative,
    List<ResultType>? resultTypes,
    int? slamPoints,
  }) => RoundsConfig(
    preset: preset,
    title: title ?? this.title,
    sideCount: sideCount ?? this.sideCount,
    endMode: endMode ?? this.endMode,
    target: target ?? this.target,
    roundsLimit: roundsLimit ?? this.roundsLimit,
    lowerWins: lowerWins ?? this.lowerWins,
    allowNegative: allowNegative ?? this.allowNegative,
    resultTypes: resultTypes ?? this.resultTypes,
    quickAdds: quickAdds,
    contract: contract,
    minBid: minBid,
    maxBid: maxBid,
    bidStep: bidStep,
    totalPoints: totalPoints,
    slamPoints: slamPoints ?? this.slamPoints,
  );

  Map<String, dynamic> toJson() => {
    'preset': preset,
    'title': title,
    'sideCount': sideCount,
    'endMode': endMode,
    'target': target,
    'roundsLimit': roundsLimit,
    'lowerWins': lowerWins,
    'allowNegative': allowNegative,
    'resultTypes': resultTypes.map((e) => e.toJson()).toList(),
    'quickAdds': quickAdds.map((e) => e.toJson()).toList(),
    'contract': contract,
    'minBid': minBid,
    'maxBid': maxBid,
    'bidStep': bidStep,
    'totalPoints': totalPoints,
    'slamPoints': slamPoints,
  };

  factory RoundsConfig.fromJson(Map<String, dynamic> j) {
    List<ResultType> list(Object? raw) => raw is List
        ? raw
              .whereType<Map<String, dynamic>>()
              .map(ResultType.fromJson)
              .toList()
        : const [];
    final side = (j['sideCount'] as int?) ?? 2;
    return RoundsConfig(
      preset: (j['preset'] as String?) ?? 'custom',
      title: j['title'] as String?,
      sideCount: side < 2 ? 2 : (side > 6 ? 6 : side),
      endMode: (j['endMode'] as String?) ?? 'target',
      target: (j['target'] as int?) ?? 100,
      roundsLimit: (j['roundsLimit'] as int?) ?? 10,
      lowerWins: (j['lowerWins'] as bool?) ?? false,
      allowNegative: (j['allowNegative'] as bool?) ?? true,
      resultTypes: list(j['resultTypes']),
      quickAdds: list(j['quickAdds']),
      contract: (j['contract'] as bool?) ?? false,
      minBid: (j['minBid'] as int?) ?? 100,
      maxBid: (j['maxBid'] as int?) ?? 165,
      bidStep: (j['bidStep'] as int?) ?? 5,
      totalPoints: (j['totalPoints'] as int?) ?? 165,
      slamPoints: (j['slamPoints'] as int?) ?? 330,
    );
  }
}

/// One line of the match log (round, manual finish, or an undo record).
class RoundEntry {
  const RoundEntry({
    required this.event,
    required this.kind,
    required this.voided,
    this.roundNumber,
    this.deltas,
    this.totalsAfter,
    this.label = '',
  });

  final ScoreEvent event;

  /// 'round' | 'finish' | 'undo'
  final String kind;
  final bool voided;
  final int? roundNumber;
  final List<int>? deltas;
  final List<int>? totalsAfter;
  final String label;
}

class RoundsState {
  const RoundsState({
    required this.totals,
    required this.roundsPlayed,
    required this.winner,
    required this.log,
  });

  final List<int> totals;
  final int roundsPlayed;
  final int? winner;
  final List<RoundEntry> log;

  bool get finished => winner != null;

  /// Counted rounds only (not undone), oldest first.
  List<RoundEntry> get rounds =>
      log.where((e) => e.kind == 'round' && !e.voided).toList();
}

class RoundsEngine {
  /// Index of the single best total (highest, or lowest if [RoundsConfig.lowerWins]);
  /// null when the best value is shared.
  static int? bestSide(RoundsConfig c, List<int> totals) {
    var best = totals.first;
    for (final t in totals) {
      if (c.lowerWins ? t < best : t > best) best = t;
    }
    final holders = <int>[
      for (var i = 0; i < totals.length; i++)
        if (totals[i] == best) i,
    ];
    return holders.length == 1 ? holders.first : null;
  }

  static int? _decide(RoundsConfig c, List<int> totals, int rounds) {
    switch (c.endMode) {
      case 'target':
        if (totals.any((t) => t >= c.target)) return bestSide(c, totals);
        return null;
      case 'rounds':
        if (rounds >= c.roundsLimit) return bestSide(c, totals);
        return null;
      default:
        return null;
    }
  }

  static bool canFinishManually(RoundsConfig c, RoundsState s) =>
      c.endMode == 'manual' &&
      !s.finished &&
      s.roundsPlayed > 0 &&
      bestSide(c, s.totals) != null;

  /// Deltas for "winner + type" entry: only [side] scores [points].
  static List<int> winnerDeltas(int sideCount, int side, int points) => [
    for (var i = 0; i < sideCount; i++) i == side ? points : 0,
  ];

  /// Shelem helper. Declarer scores what they made if the bid is met, otherwise
  /// loses the bid; opponents score what they made (total - declarer's points).
  /// Slam (all tricks): declarer gets [RoundsConfig.slamPoints], opponents 0.
  static List<int> contractDeltas(
    RoundsConfig c, {
    required int bidder,
    required int bid,
    required int made,
    required bool slam,
  }) {
    final out = List<int>.filled(c.sideCount, 0);
    if (slam) {
      out[bidder] = c.slamPoints;
      return out;
    }
    final m = made < 0 ? 0 : (made > c.totalPoints ? c.totalPoints : made);
    out[bidder] = m >= bid ? m : -bid;
    final other = c.totalPoints - m;
    for (var i = 0; i < out.length; i++) {
      if (i != bidder) out[i] = other;
    }
    return out;
  }

  static RoundsState replay(RoundsConfig c, List<ScoreEvent> events) {
    final sorted = [...events]..sort((a, b) => a.seq.compareTo(b.seq));
    final voided = EventLog.voidedIds(sorted);
    final totals = List<int>.filled(c.sideCount, 0);
    final log = <RoundEntry>[];
    var rounds = 0;
    int? winner;

    List<int>? deltasOf(ScoreEvent e) {
      final raw = e.payload?['deltas'];
      if (raw is! List || raw.length != c.sideCount) return null;
      return raw.map<int>((x) => (x as num).toInt()).toList();
    }

    String labelOf(ScoreEvent e) => (e.payload?['label'] as String?) ?? '';

    for (final e in sorted) {
      if (e.type == ScoreEventType.undo) {
        log.add(RoundEntry(event: e, kind: 'undo', voided: false));
        continue;
      }
      if (e.type != ScoreEventType.round && e.type != ScoreEventType.finish) {
        continue; // not a rounds-game event
      }
      final isRound = e.type == ScoreEventType.round;
      if (voided.contains(e.id)) {
        log.add(
          RoundEntry(
            event: e,
            kind: isRound ? 'round' : 'finish',
            voided: true,
            deltas: isRound ? deltasOf(e) : null,
            label: labelOf(e),
          ),
        );
        continue;
      }
      if (winner != null) continue; // ignored after the match ended
      if (isRound) {
        final d = deltasOf(e);
        if (d == null) continue;
        for (var i = 0; i < d.length; i++) {
          totals[i] += d[i];
        }
        rounds++;
        log.add(
          RoundEntry(
            event: e,
            kind: 'round',
            voided: false,
            roundNumber: rounds,
            deltas: d,
            totalsAfter: [...totals],
            label: labelOf(e),
          ),
        );
        winner = _decide(c, totals, rounds);
      } else {
        final w = bestSide(c, totals);
        log.add(
          RoundEntry(
            event: e,
            kind: 'finish',
            voided: false,
            totalsAfter: [...totals],
          ),
        );
        if (w != null && rounds > 0) winner = w;
      }
    }
    return RoundsState(
      totals: totals,
      roundsPlayed: rounds,
      winner: winner,
      log: log,
    );
  }
}
