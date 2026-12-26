import 'dart:convert';
import 'dart:io';

import 'package:gundiness/core/engine/rounds.dart';
import 'package:gundiness/core/engine/score_event.dart';
import 'package:gundiness/core/utilities/name_rules.dart';
import 'package:gundiness/core/utilities/security.dart';
import 'package:gundiness/shared/models/models.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

const _uuid = Uuid();

class AuthException implements Exception {
  AuthException(this.message);
  final String message;
}

/// Local accounts (this device only). Phase 4 moves authentication to
/// Firebase Auth; the UI-facing API below stays the same.
class AuthRepository {
  AuthRepository(this._db, this._prefs);

  final Database _db;
  final SharedPreferences _prefs;
  static const _sessionKey = 'session_user_id';

  Future<UserAccount?> loadSession() async {
    final id = _prefs.getString(_sessionKey);
    if (id == null) return null;
    final a = await loadAccount(id);
    if (a == null) await _prefs.remove(_sessionKey);
    return a;
  }

  Future<UserAccount?> loadAccount(String userId) async {
    final u = await _db.query(
      'users',
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (u.isEmpty) return null;
    final p = await _db.query(
      'players',
      where: 'id = ?',
      whereArgs: [u.first['player_id']],
      limit: 1,
    );
    if (p.isEmpty) return null;
    return UserAccount(
      id: userId,
      username: u.first['username'] as String,
      createdAt: u.first['created_at'] as int,
      player: Player.fromMap(p.first),
    );
  }

  Future<UserAccount> register({
    required String username,
    required String password,
    required String name,
    required String animal,
  }) async {
    final uname = username.trim().toLowerCase();
    final err = validateUsername(uname) ?? validatePassword(password);
    if (err != null) throw AuthException(err);
    final exists = await _db.query(
      'users',
      columns: ['id'],
      where: 'username = ?',
      whereArgs: [uname],
      limit: 1,
    );
    if (exists.isNotEmpty) {
      throw AuthException('این نام کاربری قبلاً گرفته شده است');
    }
    final salt = generateSalt();
    final hash = await hashPassword(password, salt);
    final userId = _uuid.v4();
    final playerId = _uuid.v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction((txn) async {
      await txn.insert(
        'players',
        Player(
          id: playerId,
          ownerUserId: userId,
          name: sanitizeName(name),
          animal: animalByName(animal).name,
          isSelf: true,
          createdAt: now,
        ).toMap(),
      );
      await txn.insert('users', {
        'id': userId,
        'username': uname,
        'pass_hash': hash,
        'salt': salt,
        'player_id': playerId,
        'created_at': now,
      });
    });
    await _prefs.setString(_sessionKey, userId);
    return (await loadAccount(userId))!;
  }

  Future<UserAccount> login(String username, String password) async {
    final uname = username.trim().toLowerCase();
    final rows = await _db.query(
      'users',
      where: 'username = ?',
      whereArgs: [uname],
      limit: 1,
    );
    const bad = 'نام کاربری یا رمز عبور اشتباه است';
    if (rows.isEmpty) throw AuthException(bad);
    final hash = await hashPassword(password, rows.first['salt'] as String);
    if (!constantTimeEquals(hash, rows.first['pass_hash'] as String)) {
      throw AuthException(bad);
    }
    final id = rows.first['id'] as String;
    await _prefs.setString(_sessionKey, id);
    return (await loadAccount(id))!;
  }

  Future<void> logout() => _prefs.remove(_sessionKey);

  Future<void> changeUsername(String userId, String newUsername) async {
    final uname = newUsername.trim().toLowerCase();
    final err = validateUsername(uname);
    if (err != null) throw AuthException(err);
    final clash = await _db.query(
      'users',
      columns: ['id'],
      where: 'username = ? AND id != ?',
      whereArgs: [uname, userId],
      limit: 1,
    );
    if (clash.isNotEmpty) {
      throw AuthException('این نام کاربری قبلاً گرفته شده است');
    }
    await _db.update(
      'users',
      {'username': uname},
      where: 'id = ?',
      whereArgs: [userId],
    );
  }

  Future<void> _verify(String userId, String password) async {
    final rows = await _db.query(
      'users',
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (rows.isEmpty) throw AuthException('حساب پیدا نشد');
    final hash = await hashPassword(password, rows.first['salt'] as String);
    if (!constantTimeEquals(hash, rows.first['pass_hash'] as String)) {
      throw AuthException('رمز عبور فعلی اشتباه است');
    }
  }

  Future<void> changePassword(
    String userId,
    String oldPassword,
    String newPassword,
  ) async {
    await _verify(userId, oldPassword);
    final err = validatePassword(newPassword);
    if (err != null) throw AuthException(err);
    final salt = generateSalt();
    final hash = await hashPassword(newPassword, salt);
    await _db.update(
      'users',
      {'pass_hash': hash, 'salt': salt},
      where: 'id = ?',
      whereArgs: [userId],
    );
  }

  /// Permanently removes the account and everything it owns.
  Future<void> deleteAccount(String userId, String password) async {
    await _verify(userId, password);
    final photos = await _db.query(
      'players',
      columns: ['photo_path'],
      where: 'owner_user_id = ? AND photo_path IS NOT NULL',
      whereArgs: [userId],
    );
    await _db.transaction((txn) async {
      const own = '(SELECT id FROM matches WHERE owner_user_id = ?)';
      await txn.rawDelete('DELETE FROM score_events WHERE match_id IN $own', [
        userId,
      ]);
      await txn.rawDelete(
        'DELETE FROM match_participants WHERE match_id IN $own',
        [userId],
      );
      await txn.delete(
        'matches',
        where: 'owner_user_id = ?',
        whereArgs: [userId],
      );
      await txn.rawDelete(
        'DELETE FROM team_members WHERE team_id IN (SELECT id FROM teams WHERE owner_user_id = ?)',
        [userId],
      );
      await txn.delete(
        'teams',
        where: 'owner_user_id = ?',
        whereArgs: [userId],
      );
      await txn.delete(
        'custom_games',
        where: 'owner_user_id = ?',
        whereArgs: [userId],
      );
      await txn.delete(
        'players',
        where: 'owner_user_id = ?',
        whereArgs: [userId],
      );
      await txn.delete('users', where: 'id = ?', whereArgs: [userId]);
    });
    for (final r in photos) {
      try {
        final f = File(r['photo_path'] as String);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    await _prefs.remove(_sessionKey);
  }
}

class PlayerRepository {
  PlayerRepository(this._db);
  final Database _db;

  Future<List<Player>> listPlayers(String ownerId) async {
    final rows = await _db.query(
      'players',
      where: 'owner_user_id = ?',
      whereArgs: [ownerId],
      orderBy: 'is_self DESC, created_at ASC',
    );
    return rows.map(Player.fromMap).toList();
  }

  Future<Player> createPlayer({
    required String ownerUserId,
    required String name,
    required String animal,
    String? photoPath,
  }) async {
    final p = Player(
      id: _uuid.v4(),
      ownerUserId: ownerUserId,
      name: sanitizeName(name),
      animal: animalByName(animal).name,
      photoPath: photoPath,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _db.insert('players', p.toMap());
    return p;
  }

  Future<void> updatePlayer(Player p) => _db.update(
    'players',
    {
      'name': sanitizeName(p.name),
      'animal': animalByName(p.animal).name,
      'photo_path': p.photoPath,
    },
    where: 'id = ?',
    whereArgs: [p.id],
  );

  Future<void> deletePlayer(String id) => _db.transaction((txn) async {
    await txn.update(
      'match_participants',
      {'player_id': null},
      where: 'player_id = ?',
      whereArgs: [id],
    );
    await txn.delete('team_members', where: 'player_id = ?', whereArgs: [id]);
    await txn.delete(
      'players',
      where: 'id = ? AND is_self = 0',
      whereArgs: [id],
    );
  });

  Future<List<Team>> listTeams(String ownerId) async {
    final teams = await _db.query(
      'teams',
      where: 'owner_user_id = ?',
      whereArgs: [ownerId],
      orderBy: 'created_at ASC',
    );
    final members = await _db.rawQuery(
      'SELECT tm.team_id, tm.player_id FROM team_members tm JOIN teams t ON t.id = tm.team_id WHERE t.owner_user_id = ?',
      [ownerId],
    );
    final by = <String, List<String>>{};
    for (final m in members) {
      by
          .putIfAbsent(m['team_id'] as String, () => [])
          .add(m['player_id'] as String);
    }
    return teams
        .map(
          (t) => Team(
            id: t['id'] as String,
            ownerUserId: ownerId,
            name: t['name'] as String,
            memberIds: by[t['id']] ?? const [],
          ),
        )
        .toList();
  }

  Future<void> saveTeam(Team t) => _db.transaction((txn) async {
    await txn.insert('teams', {
      'id': t.id,
      'owner_user_id': t.ownerUserId,
      'name': sanitizeName(t.name),
      'created_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    await txn.update(
      'teams',
      {'name': sanitizeName(t.name)},
      where: 'id = ?',
      whereArgs: [t.id],
    );
    await txn.delete('team_members', where: 'team_id = ?', whereArgs: [t.id]);
    for (final pid in t.memberIds) {
      await txn.insert('team_members', {'team_id': t.id, 'player_id': pid});
    }
  });

  Future<void> deleteTeam(String id) => _db.transaction((txn) async {
    await txn.delete('team_members', where: 'team_id = ?', whereArgs: [id]);
    await txn.delete('teams', where: 'id = ?', whereArgs: [id]);
  });

  static String newId() => _uuid.v4();
}

class MatchRepository {
  MatchRepository(this._db);
  final Database _db;

  Future<MatchRecord> createMatch({
    required String ownerUserId,
    required String gameType,
    required Map<String, dynamic> config,
    required List<MatchSide> sides,
    String? roomId,
    bool isHost = false,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction((txn) async {
      await txn.insert('matches', {
        'id': id,
        'owner_user_id': ownerUserId,
        'game_type': gameType,
        'config': jsonEncode(config),
        'status': 'active',
        'started_at': now,
        'summary': '{}',
        'room_id': roomId,
        'is_host': isHost ? 1 : 0,
      });
      for (final s in sides) {
        for (final p in s.players) {
          await txn.insert('match_participants', {
            'id': _uuid.v4(),
            'match_id': id,
            'side_index': s.index,
            'side_name': s.name,
            'player_id': p.playerId,
            'player_name': p.name,
            'animal': p.animal,
            'photo_path': p.photoPath,
          });
        }
      }
    });
    return (await getMatch(id))!;
  }

  List<MatchRecord> _build(
    List<Map<String, Object?>> matchRows,
    List<Map<String, Object?>> parts,
  ) {
    final by = <String, List<Map<String, Object?>>>{};
    for (final r in parts) {
      by.putIfAbsent(r['match_id'] as String, () => []).add(r);
    }
    return matchRows.map((m) {
      final rows = by[m['id']] ?? const <Map<String, Object?>>[];
      final sideMap = <int, List<Map<String, Object?>>>{};
      for (final r in rows) {
        sideMap.putIfAbsent(r['side_index'] as int, () => []).add(r);
      }
      final idx = sideMap.keys.toList()..sort();
      final sides = [
        for (final i in idx)
          MatchSide(
            index: i,
            name: sideMap[i]!.first['side_name'] as String,
            players: [
              for (final r in sideMap[i]!)
                MatchPlayer(
                  playerId: r['player_id'] as String?,
                  name: r['player_name'] as String,
                  animal: r['animal'] as String,
                  photoPath: r['photo_path'] as String?,
                ),
            ],
          ),
      ];
      Map<String, dynamic> decode(Object? raw) {
        try {
          final v = jsonDecode((raw as String?) ?? '{}');
          return v is Map<String, dynamic> ? v : <String, dynamic>{};
        } catch (_) {
          return <String, dynamic>{};
        }
      }

      return MatchRecord(
        id: m['id'] as String,
        gameType: m['game_type'] as String,
        status: m['status'] as String,
        config: decode(m['config']),
        startedAt: m['started_at'] as int,
        endedAt: m['ended_at'] as int?,
        winnerSide: m['winner_side'] as int?,
        summary: decode(m['summary']),
        sides: sides,
        roomId: m['room_id'] as String?,
        isHost: (m['is_host'] as int? ?? 0) == 1,
      );
    }).toList();
  }

  Future<MatchRecord?> getMatch(String id) async {
    final m = await _db.query(
      'matches',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (m.isEmpty) return null;
    final parts = await _db.query(
      'match_participants',
      where: 'match_id = ?',
      whereArgs: [id],
    );
    return _build(m, parts).first;
  }

  Future<List<MatchRecord>> listMatches(String ownerId) async {
    final m = await _db.query(
      'matches',
      where: 'owner_user_id = ?',
      whereArgs: [ownerId],
      orderBy: 'started_at DESC',
    );
    final parts = await _db.rawQuery(
      'SELECT mp.* FROM match_participants mp JOIN matches m ON m.id = mp.match_id WHERE m.owner_user_id = ?',
      [ownerId],
    );
    return _build(m, parts);
  }

  /// The local copy of an online match (one per account and room).
  Future<MatchRecord?> findByRoom(String ownerId, String roomId) async {
    final m = await _db.query(
      'matches',
      columns: ['id'],
      where: 'owner_user_id = ? AND room_id = ?',
      whereArgs: [ownerId, roomId],
      limit: 1,
    );
    if (m.isEmpty) return null;
    return getMatch(m.first['id'] as String);
  }

  /// Replaces the stored events of a match with [events] (used to mirror the
  /// ordered event list of an online match into the offline history).
  Future<void> replaceEvents(String matchId, List<ScoreEvent> events) =>
      _db.transaction((txn) async {
        await txn.delete(
          'score_events',
          where: 'match_id = ?',
          whereArgs: [matchId],
        );
        final batch = txn.batch();
        for (final e in events) {
          batch.insert(
            'score_events',
            e.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });

  Future<List<ScoreEvent>> events(String matchId) async {
    final rows = await _db.query(
      'score_events',
      where: 'match_id = ?',
      whereArgs: [matchId],
      orderBy: 'seq ASC',
    );
    return rows.map(ScoreEvent.fromMap).toList();
  }

  /// Idempotent: a duplicate event id is ignored.
  Future<void> insertEvent(ScoreEvent e) => _db.insert(
    'score_events',
    e.toMap(),
    conflictAlgorithm: ConflictAlgorithm.ignore,
  );

  Future<void> finishMatch(
    String id,
    int winnerSide,
    Map<String, dynamic> summary,
  ) {
    return _db.update(
      'matches',
      {
        'status': 'finished',
        'ended_at': DateTime.now().millisecondsSinceEpoch,
        'winner_side': winnerSide,
        'summary': jsonEncode(summary),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Live totals for round-based games while the match is in progress.
  Future<void> updateSummary(String id, Map<String, dynamic> summary) =>
      _db.update(
        'matches',
        {'summary': jsonEncode(summary)},
        where: 'id = ?',
        whereArgs: [id],
      );

  Future<void> reopenMatch(String id) => _db.update(
    'matches',
    {
      'status': 'active',
      'ended_at': null,
      'winner_side': null,
      'summary': '{}',
    },
    where: 'id = ?',
    whereArgs: [id],
  );

  Future<void> deleteMatch(String id) => _db.transaction((txn) async {
    await txn.delete('score_events', where: 'match_id = ?', whereArgs: [id]);
    await txn.delete(
      'match_participants',
      where: 'match_id = ?',
      whereArgs: [id],
    );
    await txn.delete('matches', where: 'id = ?', whereArgs: [id]);
  });
}

/// Saved rule sets for the custom game.
class CustomGameRepository {
  CustomGameRepository(this._db);
  final Database _db;

  Future<List<CustomGame>> list(String ownerId) async {
    final rows = await _db.query(
      'custom_games',
      where: 'owner_user_id = ?',
      whereArgs: [ownerId],
      orderBy: 'created_at ASC',
    );
    final out = <CustomGame>[];
    for (final r in rows) {
      try {
        final cfg = jsonDecode(r['config'] as String) as Map<String, dynamic>;
        out.add(
          CustomGame(
            id: r['id'] as String,
            name: r['name'] as String,
            config: RoundsConfig.fromJson(cfg),
          ),
        );
      } catch (_) {}
    }
    return out;
  }

  /// Saves (or updates when [id] exists) and returns the stored id.
  Future<String> save({
    String? id,
    required String ownerUserId,
    required String name,
    required RoundsConfig config,
  }) async {
    final clean = sanitizeName(name, maxRunes: 30);
    final cfg = jsonEncode(config.copyWith(title: clean).toJson());
    if (id != null) {
      final n = await _db.update(
        'custom_games',
        {'name': clean, 'config': cfg},
        where: 'id = ? AND owner_user_id = ?',
        whereArgs: [id, ownerUserId],
      );
      if (n > 0) return id;
    }
    final newId = _uuid.v4();
    await _db.insert('custom_games', {
      'id': newId,
      'owner_user_id': ownerUserId,
      'name': clean,
      'config': cfg,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
    return newId;
  }

  Future<void> delete(String id) =>
      _db.delete('custom_games', where: 'id = ?', whereArgs: [id]);
}
