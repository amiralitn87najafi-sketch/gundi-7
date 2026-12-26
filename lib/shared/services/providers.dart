import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/constants.dart';
import 'package:gundiness/core/networking/local_rooms.dart';
import 'package:gundiness/core/networking/online_config.dart';
import 'package:gundiness/core/networking/room_service.dart';
import 'package:gundiness/shared/models/models.dart';
import 'package:gundiness/shared/services/repositories.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

// Injected in main() after the database is opened.
final dbProvider = Provider<Database>((ref) => throw UnimplementedError());
final prefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError(),
);
final initialAccountProvider = Provider<UserAccount?>((ref) => null);

final authRepoProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(ref.read(dbProvider), ref.read(prefsProvider)),
);
final playerRepoProvider = Provider<PlayerRepository>(
  (ref) => PlayerRepository(ref.read(dbProvider)),
);
final matchRepoProvider = Provider<MatchRepository>(
  (ref) => MatchRepository(ref.read(dbProvider)),
);
final customGameRepoProvider = Provider<CustomGameRepository>(
  (ref) => CustomGameRepository(ref.read(dbProvider)),
);

class AuthController extends Notifier<UserAccount?> {
  @override
  UserAccount? build() => ref.read(initialAccountProvider);

  AuthRepository get _repo => ref.read(authRepoProvider);

  Future<String?> register({
    required String username,
    required String password,
    required String name,
    required String animal,
  }) async {
    try {
      state = await _repo.register(
        username: username,
        password: password,
        name: name,
        animal: animal,
      );
      return null;
    } on AuthException catch (e) {
      return e.message;
    } catch (_) {
      return 'خطای غیرمنتظره؛ دوباره تلاش کنید';
    }
  }

  Future<String?> login(String username, String password) async {
    try {
      state = await _repo.login(username, password);
      return null;
    } on AuthException catch (e) {
      return e.message;
    } catch (_) {
      return 'خطای غیرمنتظره؛ دوباره تلاش کنید';
    }
  }

  Future<void> logout() async {
    await _repo.logout();
    state = null;
  }

  Future<void> refresh() async {
    final a = state;
    if (a == null) return;
    state = await _repo.loadAccount(a.id);
  }

  Future<String?> changeUsername(String value) async {
    final a = state;
    if (a == null) return 'ابتدا وارد شوید';
    try {
      await _repo.changeUsername(a.id, value);
      await refresh();
      return null;
    } on AuthException catch (e) {
      return e.message;
    }
  }

  Future<String?> changePassword(String oldPw, String newPw) async {
    final a = state;
    if (a == null) return 'ابتدا وارد شوید';
    try {
      await _repo.changePassword(a.id, oldPw, newPw);
      return null;
    } on AuthException catch (e) {
      return e.message;
    }
  }

  Future<String?> deleteAccount(String password) async {
    final a = state;
    if (a == null) return 'ابتدا وارد شوید';
    try {
      await _repo.deleteAccount(a.id, password);
      state = null;
      return null;
    } on AuthException catch (e) {
      return e.message;
    }
  }
}

final authProvider = NotifierProvider<AuthController, UserAccount?>(
  AuthController.new,
);

class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final v = ref.read(prefsProvider).getString('theme_mode');
    return ThemeMode.values.firstWhere(
      (m) => m.name == v,
      orElse: () => ThemeMode.system,
    );
  }

  Future<void> setMode(ThemeMode m) async {
    state = m;
    await ref.read(prefsProvider).setString('theme_mode', m.name);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(
  ThemeModeController.new,
);

/// Editable creator intro (the spec asks for editable text, not invented bio).
class AboutTextController extends Notifier<String> {
  @override
  String build() =>
      ref.read(prefsProvider).getString('about_text') ?? AppInfo.defaultAbout;

  Future<void> setText(String v) async {
    final t = v.trim().isEmpty ? AppInfo.defaultAbout : v.trim();
    state = t;
    await ref.read(prefsProvider).setString('about_text', t);
  }
}

final aboutTextProvider = NotifierProvider<AboutTextController, String>(
  AboutTextController.new,
);

final playersProvider = FutureProvider.autoDispose<List<Player>>((ref) async {
  final u = ref.watch(authProvider);
  if (u == null) return const <Player>[];
  return ref.read(playerRepoProvider).listPlayers(u.id);
});

final teamsProvider = FutureProvider.autoDispose<List<Team>>((ref) async {
  final u = ref.watch(authProvider);
  if (u == null) return const <Team>[];
  return ref.read(playerRepoProvider).listTeams(u.id);
});

final matchesProvider = FutureProvider.autoDispose<List<MatchRecord>>((
  ref,
) async {
  final u = ref.watch(authProvider);
  if (u == null) return const <MatchRecord>[];
  return ref.read(matchRepoProvider).listMatches(u.id);
});

final customGamesProvider = FutureProvider.autoDispose<List<CustomGame>>((
  ref,
) async {
  final u = ref.watch(authProvider);
  if (u == null) return const <CustomGame>[];
  return ref.read(customGameRepoProvider).list(u.id);
});

/// Values bundled in assets/online_config.json (overridden in main()).
final defaultOnlineConfigProvider = Provider<OnlineConfig>(
  (ref) => const OnlineConfig(),
);

class OnlineConfigController extends Notifier<OnlineConfig> {
  @override
  OnlineConfig build() => OnlineConfig.load(
    ref.read(prefsProvider),
    ref.read(defaultOnlineConfigProvider),
  );

  Future<void> save(OnlineConfig c) async {
    final cleaned = c.cleaned();
    await cleaned.save(ref.read(prefsProvider));
    state = cleaned;
  }
}

final onlineConfigProvider =
    NotifierProvider<OnlineConfigController, OnlineConfig>(
      OnlineConfigController.new,
    );

/// Null until the Firebase settings are filled in.
final roomServiceProvider = Provider<RoomService?>((ref) {
  final c = ref.watch(onlineConfigProvider);
  if (!c.isConfigured) return null;
  return RoomService(c, ref.read(prefsProvider));
});

/// Local (LAN / Nearby) rooms that are currently alive on this phone.
final localRoomsProvider = Provider<LocalRoomRegistry>((ref) {
  final r = LocalRoomRegistry();
  ref.onDispose(r.closeAll);
  return r;
});
