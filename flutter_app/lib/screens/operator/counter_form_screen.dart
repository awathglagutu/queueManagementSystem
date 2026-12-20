import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../services/api_client.dart';
import '../../services/queue_api.dart';
import '../../widgets/common.dart';

/// Add / edit / deactivate a service counter (operator only - also enforced by the API).
class CounterFormScreen extends StatefulWidget {
  final ServiceCounter? counter;
  const CounterFormScreen({super.key, this.counter});

  @override
  State<CounterFormScreen> createState() => _CounterFormScreenState();
}

class _CounterFormScreenState extends State<CounterFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _code = TextEditingController(text: widget.counter?.code ?? '');
  late final _name = TextEditingController(text: widget.counter?.name ?? '');
  late final _desc = TextEditingController(text: widget.counter?.description ?? '');
  late final _minutes = TextEditingController(text: '${widget.counter?.avgServiceMinutes ?? 5}');
  late bool _open = widget.counter?.isOpen ?? true;
  late bool _active = widget.counter?.isActive ?? true;
  bool _busy = false;
  String? _error;
  Map<String, String> _fieldErrors = {};

  bool get _isEdit => widget.counter != null;

  @override
  void dispose() {
    for (final c in [_code, _name, _desc, _minutes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _error = null;
      _fieldErrors = {};
    });
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final body = {
      'code': _code.text.trim().toUpperCase(),
      'name': _name.text.trim(),
      'description': _desc.text.trim(),
      'avg_service_minutes': int.parse(_minutes.text.trim()),
      'is_open': _open,
      if (_isEdit) 'is_active': _active,
    };
    try {
      final r = _isEdit ? await QueueApi.updateCounter(widget.counter!.id, body) : await QueueApi.createCounter(body);
      if (!mounted) return;
      showMessage(context, r.message);
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      setState(() {
        _error = e.message;
        _fieldErrors = e.fieldErrors;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deactivate() async {
    final c = widget.counter!;
    if (!await confirm(context, 'Deactivate counter',
        'Deactivate ${c.code} · ${c.name}? It will be hidden from users. Ticket history is kept.',
        ok: 'Deactivate', danger: true)) {
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await QueueApi.deactivateCounter(c.id);
      if (!mounted) return;
      showMessage(context, r.message);
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit counter' : 'New counter'),
        actions: [
          if (_isEdit && widget.counter!.isActive)
            IconButton(tooltip: 'Deactivate', onPressed: _busy ? null : _deactivate, icon: const Icon(Icons.delete_outline)),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: MaxWidth(
            child: Form(
              key: _form,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (_error != null) ErrorBanner(_error!),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(
                    width: 110,
                    child: TextFormField(
                      controller: _code,
                      textCapitalization: TextCapitalization.characters,
                      maxLength: 5,
                      decoration: InputDecoration(labelText: 'Code', errorText: _fieldErrors['code'], counterText: ''),
                      validator: (v) =>
                          RegExp(r'^[A-Za-z0-9]{1,5}$').hasMatch((v ?? '').trim()) ? null : '1-5 letters/digits',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _name,
                      decoration: InputDecoration(labelText: 'Name', errorText: _fieldErrors['name']),
                      validator: (v) {
                        final s = (v ?? '').trim();
                        return s.length < 2 || s.length > 100 ? '2-100 characters' : null;
                      },
                    ),
                  ),
                ]),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _desc,
                  maxLines: 2,
                  maxLength: 255,
                  decoration: InputDecoration(labelText: 'Description (optional)', errorText: _fieldErrors['description']),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _minutes,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Average service time (minutes)',
                    errorText: _fieldErrors['avg_service_minutes'],
                    helperText: 'Used to estimate waiting time',
                  ),
                  validator: (v) {
                    final n = int.tryParse((v ?? '').trim());
                    return n == null || n < 1 || n > 120 ? 'Enter a number from 1 to 120' : null;
                  },
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Open for new tickets'),
                  subtitle: const Text('Users can only take tickets while the counter is open'),
                  value: _open,
                  onChanged: (v) => setState(() => _open = v),
                ),
                if (_isEdit)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Active'),
                    subtitle: const Text('Inactive counters are hidden from users'),
                    value: _active,
                    onChanged: (v) => setState(() => _active = v),
                  ),
                const SizedBox(height: 20),
                BusyButton(busy: _busy, onPressed: _save, label: _isEdit ? 'Save changes' : 'Create counter', icon: Icons.save),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
