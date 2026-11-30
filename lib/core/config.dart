import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// Non-secret app configuration from assets/config.json.
///
/// The real server URL and client key are compiled in from app/.env with
/// `--dart-define=ELE_SERVER_URL=... --dart-define=ELE_CLIENT_KEY=...` (see build.sh)
/// and can be overridden in Settings. config.json only has public placeholders
/// (default_server_url, default_client_key) for a build without .env.
class AppConfig {
  AppConfig(this._data);

  final Map<String, dynamic> _data;

  static late AppConfig instance;

  static const String buildServerUrl = String.fromEnvironment('ELE_SERVER_URL');
  static const String buildClientKey = String.fromEnvironment('ELE_CLIENT_KEY');

  static Future<AppConfig> load() async {
    final text = await rootBundle.loadString('assets/config.json');
    instance = AppConfig(jsonDecode(text) as Map<String, dynamic>);
    return instance;
  }

  /// The app_version written by `build.sh --release --version X.Y.Z`.
  String get appVersion => get('app_version', '');

  T get<T>(String dotted, T fallback) {
    dynamic node = _data;
    for (final part in dotted.split('.')) {
      if (node is Map<String, dynamic> && node.containsKey(part)) {
        node = node[part];
      } else {
        return fallback;
      }
    }
    if (node is T) return node;
    if (T == double && node is num) return node.toDouble() as T;
    if (T == int && node is num) return node.toInt() as T;
    return fallback;
  }

  String get defaultServerUrl =>
      buildServerUrl.isNotEmpty ? buildServerUrl : get('default_server_url', 'http://127.0.0.1:8420');

  String get defaultClientKey => buildClientKey.isNotEmpty ? buildClientKey : get('default_client_key', '');

  List<List<String>> get homeLayout {
    final raw = get<List<dynamic>>('home_layout', const []);
    return raw.map((row) => (row as List<dynamic>).map((e) => e.toString()).toList()).toList();
  }
}

/// app_info with {version} filled in (app_version): the text at the bottom of Settings.
String appInfo() {
  final c = AppConfig.instance;
  return c.get('app_info', 'ELE app\nv{version}').replaceAll('{version}', c.appVersion).trim();
}
