import 'package:flutter/material.dart';

import 'screens/login_screen.dart';
import 'screens/operator/operator_home_screen.dart';
import 'screens/user/user_home_screen.dart';
import 'services/api_client.dart';
import 'services/queue_api.dart';
import 'services/session.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Session.instance.load();
  ApiClient.instance.onUnauthorized = () async {
    await Session.instance.clear();
    navigatorKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen(notice: 'Your session has expired. Please log in again.')),
      (_) => false,
    );
  };
  runApp(const QueueApp());
}

class QueueApp extends StatelessWidget {
  const QueueApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF0F766E));
    return MaterialApp(
      title: 'Q-Line',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      theme: ThemeData(
        colorScheme: scheme,
        useMaterial3: true,
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          filled: true,
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: scheme.outlineVariant),
          ),
        ),
      ),
      home: homeForSession(),
    );
  }
}

/// Role-appropriate landing screen.
Widget homeForSession() {
  final s = Session.instance;
  if (!s.isLoggedIn) return const LoginScreen();
  return s.isOperator ? const OperatorHomeScreen() : const UserHomeScreen();
}

Future<void> logout(BuildContext context) async {
  try {
    await QueueApi.logout();
  } catch (_) {
    // Ignore network errors: the local session is cleared either way.
  }
  await Session.instance.clear();
  if (!context.mounted) return;
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const LoginScreen()),
    (_) => false,
  );
}
