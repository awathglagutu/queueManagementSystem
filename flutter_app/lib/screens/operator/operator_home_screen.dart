import 'dart:async';

import 'package:flutter/material.dart';

import '../../main.dart';
import '../../models/models.dart';
import '../../services/api_client.dart';
import '../../services/queue_api.dart';
import '../../services/session.dart';
import '../../widgets/common.dart';
import '../ticket_detail_screen.dart';
import '../user/user_home_screen.dart' show TicketTile;
import 'counter_form_screen.dart';

/// Operator dashboard: live Queue, Counters management and all-tickets History.
class OperatorHomeScreen extends StatefulWidget {
  const OperatorHomeScreen({super.key});

  @override
  State<OperatorHomeScreen> createState() => _OperatorHomeScreenState();
}

class _OperatorHomeScreenState extends State<OperatorHomeScreen> {
  int _tab = 0;
  static const _titles = ['Live queue', 'Manage counters', 'Ticket history'];

  @override
  Widget build(BuildContext context) {
    final user = Session.instance.user!;
    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_tab]),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.support_agent),
            onSelected: (v) async {
              if (v == 'logout' && await confirm(context, 'Log out', 'Do you want to log out?', ok: 'Log out')) {
                if (context.mounted) logout(context);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(enabled: false, child: Text('${user.fullName} (operator)\n${user.email}')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'logout', child: ListTile(leading: Icon(Icons.logout), title: Text('Log out'))),
            ],
          ),
        ],
      ),
      body: switch (_tab) {
        0 => const QueueTab(),
        1 => const CountersAdminTab(),
        _ => const AllTicketsTab(),
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.campaign_outlined), selectedIcon: Icon(Icons.campaign), label: 'Queue'),
          NavigationDestination(icon: Icon(Icons.storefront_outlined), selectedIcon: Icon(Icons.storefront), label: 'Counters'),
          NavigationDestination(icon: Icon(Icons.history), label: 'History'),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Live queue for one counter: current ticket, "Call next", waiting list.
// ---------------------------------------------------------------------------
class QueueTab extends StatefulWidget {
  const QueueTab({super.key});

  @override
  State<QueueTab> createState() => _QueueTabState();
}

class _QueueTabState extends State<QueueTab> {
  List<ServiceCounter>? _counters;
  List<QueueTicket>? _tickets;
  int? _selected;
  Object? _error;
  bool _busy = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!_busy) _load(silent: true);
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
      final counters = await QueueApi.counters();
      var sel = _selected;
      if (sel == null || !counters.any((c) => c.id == sel)) sel = counters.isEmpty ? null : counters.first.id;
      final tickets = sel == null ? <QueueTicket>[] : await QueueApi.tickets(counterId: sel, date: 'today');
      if (!mounted) return;
      setState(() {
        _counters = counters;
        _selected = sel;
        _tickets = tickets;
        _error = null;
      });
    } catch (e) {
      if (mounted && !silent) setState(() => _error = e);
    }
  }

  void _select(int id) {
    setState(() {
      _selected = id;
      _tickets = null;
    });
    _load();
  }

  Future<void> _run(Future<String> Function() action) async {
    setState(() => _busy = true);
    try {
      final msg = await action();
      if (mounted) showMessage(context, msg);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } finally {
      await _load(silent: true);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _status(QueueTicket t, String s) async {
    if (s == 'cancelled' &&
        !await confirm(context, 'Cancel ticket', 'Cancel ${t.ticketCode} for ${t.userName}?', ok: 'Cancel ticket', danger: true)) {
      return;
    }
    await _run(() async => (await QueueApi.setStatus(t.id, s)).$2);
  }

  Future<void> _openTicket(QueueTicket t) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => TicketDetailScreen(ticketId: t.id)));
    _load(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null && _counters == null) return MessageView.error(_error!, _load);
    if (_counters == null) return const LoadingView(text: 'Loading queue...');
    if (_counters!.isEmpty) {
      return MessageView(
        icon: Icons.storefront_outlined,
        title: 'No active counters',
        message: 'Create a counter in the Counters tab first.',
        actionLabel: 'Reload',
        onAction: _load,
      );
    }
    final counter = _counters!.firstWhere((c) => c.id == _selected, orElse: () => _counters!.first);
    final tickets = _tickets ?? [];
    final current = tickets.where((t) => t.status == 'called' || t.status == 'serving').toList();
    final waiting = tickets.where((t) => t.status == 'waiting').toList();
    final done = tickets.where((t) => !t.isActive).toList();

    return Column(children: [
      SizedBox(
        height: 56,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          children: [
            for (final c in _counters!)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text('${c.code} · ${c.name} (${c.waitingCount})'),
                  selected: c.id == counter.id,
                  onSelected: (_) => _select(c.id),
                ),
              ),
          ],
        ),
      ),
      if (_busy) const LinearProgressIndicator(minHeight: 2) else const SizedBox(height: 2),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _load,
          child: _tickets == null
              ? const LoadingView()
              : ListView(padding: const EdgeInsets.all(16), children: [
                  MaxWidth(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (!counter.isOpen)
                        const ErrorBanner('This counter is closed: users cannot take new tickets. Open it in the Counters tab.'),
                      _CurrentCard(
                        counter: counter,
                        current: current.isEmpty ? null : current.first,
                        busy: _busy,
                        canCallNext: current.isEmpty && waiting.isNotEmpty,
                        onCallNext: () => _run(() async => (await QueueApi.callNext(counter.id)).$2),
                        onStatus: _status,
                        onOpen: _openTicket,
                      ),
                      const SizedBox(height: 20),
                      Text('Waiting (${waiting.length})', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      if (waiting.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Text('No one is waiting at this counter.', textAlign: TextAlign.center),
                        ),
                      for (final t in waiting)
                        TicketTile(
                          ticket: t,
                          showUser: true,
                          onTap: () => _openTicket(t),
                          trailing: PopupMenuButton<String>(
                            enabled: !_busy,
                            onSelected: (s) => _status(t, s),
                            itemBuilder: (_) => [
                              PopupMenuItem(value: 'called', enabled: current.isEmpty, child: const Text('Call now')),
                              const PopupMenuItem(value: 'cancelled', child: Text('Cancel ticket')),
                            ],
                          ),
                        ),
                      if (done.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: Text('Finished today (${done.length})'),
                          children: [for (final t in done) TicketTile(ticket: t, showUser: true, onTap: () => _openTicket(t))],
                        ),
                      ],
                    ]),
                  ),
                ]),
        ),
      ),
    ]);
  }
}

class _CurrentCard extends StatelessWidget {
  final ServiceCounter counter;
  final QueueTicket? current;
  final bool busy;
  final bool canCallNext;
  final VoidCallback onCallNext;
  final void Function(QueueTicket, String) onStatus;
  final void Function(QueueTicket) onOpen;

  const _CurrentCard({
    required this.counter,
    required this.current,
    required this.busy,
    required this.canCallNext,
    required this.onCallNext,
    required this.onStatus,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = current;
    return Card(
      color: theme.colorScheme.secondaryContainer.withAlpha(110),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Counter ${counter.code} · now serving', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          if (t == null)
            Text('—', style: theme.textTheme.displaySmall, textAlign: TextAlign.center)
          else
            InkWell(
              onTap: () => onOpen(t),
              child: Column(children: [
                Text(t.ticketCode,
                    style: theme.textTheme.displayMedium?.copyWith(fontWeight: FontWeight.w800, color: statusColor(t.status))),
                const SizedBox(height: 4),
                StatusChip(t.status),
                const SizedBox(height: 6),
                Text(t.userName, style: theme.textTheme.titleMedium),
                if (t.note != null && t.note!.isNotEmpty) Text('"${t.note}"', textAlign: TextAlign.center),
              ]),
            ),
          const SizedBox(height: 16),
          if (t != null)
            Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
              for (final s in operatorTransitions[t.status] ?? <String>[])
                s == 'no_show' || s == 'waiting'
                    ? OutlinedButton(onPressed: busy ? null : () => onStatus(t, s), child: Text(actionLabel(s)))
                    : FilledButton.tonal(onPressed: busy ? null : () => onStatus(t, s), child: Text(actionLabel(s))),
            ]),
          if (t == null)
            FilledButton.icon(
              onPressed: busy || !canCallNext ? null : onCallNext,
              icon: const Icon(Icons.campaign),
              label: Text(canCallNext ? 'Call next customer' : 'Queue is empty'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Counter management (operator CRUD).
// ---------------------------------------------------------------------------
class CountersAdminTab extends StatefulWidget {
  const CountersAdminTab({super.key});

  @override
  State<CountersAdminTab> createState() => _CountersAdminTabState();
}

class _CountersAdminTabState extends State<CountersAdminTab> {
  List<ServiceCounter>? _items;
  Object? _error;
  final Set<int> _toggling = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final items = await QueueApi.counters(includeInactive: true);
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _openForm([ServiceCounter? c]) async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => CounterFormScreen(counter: c)));
    if (changed == true) _load();
  }

  Future<void> _toggleOpen(ServiceCounter c, bool open) async {
    setState(() => _toggling.add(c.id));
    try {
      await QueueApi.updateCounter(c.id, {'is_open': open});
      if (mounted) showMessage(context, open ? 'Counter ${c.code} opened.' : 'Counter ${c.code} closed.');
      await _load();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _toggling.remove(c.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_error != null && _items == null) {
      body = MessageView.error(_error!, _load);
    } else if (_items == null) {
      body = const LoadingView();
    } else if (_items!.isEmpty) {
      body = MessageView(
          icon: Icons.storefront_outlined, title: 'No counters', message: 'Tap + to add the first service counter.', actionLabel: 'Add counter', onAction: _openForm);
    } else {
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          itemCount: _items!.length,
          itemBuilder: (_, i) {
            final c = _items![i];
            return MaxWidth(
              child: Opacity(
                opacity: c.isActive ? 1 : 0.55,
                child: Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    onTap: () => _openForm(c),
                    leading: CircleAvatar(child: Text(c.code)),
                    title: Text(c.name),
                    subtitle: Text(c.isActive
                        ? '${c.waitingCount} waiting · ${c.avgServiceMinutes} min/customer · last no. ${c.lastNumber}'
                        : 'Deactivated · tap to edit or reactivate'),
                    trailing: c.isActive
                        ? (_toggling.contains(c.id)
                            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                            : Switch(value: c.isOpen, onChanged: (v) => _toggleOpen(c, v)))
                        : const Icon(Icons.block),
                  ),
                ),
              ),
            );
          },
        ),
      );
    }
    return Scaffold(
      body: body,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: const Text('Add counter'),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// All tickets with filters (operator history view).
// ---------------------------------------------------------------------------
class AllTicketsTab extends StatefulWidget {
  const AllTicketsTab({super.key});

  @override
  State<AllTicketsTab> createState() => _AllTicketsTabState();
}

class _AllTicketsTabState extends State<AllTicketsTab> {
  static const _filters = {
    'all': 'All',
    'active': 'Active',
    'completed': 'Completed',
    'cancelled': 'Cancelled',
    'no_show': 'No-show',
  };
  String _status = 'all';
  bool _todayOnly = true;
  List<QueueTicket>? _items;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
    });
    try {
      final items = await QueueApi.tickets(
        date: _todayOnly ? 'today' : null,
        status: _status == 'all' ? null : _status,
      );
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _change(VoidCallback f) {
    setState(() {
      f();
      _items = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    Widget list;
    if (_error != null && _items == null) {
      list = MessageView.error(_error!, _load);
    } else if (_items == null) {
      list = const LoadingView();
    } else if (_items!.isEmpty) {
      list = const MessageView(icon: Icons.inbox_outlined, title: 'No tickets match these filters');
    } else {
      list = ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _items!.length,
        itemBuilder: (_, i) {
          final t = _items![i];
          return MaxWidth(
            child: TicketTile(
              ticket: t,
              showUser: true,
              onTap: () async {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => TicketDetailScreen(ticketId: t.id)));
                _load();
              },
            ),
          );
        },
      );
    }
    return Column(children: [
      SizedBox(
        height: 56,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          children: [
            FilterChip(
              label: const Text('Today only'),
              selected: _todayOnly,
              onSelected: (v) => _change(() => _todayOnly = v),
            ),
            const SizedBox(width: 12),
            for (final e in _filters.entries)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(e.value),
                  selected: _status == e.key,
                  onSelected: (_) => _change(() => _status = e.key),
                ),
              ),
          ],
        ),
      ),
      Expanded(child: RefreshIndicator(onRefresh: _load, child: list)),
    ]);
  }
}
