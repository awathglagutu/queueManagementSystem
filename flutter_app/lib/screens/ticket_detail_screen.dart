import 'dart:async';

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/api_client.dart';
import '../services/queue_api.dart';
import '../services/session.dart';
import '../widgets/common.dart';

/// Detail screen. Users can edit the note or cancel; operators can change the status.
/// Auto-refreshes every 15 seconds while the ticket is active.
class TicketDetailScreen extends StatefulWidget {
  final int ticketId;
  const TicketDetailScreen({super.key, required this.ticketId});

  @override
  State<TicketDetailScreen> createState() => _TicketDetailScreenState();
}

class _TicketDetailScreenState extends State<TicketDetailScreen> {
  QueueTicket? _ticket;
  Object? _error;
  bool _busy = false;
  Timer? _timer;

  bool get _isOperator => Session.instance.isOperator;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_ticket?.isActive == true && !_busy) _load(silent: true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _error = null);
    try {
      final t = await QueueApi.ticket(widget.ticketId);
      if (mounted) setState(() => _ticket = t);
    } catch (e) {
      if (mounted && !silent) setState(() => _error = e);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
      _load(silent: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editNote() async {
    final ctrl = TextEditingController(text: _ticket!.note ?? '');
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit purpose of visit'),
        content: Form(
          key: key,
          child: TextFormField(
            controller: ctrl,
            autofocus: true,
            maxLength: 200,
            maxLines: 3,
            validator: (v) => (v ?? '').trim().length > 200 ? 'Maximum 200 characters' : null,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
              onPressed: () {
                if (key.currentState!.validate()) Navigator.pop(ctx, true);
              },
              child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      final t = await QueueApi.updateNote(_ticket!.id, ctrl.text.trim());
      if (!mounted) return;
      setState(() => _ticket = t);
      showMessage(context, 'Ticket updated.');
    });
  }

  Future<void> _cancel() async {
    final yes = await confirm(context, 'Cancel ticket', 'Cancel ${_ticket!.ticketCode}? Your number will not be reused.',
        ok: 'Cancel ticket', danger: true);
    if (!yes) return;
    await _run(() async {
      final t = await QueueApi.cancelTicket(_ticket!.id);
      if (!mounted) return;
      setState(() => _ticket = t);
      showMessage(context, 'Ticket cancelled.');
    });
  }

  Future<void> _setStatus(String status) async {
    await _run(() async {
      final (t, msg) = await QueueApi.setStatus(_ticket!.id, status);
      if (!mounted) return;
      setState(() => _ticket = t);
      showMessage(context, msg);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = _ticket;
    return Scaffold(
      appBar: AppBar(
        title: Text(t == null ? 'Ticket' : 'Ticket ${t.ticketCode}'),
        actions: [IconButton(tooltip: 'Refresh', onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: _error != null && t == null
          ? MessageView.error(_error!, _load)
          : t == null
              ? const LoadingView()
              : RefreshIndicator(onRefresh: _load, child: _body(t)),
    );
  }

  Widget _body(QueueTicket t) {
    final theme = Theme.of(context);
    final color = statusColor(t.status);
    return ListView(padding: const EdgeInsets.all(20), children: [
      MaxWidth(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
              child: Column(children: [
                Text('${t.counterCode} · ${t.counterName}', style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FittedBox(
                  child: Text(t.ticketCode,
                      style: theme.textTheme.displayLarge?.copyWith(fontWeight: FontWeight.w800, color: color, letterSpacing: 2)),
                ),
                const SizedBox(height: 8),
                StatusChip(t.status),
                const SizedBox(height: 16),
                Text(_headline(t), textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                if (_isOperator) _Line('Customer', '${t.userName} (${t.userEmail})'),
                _Line('Date', fmtDate(t.ticketDate)),
                _Line('Queue number', '#${t.queueNumber}'),
                if (t.status == 'waiting') ...[
                  _Line('People ahead', '${t.peopleAhead}'),
                  _Line('Estimated wait', '~${t.estimatedWaitMin} min'),
                ],
                _Line('Taken at', fmtTime(t.createdAt)),
                if (t.calledAt != null) _Line('Called at', fmtTime(t.calledAt)),
                if (t.completedAt != null) _Line(t.status == 'no_show' ? 'Closed at' : 'Completed at', fmtTime(t.completedAt)),
                if (t.cancelledAt != null) _Line('Cancelled at', fmtTime(t.cancelledAt)),
                if (t.servedBy != null) _Line('Handled by', t.servedBy!),
                _Line('Purpose', (t.note == null || t.note!.isEmpty) ? '-' : t.note!),
              ]),
            ),
          ),
          const SizedBox(height: 20),
          if (_busy) const LinearProgressIndicator(),
          const SizedBox(height: 8),
          ..._actions(t),
        ]),
      ),
    ]);
  }

  String _headline(QueueTicket t) => switch (t.status) {
        'waiting' => t.peopleAhead == 0
            ? 'You are next! Please stay near the counter.'
            : '${t.peopleAhead} ${t.peopleAhead == 1 ? 'person' : 'people'} ahead of you · about ${t.estimatedWaitMin} min',
        'called' => 'Your number has been called. Please go to counter ${t.counterCode} now.',
        'serving' => 'You are being served at counter ${t.counterCode}.',
        'completed' => 'Service completed. Thank you!',
        'cancelled' => 'This ticket was cancelled.',
        'no_show' => 'This ticket was closed because you were not present when called.',
        _ => '',
      };

  List<Widget> _actions(QueueTicket t) {
    if (_isOperator) {
      final next = operatorTransitions[t.status] ?? [];
      if (next.isEmpty) return [];
      return [
        Text('Operator actions', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in next)
            s == 'cancelled' || s == 'no_show'
                ? OutlinedButton(onPressed: _busy ? null : () => _setStatus(s), child: Text(actionLabel(s)))
                : FilledButton.tonal(onPressed: _busy ? null : () => _setStatus(s), child: Text(actionLabel(s))),
        ]),
      ];
    }
    return [
      if (t.canUserEdit)
        OutlinedButton.icon(onPressed: _busy ? null : _editNote, icon: const Icon(Icons.edit_outlined), label: const Text('Edit purpose')),
      if (t.canUserCancel) ...[
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : _cancel,
          style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
          icon: const Icon(Icons.cancel_outlined),
          label: const Text('Cancel ticket'),
        ),
      ],
    ];
  }
}

class _Line extends StatelessWidget {
  final String label;
  final String value;
  const _Line(this.label, this.value);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 130,
            child: Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w500))),
        ]),
      );
}
