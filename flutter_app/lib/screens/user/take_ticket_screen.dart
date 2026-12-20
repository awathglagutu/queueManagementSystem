import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../services/api_client.dart';
import '../../services/queue_api.dart';
import '../../widgets/common.dart';
import '../ticket_detail_screen.dart';

/// Create screen: user takes a queue ticket for a counter.
/// The server assigns the next sequential number for that counter today (business rule).
class TakeTicketScreen extends StatefulWidget {
  final ServiceCounter counter;
  const TakeTicketScreen({super.key, required this.counter});

  @override
  State<TakeTicketScreen> createState() => _TakeTicketScreenState();
}

class _TakeTicketScreenState extends State<TakeTicketScreen> {
  final _form = GlobalKey<FormState>();
  final _note = TextEditingController();
  late ServiceCounter _counter = widget.counter;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refreshCounter();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _refreshCounter() async {
    try {
      final c = await QueueApi.counter(_counter.id);
      if (mounted) setState(() => _counter = c);
    } catch (_) {
      // Keep the data we already have; errors surface when submitting.
    }
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final (ticket, message) = await QueueApi.takeTicket(_counter.id, _note.text.trim());
      if (!mounted) return;
      showMessage(context, message);
      // Replace this screen with the new ticket; tell the dashboard to refresh.
      final nav = Navigator.of(context);
      nav.pop(true);
      nav.push(MaterialPageRoute(builder: (_) => TicketDetailScreen(ticketId: ticket.id)));
    } on ApiException catch (e) {
      setState(() => _error = e.message); // e.g. "You already have an active ticket..." or "Counter is closed"
      _refreshCounter();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = _counter;
    return Scaffold(
      appBar: AppBar(title: Text('Counter ${c.code}')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: MaxWidth(
            child: Form(
              key: _form,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.name, style: t.textTheme.headlineSmall),
                      if (c.description != null) Text(c.description!, style: t.textTheme.bodyMedium),
                      const Divider(height: 28),
                      _Row('Status', c.isOpen ? 'Open' : 'Closed'),
                      _Row('People waiting', '${c.waitingCount}'),
                      _Row('Now serving', c.nowServing ?? '-'),
                      _Row('Average service time', '${c.avgServiceMinutes} min'),
                      _Row('Estimated wait', '~${c.estimatedWaitMin} min'),
                    ]),
                  ),
                ),
                const SizedBox(height: 16),
                if (c.isOpen)
                  Text('Your number will be about ${c.nextTicketPreview}. The final number is assigned by the server.',
                      style: t.textTheme.bodySmall, textAlign: TextAlign.center)
                else
                  const ErrorBanner('This counter is closed and is not issuing tickets right now.'),
                const SizedBox(height: 16),
                if (_error != null) ErrorBanner(_error!),
                TextFormField(
                  controller: _note,
                  maxLength: 200,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Purpose of visit (optional)',
                    hintText: 'e.g. Renew membership card',
                    alignLabelWithHint: true,
                  ),
                  validator: (v) => (v ?? '').trim().length > 200 ? 'Maximum 200 characters' : null,
                ),
                const SizedBox(height: 16),
                BusyButton(
                  busy: _busy,
                  // Still allowed when closed, so the server's rejection can be demonstrated.
                  onPressed: _submit,
                  label: 'Get queue number',
                  icon: Icons.confirmation_number,
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  const _Row(this.label, this.value);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ]),
      );
}
