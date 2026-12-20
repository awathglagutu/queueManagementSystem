import 'package:flutter/material.dart';

import '../main.dart';
import '../services/api_client.dart';
import '../services/queue_api.dart';
import '../services/session.dart';
import '../widgets/common.dart';

/// Public registration - always creates a regular user (the server ignores any role).
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;
  Map<String, String> _fieldErrors = {};

  @override
  void dispose() {
    for (final c in [_name, _email, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _error = null;
      _fieldErrors = {};
    });
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final (token, user) = await QueueApi.register(_name.text.trim(), _email.text.trim(), _password.text);
      await Session.instance.save(token, user);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => homeForSession()), (_) => false);
    } on ApiException catch (e) {
      setState(() {
        _error = e.message;
        _fieldErrors = e.fieldErrors;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Create account')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: MaxWidth(
            width: 440,
            child: Form(
              key: _form,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (_error != null) ErrorBanner(_error!),
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                      labelText: 'Full name', prefixIcon: const Icon(Icons.badge_outlined), errorText: _fieldErrors['full_name']),
                  validator: (v) {
                    final s = (v ?? '').trim();
                    if (s.length < 2) return 'Enter at least 2 characters';
                    if (s.length > 100) return 'Maximum 100 characters';
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                      labelText: 'Email', prefixIcon: const Icon(Icons.email_outlined), errorText: _fieldErrors['email']),
                  validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'Enter a valid email',
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _password,
                  obscureText: true,
                  decoration: InputDecoration(
                      labelText: 'Password', prefixIcon: const Icon(Icons.lock_outline), errorText: _fieldErrors['password']),
                  validator: (v) => (v ?? '').length < 6 ? 'At least 6 characters' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _confirm,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Confirm password', prefixIcon: Icon(Icons.lock_reset)),
                  validator: (v) => v != _password.text ? 'Passwords do not match' : null,
                ),
                const SizedBox(height: 24),
                BusyButton(busy: _busy, onPressed: _submit, label: 'Register', icon: Icons.person_add_alt_1),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
