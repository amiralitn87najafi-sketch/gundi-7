import 'package:shared_preferences/shared_preferences.dart';

/// Firebase project settings (public identifiers; security comes from the
/// database rules). Entered in the app or bundled in assets/online_config.json.
class OnlineConfig {
  const OnlineConfig({this.apiKey = '', this.databaseUrl = ''});

  final String apiKey;
  final String databaseUrl;

  bool get isConfigured =>
      apiKey.isNotEmpty && databaseUrl.startsWith('https://');

  static String cleanUrl(String input) {
    var s = input.trim();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  OnlineConfig cleaned() =>
      OnlineConfig(apiKey: apiKey.trim(), databaseUrl: cleanUrl(databaseUrl));

  static const _kKey = 'online_api_key';
  static const _kUrl = 'online_db_url';

  static OnlineConfig load(SharedPreferences prefs, OnlineConfig fallback) {
    final k = prefs.getString(_kKey) ?? '';
    final u = prefs.getString(_kUrl) ?? '';
    return OnlineConfig(
      apiKey: k.isNotEmpty ? k : fallback.apiKey,
      databaseUrl: u.isNotEmpty ? u : fallback.databaseUrl,
    );
  }

  Future<void> save(SharedPreferences prefs) async {
    final c = cleaned();
    await prefs.setString(_kKey, c.apiKey);
    await prefs.setString(_kUrl, c.databaseUrl);
  }
}
