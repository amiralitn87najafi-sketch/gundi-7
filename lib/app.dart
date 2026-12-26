import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/constants.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/features/authentication/auth_screen.dart';
import 'package:gundiness/features/home/home_shell.dart';
import 'package:gundiness/shared/services/providers.dart';

const Locale kLocale = Locale('fa', 'IR');
const List<LocalizationsDelegate<dynamic>> kDelegates = [
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

final ThemeData _lightTheme = buildTheme(Palette.light);
final ThemeData _darkTheme = buildTheme(Palette.dark);

class ScoreHubApp extends ConsumerWidget {
  const ScoreHubApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final account = ref.watch(authProvider);
    return MaterialApp(
      title: AppInfo.name,
      debugShowCheckedModeBanner: false,
      theme: _lightTheme,
      darkTheme: _darkTheme,
      themeMode: mode,
      locale: kLocale,
      supportedLocales: const [kLocale],
      localizationsDelegates: kDelegates,
      home: account == null
          ? const AuthScreen()
          : HomeShell(key: ValueKey(account.id)),
    );
  }
}
