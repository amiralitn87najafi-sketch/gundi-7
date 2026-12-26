import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/app.dart';
import 'package:gundiness/core/database/app_database.dart';
import 'package:gundiness/core/networking/online_config.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/features/home/splash_screen.dart';
import 'package:gundiness/shared/models/models.dart';
import 'package:gundiness/shared/services/providers.dart';
import 'package:gundiness/shared/services/repositories.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BootApp());
}

class _Boot {
  _Boot(this.db, this.prefs, this.account, this.defaults);
  final Database db;
  final SharedPreferences prefs;
  final UserAccount? account;
  final OnlineConfig defaults;
}

Future<_Boot> _bootstrap() async {
  final started = DateTime.now();
  final db = await AppDatabase.open();
  final prefs = await SharedPreferences.getInstance();
  final account = await AuthRepository(db, prefs).loadSession();
  var defaults = const OnlineConfig();
  try {
    final j = jsonDecode(
      await rootBundle.loadString('assets/online_config.json'),
    );
    if (j is Map) {
      defaults = OnlineConfig(
        apiKey: (j['apiKey'] as String?) ?? '',
        databaseUrl: (j['databaseUrl'] as String?) ?? '',
      );
    }
  } catch (_) {}
  // Short, deliberate splash so the brand animation can play (max 700 ms).
  final left = 700 - DateTime.now().difference(started).inMilliseconds;
  if (left > 0) await Future<void>.delayed(Duration(milliseconds: left));
  return _Boot(db, prefs, account, defaults);
}

class BootApp extends StatefulWidget {
  const BootApp({super.key});

  @override
  State<BootApp> createState() => _BootAppState();
}

class _BootAppState extends State<BootApp> {
  late final Future<_Boot> _future = _bootstrap();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Boot>(
      future: _future,
      builder: (context, snap) {
        final b = snap.data;
        if (b != null) {
          return ProviderScope(
            overrides: [
              dbProvider.overrideWithValue(b.db),
              prefsProvider.overrideWithValue(b.prefs),
              initialAccountProvider.overrideWithValue(b.account),
              defaultOnlineConfigProvider.overrideWithValue(b.defaults),
            ],
            child: const ScoreHubApp(),
          );
        }
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Palette.dark),
          locale: kLocale,
          supportedLocales: const [kLocale],
          localizationsDelegates: kDelegates,
          home: SplashScreen(error: snap.error),
        );
      },
    );
  }
}
