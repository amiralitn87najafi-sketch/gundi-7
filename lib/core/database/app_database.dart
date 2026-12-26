import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Local SQLite database (offline-first). Schema v1.
/// Phase 4/5 will add: rooms, connection_sessions (see docs/ARCHITECTURE.md).
class AppDatabase {
  static Future<Database> open() async {
    final dir = await getDatabasesPath();
    return openDatabase(
      p.join(dir, 'scorehub.db'),
      version: 3,
      onCreate: _create,
      onUpgrade: _upgrade,
    );
  }

  static const _customGamesSql = '''
CREATE TABLE custom_games(
  id TEXT PRIMARY KEY,
  owner_user_id TEXT NOT NULL,
  name TEXT NOT NULL,
  config TEXT NOT NULL,
  created_at INTEGER NOT NULL
)''';

  /// v1 -> v2 (Phase 2): round events + custom rule sets.
  /// v2 -> v3 (Phase 4): online rooms (matches.room_id / is_host).
  static Future<void> _upgrade(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE score_events ADD COLUMN payload TEXT');
      await db.execute(_customGamesSql);
      await db.execute(
        'CREATE INDEX idx_custom_owner ON custom_games(owner_user_id)',
      );
    }
    if (oldVersion < 3) {
      await db.execute('ALTER TABLE matches ADD COLUMN room_id TEXT');
      await db.execute(
        'ALTER TABLE matches ADD COLUMN is_host INTEGER NOT NULL DEFAULT 0',
      );
    }
  }

  static Future<void> _create(Database db, int version) async {
    final batch = db.batch();
    batch.execute('''
CREATE TABLE users(
  id TEXT PRIMARY KEY,
  username TEXT NOT NULL UNIQUE,
  pass_hash TEXT NOT NULL,
  salt TEXT NOT NULL,
  player_id TEXT NOT NULL,
  created_at INTEGER NOT NULL
)''');
    batch.execute('''
CREATE TABLE players(
  id TEXT PRIMARY KEY,
  owner_user_id TEXT NOT NULL,
  name TEXT NOT NULL,
  animal TEXT NOT NULL,
  photo_path TEXT,
  is_self INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
)''');
    batch.execute('''
CREATE TABLE teams(
  id TEXT PRIMARY KEY,
  owner_user_id TEXT NOT NULL,
  name TEXT NOT NULL,
  created_at INTEGER NOT NULL
)''');
    batch.execute('''
CREATE TABLE team_members(
  team_id TEXT NOT NULL,
  player_id TEXT NOT NULL,
  PRIMARY KEY(team_id, player_id)
)''');
    batch.execute('''
CREATE TABLE matches(
  id TEXT PRIMARY KEY,
  owner_user_id TEXT NOT NULL,
  game_type TEXT NOT NULL,
  config TEXT NOT NULL,
  status TEXT NOT NULL,
  started_at INTEGER NOT NULL,
  ended_at INTEGER,
  winner_side INTEGER,
  summary TEXT NOT NULL DEFAULT '{}',
  room_id TEXT,
  is_host INTEGER NOT NULL DEFAULT 0
)''');
    batch.execute('''
CREATE TABLE match_participants(
  id TEXT PRIMARY KEY,
  match_id TEXT NOT NULL,
  side_index INTEGER NOT NULL,
  side_name TEXT NOT NULL,
  player_id TEXT,
  player_name TEXT NOT NULL,
  animal TEXT NOT NULL,
  photo_path TEXT
)''');
    batch.execute('''
CREATE TABLE score_events(
  id TEXT PRIMARY KEY,
  match_id TEXT NOT NULL,
  seq INTEGER NOT NULL,
  ts INTEGER NOT NULL,
  actor_id TEXT,
  type TEXT NOT NULL,
  side INTEGER,
  delta INTEGER NOT NULL DEFAULT 0,
  target_event_id TEXT,
  payload TEXT,
  UNIQUE(match_id, seq)
)''');
    batch.execute(_customGamesSql);
    batch.execute(
      'CREATE INDEX idx_custom_owner ON custom_games(owner_user_id)',
    );
    batch.execute('CREATE INDEX idx_players_owner ON players(owner_user_id)');
    batch.execute(
      'CREATE INDEX idx_matches_owner ON matches(owner_user_id, started_at DESC)',
    );
    batch.execute(
      'CREATE INDEX idx_participants_match ON match_participants(match_id)',
    );
    batch.execute(
      'CREATE INDEX idx_events_match ON score_events(match_id, seq)',
    );
    await batch.commit(noResult: true);
  }
}
