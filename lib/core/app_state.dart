import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'config.dart';
import 'server_url.dart';

enum ConnectionStateX { unknown, connecting, online, offline }

/// Global app state: theme, server connection, super-user mode.
class AppState extends ChangeNotifier {
  AppState._(this._prefs, this.api);

  final SharedPreferences _prefs;
  final Api api;

  ThemeMode themeMode = ThemeMode.system;
  ConnectionStateX connection = ConnectionStateX.unknown;
  String connectionError = '';
  List<String>? enabledTools; // null = unknown (offline)
  bool superuser = false;
  int superuserExpiresIn = 0;
  Timer? _pingTimer;

  static Future<AppState> create() async {
    final prefs = await SharedPreferences.getInstance();
    var clientId = prefs.getString('client_id');
    if (clientId == null) {
      final rnd = Random.secure();
      clientId = 'app-${List.generate(8, (_) => rnd.nextInt(36).toRadixString(36)).join()}';
      await prefs.setString('client_id', clientId);
    }
    final api = Api(
      baseUrl: prefs.getString('server_url') ?? AppConfig.instance.defaultServerUrl,
      clientKey: prefs.getString('client_key') ?? AppConfig.instance.defaultClientKey,
      clientId: clientId,
    );
    final state = AppState._(prefs, api);
    state.themeMode = ThemeMode.values.firstWhere(
      (m) => m.name == prefs.getString('theme'),
      orElse: () => ThemeMode.system,
    );
    return state;
  }

  String get serverUrl => api.baseUrl;
  bool get hasCustomKey => _prefs.getString('client_key') != null;

  Future<void> setTheme(ThemeMode mode) async {
    themeMode = mode;
    await _prefs.setString('theme', mode.name);
    notifyListeners();
  }

  Future<void> setServer({required String url, String? clientKey}) async {
    await _prefs.setString('server_url', normalizeServerUrl(url));
    if (clientKey != null) {
      if (clientKey.isEmpty) {
        await _prefs.remove('client_key');
      } else {
        await _prefs.setString('client_key', clientKey);
      }
    }
    api.reset(
      newBaseUrl: url.trim(),
      newKey: clientKey == null ? null : (clientKey.isEmpty ? AppConfig.instance.defaultClientKey : clientKey),
    );
    superuser = false;
    await connect();
  }

  Future<void> connect() async {
    connection = ConnectionStateX.connecting;
    notifyListeners();
    try {
      await api.handshake();
      enabledTools = await api.tools();
      connection = ConnectionStateX.online;
      connectionError = '';
    } catch (e) {
      connection = ConnectionStateX.offline;
      connectionError = e.toString();
    }
    notifyListeners();
    _pingTimer ??= Timer.periodic(Duration(seconds: AppConfig.instance.get<int>('ping_interval_s', 30)), (_) => ping());
  }

  /// Keeps the session (and super-user elevation) alive; detects disconnects.
  Future<void> ping() async {
    try {
      final r = await api.ping();
      final su = r['superuser'] == true;
      final changed = su != superuser || connection != ConnectionStateX.online;
      superuser = su;
      superuserExpiresIn = (r['superuser_expires_in'] as num?)?.toInt() ?? 0;
      if (connection != ConnectionStateX.online) {
        enabledTools = await api.tools();
      }
      connection = ConnectionStateX.online;
      connectionError = '';
      if (changed) notifyListeners();
    } catch (e) {
      if (connection != ConnectionStateX.offline || superuser) {
        connection = ConnectionStateX.offline;
        connectionError = e.toString();
        superuser = false;
        notifyListeners();
      }
    }
  }

  Future<void> enterSuperuser(String password) async {
    await api.superuserLogin(password);
    await ping();
    notifyListeners();
  }

  Future<void> leaveSuperuser() async {
    try {
      await api.superuserLogout();
    } finally {
      superuser = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _pingTimer?.cancel();
    super.dispose();
  }
}

/// Native desktop app (Windows / Linux / macOS) - the info bar goes on top there.
bool get isDesktopApp =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// Wide ("PC horizontal") layout: side-by-side panels, no sliding sheets.
bool isWide(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= AppConfig.instance.get<double>('desktop_breakpoint_px', 900);
