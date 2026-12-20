import 'package:flutter/material.dart';

import '../main.dart';
import '../services/api_client.dart';
import '../services/queue_api.dart';
import '../services/session.dart';
import '../widgets/common.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  final String? notice;
  const LoginScreen({super.key, this.notice});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hide = true;
  String? _error;
  Map<String, String> _fieldErrors = {};

  @override
  void initState() {
    super.initState();
    _error = widget.notice;
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    setState(() {
      _error = null;
      _fieldErrors = {};
    });
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final (token, user) = await QueueApi.login(_email.text.trim(), _password.text);
      await Session.instance.save(token, user);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => homeForSession()));
    } on ApiException catch (e) {
      setState(() {
        _error = e.message;
        _fieldErrors = e.fieldErrors;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _fillDemo(String email, String pass) {
    _email.text = email;
    _password.text = pass;
  }

  Future<void> _editServer() async {
    final ctrl = TextEditingController(text: Session.instance.baseUrl);
    final key = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('API server address'),
        content: Form(
          key: key,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Full URL of index.php on your PHP host.'),
            const SizedBox(height: 12),
            TextFormField(
              controller: ctrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(hintText: 'http://10.19.1.21/queue/index.php'),
              validator: (v) {
                final u = Uri.tryParse((v ?? '').trim());
                if (u == null || !(u.scheme == 'http' || u.scheme == 'https') || u.host.isEmpty) {
                  return 'Enter a URL starting with http:// or https://';
                }
                return null;
              },
            ),
            const SizedBox(height: 8),
            Text('Emulator + local PHP server: ${Session.defaultBaseUrl}',
                style: Theme.of(ctx).textTheme.bodySmall),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved == true) {
      await Session.instance.setBaseUrl(ctrl.text);
      if (mounted) showMessage(context, 'API address saved.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(actions: [
        IconButton(tooltip: 'Server settings', icon: const Icon(Icons.settings_outlined), onPressed: _editServer),
      ]),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: MaxWidth(
            width: 440,
            child: Form(
              key: _form,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Icon(Icons.confirmation_number_outlined, size: 64, color: theme.colorScheme.primary),
                const SizedBox(height: 12),
                Text('Q-Line', textAlign: TextAlign.center, style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
                Text('Digital queue management', textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
                const SizedBox(height: 32),
                if (_error != null) ErrorBanner(_error!),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                  decoration: InputDecoration(
                    labelText: 'Email',
                    prefixIcon: const Icon(Icons.email_outlined),
                    errorText: _fieldErrors['email'],
                  ),
                  validator: (v) {
                    final s = (v ?? '').trim();
                    if (s.isEmpty) return 'Email is required';
                    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s)) return 'Enter a valid email';
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _password,
                  obscureText: _hide,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _login(),
                  decoration: InputDecoration(
                    labelText: 'Password',
                    prefixIcon: const Icon(Icons.lock_outline),
                    errorText: _fieldErrors['password'],
                    suffixIcon: IconButton(
                      icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => _hide = !_hide),
                    ),
                  ),
                  validator: (v) => (v ?? '').isEmpty ? 'Password is required' : null,
                ),
                const SizedBox(height: 24),
                BusyButton(busy: _busy, onPressed: _login, label: 'Log in', icon: Icons.login),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RegisterScreen())),
                  child: const Text("Don't have an account? Register"),
                ),
                const SizedBox(height: 24),
                Text('Demo accounts', textAlign: TextAlign.center, style: theme.textTheme.labelLarge),
                const SizedBox(height: 8),
                Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
                  ActionChip(
                    avatar: const Icon(Icons.person_outline, size: 18),
                    label: const Text('User'),
                    onPressed: () => _fillDemo('user@queue.test', 'user123'),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.support_agent, size: 18),
                    label: const Text('Operator'),
                    onPressed: () => _fillDemo('operator@queue.test', 'operator123'),
                  ),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
