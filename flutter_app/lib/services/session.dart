import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';

/// Holds the logged-in user, token and API address; persisted with SharedPreferences.
class Session {
  Session._();
  static final Session instance = Session._();

  /// Default API address. 10.0.2.2 is the host PC as seen from the Android emulator.
  /// Change it in the app (gear icon on the login screen) to e.g.
  /// http://10.19.1.21/<your-folder>/index.php when using StudentWebHost.
  static const String defaultBaseUrl = 'http://10.0.2.2:8000/index.php';

  String baseUrl = defaultBaseUrl;
  String? token;
  AppUser? user;

  bool get isLoggedIn => token != null && user != null;
  bool get isOperator => user?.isOperator ?? false;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    baseUrl = p.getString('base_url') ?? defaultBaseUrl;
    token = p.getString('token');
    final u = p.getString('user');
    if (u != null) {
      try {
        user = AppUser.fromJson(jsonDecode(u) as Map<String, dynamic>);
      } catch (_) {
        user = null;
      }
    }
  }

  Future<void> save(String newToken, AppUser newUser) async {
    token = newToken;
    user = newUser;
    final p = await SharedPreferences.getInstance();
    await p.setString('token', newToken);
    await p.setString('user', jsonEncode(newUser.toJson()));
  }

  Future<void> setBaseUrl(String url) async {
    baseUrl = url.trim();
    final p = await SharedPreferences.getInstance();
    await p.setString('base_url', baseUrl);
  }

  Future<void> clear() async {
    token = null;
    user = null;
    final p = await SharedPreferences.getInstance();
    await p.remove('token');
    await p.remove('user');
  }
}
