import 'package:gundiness/core/engine/games.dart';
import 'package:gundiness/core/engine/pingpong.dart';
import 'package:gundiness/core/engine/rounds.dart';
import 'package:gundiness/core/utilities/name_rules.dart';

class Player {
  const Player({
    required this.id,
    required this.ownerUserId,
    required this.name,
    required this.animal,
    required this.createdAt,
    this.photoPath,
    this.isSelf = false,
  });

  final String id;
  final String ownerUserId;
  final String name;
  final String animal;
  final String? photoPath;
  final bool isSelf;
  final int createdAt;

  String get displayName => composeDisplayName(name, animal);
  Animal get animalInfo => animalByName(animal);

  Player copyWith({
    String? name,
    String? animal,
    String? photoPath,
    bool clearPhoto = false,
  }) => Player(
    id: id,
    ownerUserId: ownerUserId,
    name: name ?? this.name,
    animal: animal ?? this.animal,
    photoPath: clearPhoto ? null : (photoPath ?? this.photoPath),
    isSelf: isSelf,
    createdAt: createdAt,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'owner_user_id': ownerUserId,
    'name': name,
    'animal': animal,
    'photo_path': photoPath,
    'is_self': isSelf ? 1 : 0,
    'created_at': createdAt,
  };

  factory Player.fromMap(Map<String, Object?> m) => Player(
    id: m['id'] as String,
    ownerUserId: m['owner_user_id'] as String,
    name: m['name'] as String,
    animal: m['animal'] as String,
    photoPath: m['photo_path'] as String?,
    isSelf: (m['is_self'] as int? ?? 0) == 1,
    createdAt: m['created_at'] as int,
  );
}

class UserAccount {
  const UserAccount({
    required this.id,
    required this.username,
    required this.createdAt,
    required this.player,
  });

  final String id;
  final String username;
  final int createdAt;
  final Player player;
}

class Team {
  const Team({
    required this.id,
    required this.ownerUserId,
    required this.name,
    required this.memberIds,
  });

  final String id;
  final String ownerUserId;
  final String name;
  final List<String> memberIds;
}

/// Snapshot of a player inside a match (history stays correct even if the
/// profile is edited or deleted later).
class MatchPlayer {
  const MatchPlayer({
    required this.name,
    required this.animal,
    this.playerId,
    this.photoPath,
  });

  factory MatchPlayer.fromPlayer(Player p) => MatchPlayer(
    playerId: p.id,
    name: p.name,
    animal: p.animal,
    photoPath: p.photoPath,
  );

  final String? playerId;
  final String name;
  final String animal;
  final String? photoPath;

  String get displayName => composeDisplayName(name, animal);
}

class MatchSide {
  const MatchSide({
    required this.index,
    required this.name,
    required this.players,
  });

  final int index;
  final String name;
  final List<MatchPlayer> players;
}

class MatchRecord {
  const MatchRecord({
    required this.id,
    required this.gameType,
    required this.status,
    required this.config,
    required this.startedAt,
    required this.summary,
    required this.sides,
    this.endedAt,
    this.winnerSide,
    this.roomId,
    this.isHost = false,
  });

  final String id;
  final String gameType;
  final String status;
  final String? roomId;
  final bool isHost;
  bool get isOnline => roomId != null;
  final Map<String, dynamic> config;
  final int startedAt;
  final int? endedAt;
  final int? winnerSide;
  final Map<String, dynamic> summary;
  final List<MatchSide> sides;

  bool get finished => status == 'finished';
  DateTime get startedDate => DateTime.fromMillisecondsSinceEpoch(startedAt);
  PingPongConfig get pingPongConfig => PingPongConfig.fromJson(config);
  RoundsConfig get roundsConfig => RoundsConfig.fromJson(config);
  GameDefinition get game => gameById(gameType);
  bool get isPingPong => game.family == 'pingpong';

  /// Display title (custom games use the name chosen by the user).
  String get title {
    if (gameType == 'custom') {
      final t = config['title'];
      if (t is String && t.trim().isNotEmpty) return t;
    }
    return game.title;
  }

  /// Totals of a rounds game (stored in the summary; live while in progress).
  List<int> get totals {
    final raw = summary['totals'];
    if (raw is List && raw.length == sides.length) {
      return raw.map<int>((x) => (x as num).toInt()).toList();
    }
    return List<int>.filled(sides.length, 0);
  }

  /// Numbers shown next to the sides: sets won (ping-pong) or totals (rounds).
  List<int> get scoreLine => isPingPong
      ? [
          ...setsWon,
          ...List<int>.filled(sides.length > 2 ? sides.length - 2 : 0, 0),
        ]
      : totals;

  List<List<int>> get sets {
    final raw = summary['sets'];
    if (raw is! List) return const [];
    return raw
        .map<List<int>>((e) => (e as List).map<int>((x) => x as int).toList())
        .toList();
  }

  List<int> get setsWon {
    final raw = summary['setsWon'];
    if (raw is List && raw.length == 2) {
      return [raw[0] as int, raw[1] as int];
    }
    return const [0, 0];
  }

  int? sideOf(String? playerId) {
    if (playerId == null) return null;
    for (final s in sides) {
      for (final p in s.players) {
        if (p.playerId == playerId) return s.index;
      }
    }
    return null;
  }
}

class GameStat {
  int played = 0;
  int wins = 0;
  int get losses => played - wins;
}

class PlayerStats {
  const PlayerStats({
    required this.played,
    required this.wins,
    required this.byGame,
  });

  final int played;
  final int wins;
  final Map<String, GameStat> byGame;
  int get losses => played - wins;
}

PlayerStats computeStats(Iterable<MatchRecord> matches, String playerId) {
  final by = <String, GameStat>{};
  var played = 0;
  var wins = 0;
  for (final m in matches) {
    if (!m.finished || m.winnerSide == null) continue;
    final side = m.sideOf(playerId);
    if (side == null) continue;
    played++;
    final win = side == m.winnerSide;
    if (win) wins++;
    final g = by.putIfAbsent(m.gameType, () => GameStat());
    g.played++;
    if (win) g.wins++;
  }
  return PlayerStats(played: played, wins: wins, byGame: by);
}

/// A saved rule set for the custom game.
class CustomGame {
  const CustomGame({
    required this.id,
    required this.name,
    required this.config,
  });
  final String id;
  final String name;
  final RoundsConfig config;
}

/// Win/loss streaks of a player over finished matches (oldest -> newest).
class Streaks {
  const Streaks({
    required this.current,
    required this.currentIsWin,
    required this.bestWin,
  });
  final int current;
  final bool currentIsWin;
  final int bestWin;
}

Streaks computeStreaks(Iterable<MatchRecord> matches, String playerId) {
  final mine =
      matches
          .where(
            (m) =>
                m.finished &&
                m.winnerSide != null &&
                m.sideOf(playerId) != null,
          )
          .toList()
        ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  var current = 0;
  var currentIsWin = false;
  var bestWin = 0;
  var winRun = 0;
  for (final m in mine) {
    final win = m.sideOf(playerId) == m.winnerSide;
    if (current > 0 && currentIsWin == win) {
      current++;
    } else {
      current = 1;
      currentIsWin = win;
    }
    winRun = win ? winRun + 1 : 0;
    if (winRun > bestWin) bestWin = winRun;
  }
  return Streaks(
    current: current,
    currentIsWin: currentIsWin,
    bestWin: bestWin,
  );
}

class HeadToHead {
  HeadToHead(this.opponentId, this.name);
  final String opponentId;
  String name;
  int wins = 0;
  int losses = 0;
  int get played => wins + losses;
}

/// Results of [playerId] against every opponent (by profile id) they faced.
List<HeadToHead> computeHeadToHead(
  Iterable<MatchRecord> matches,
  String playerId,
) {
  final by = <String, HeadToHead>{};
  for (final m in matches) {
    if (!m.finished || m.winnerSide == null) continue;
    final mine = m.sideOf(playerId);
    if (mine == null) continue;
    final win = mine == m.winnerSide;
    for (final s in m.sides) {
      if (s.index == mine) continue;
      for (final p in s.players) {
        final id = p.playerId;
        if (id == null) continue;
        final h = by.putIfAbsent(id, () => HeadToHead(id, p.displayName));
        h.name = p.displayName;
        if (win) {
          h.wins++;
        } else {
          h.losses++;
        }
      }
    }
  }
  final list = by.values.toList()
    ..sort((a, b) {
      final c = b.played.compareTo(a.played);
      return c != 0 ? c : a.name.compareTo(b.name);
    });
  return list;
}

class LeaderRow {
  const LeaderRow(this.player, this.played, this.wins);
  final Player player;
  final int played;
  final int wins;
  int get losses => played - wins;
  double get winRate => played == 0 ? 0 : wins / played;
}

/// Leaderboard of all saved players (optionally for one game only).
List<LeaderRow> computeLeaderboard(
  Iterable<MatchRecord> matches,
  List<Player> players, {
  String? gameType,
}) {
  final list = gameType == null
      ? matches.toList()
      : matches.where((m) => m.gameType == gameType).toList();
  final rows = [
    for (final p in players)
      () {
        final s = computeStats(list, p.id);
        return LeaderRow(p, s.played, s.wins);
      }(),
  ];
  rows.sort((a, b) {
    var c = b.wins.compareTo(a.wins);
    if (c != 0) return c;
    c = b.winRate.compareTo(a.winRate);
    if (c != 0) return c;
    c = b.played.compareTo(a.played);
    return c != 0 ? c : a.player.displayName.compareTo(b.player.displayName);
  });
  return rows;
}

/// Matches started within the last [days] days (null = all).
List<MatchRecord> filterByDays(
  List<MatchRecord> all,
  int? days, {
  DateTime? now,
}) {
  if (days == null) return all;
  final n = now ?? DateTime.now();
  final from = DateTime(
    n.year,
    n.month,
    n.day,
  ).subtract(Duration(days: days - 1));
  return all.where((m) => !m.startedDate.isBefore(from)).toList();
}
