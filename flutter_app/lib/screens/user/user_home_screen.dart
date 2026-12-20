import 'package:flutter/material.dart';

import '../../main.dart';
import '../../models/models.dart';
import '../../services/queue_api.dart';
import '../../services/session.dart';
import '../../widgets/common.dart';
import '../ticket_detail_screen.dart';
import 'take_ticket_screen.dart';

/// Regular user dashboard: Counters (take a ticket) and My Tickets (active + history).
class UserHomeScreen extends StatefulWidget {
  const UserHomeScreen({super.key});

  @override
  State<UserHomeScreen> createState() => _UserHomeScreenState();
}

class _UserHomeScreenState extends State<UserHomeScreen> {
  int _tab = 0;
  int _reload = 0; // bump to rebuild tabs with fresh data

  Future<void> _openCounter(ServiceCounter c) async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => TakeTicketScreen(counter: c)));
    if (changed == true) {
      setState(() {
        _tab = 1;
        _reload++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = Session.instance.user!;
    return Scaffold(
      appBar: AppBar(
        title: Text(_tab == 0 ? 'Service counters' : 'My tickets'),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.account_circle_outlined),
            onSelected: (v) async {
              if (v == 'logout' && await confirm(context, 'Log out', 'Do you want to log out?', ok: 'Log out')) {
                if (context.mounted) logout(context);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(enabled: false, child: Text('${user.fullName}\n${user.email}')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'logout', child: ListTile(leading: Icon(Icons.logout), title: Text('Log out'))),
            ],
          ),
        ],
      ),
      body: _tab == 0
          ? CountersTab(key: ValueKey('c$_reload'), onOpen: _openCounter)
          : MyTicketsTab(key: ValueKey('t$_reload')),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.storefront_outlined), selectedIcon: Icon(Icons.storefront), label: 'Counters'),
          NavigationDestination(
              icon: Icon(Icons.confirmation_number_outlined), selectedIcon: Icon(Icons.confirmation_number), label: 'My tickets'),
        ],
      ),
    );
  }
}

class CountersTab extends StatefulWidget {
  final ValueChanged<ServiceCounter> onOpen;
  const CountersTab({super.key, required this.onOpen});

  @override
  State<CountersTab> createState() => _CountersTabState();
}

class _CountersTabState extends State<CountersTab> {
  List<ServiceCounter>? _items;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final items = await QueueApi.counters();
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_error != null && _items == null) {
      body = MessageView.error(_error!, _load);
    } else if (_items == null) {
      return const LoadingView(text: 'Loading counters...');
    } else if (_items!.isEmpty) {
      body = const MessageView(icon: Icons.storefront_outlined, title: 'No service counters yet', message: 'Please check back later.');
    } else {
      body = ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _items!.length,
        itemBuilder: (_, i) => MaxWidth(child: _CounterCard(counter: _items![i], onTap: () => widget.onOpen(_items![i]))),
      );
    }
    return RefreshIndicator(onRefresh: _load, child: body);
  }
}

class _CounterCard extends StatelessWidget {
  final ServiceCounter counter;
  final VoidCallback onTap;
  const _CounterCard({required this.counter, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = counter;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: c.isOpen ? t.colorScheme.primaryContainer : t.colorScheme.surfaceContainerHighest,
              child: Text(c.code, style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(c.name, style: t.textTheme.titleMedium)),
                  _OpenBadge(open: c.isOpen),
                ]),
                if (c.description != null) ...[
                  const SizedBox(height: 2),
                  Text(c.description!, style: t.textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                ],
                const SizedBox(height: 8),
                Wrap(spacing: 16, runSpacing: 4, children: [
                  _Info(Icons.people_outline, '${c.waitingCount} waiting'),
                  _Info(Icons.timer_outlined, '~${c.estimatedWaitMin} min'),
                  _Info(Icons.campaign_outlined, 'Now: ${c.nowServing ?? '-'}'),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _OpenBadge extends StatelessWidget {
  final bool open;
  const _OpenBadge({required this.open});

  @override
  Widget build(BuildContext context) {
    final color = open ? const Color(0xFF1F9D55) : const Color(0xFFD14343);
    return Text(open ? 'OPEN' : 'CLOSED', style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 12));
  }
}

class _Info extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Info(this.icon, this.text);

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
        const SizedBox(width: 4),
        Text(text, style: Theme.of(context).textTheme.bodySmall),
      ]);
}

class MyTicketsTab extends StatefulWidget {
  const MyTicketsTab({super.key});

  @override
  State<MyTicketsTab> createState() => _MyTicketsTabState();
}

class _MyTicketsTabState extends State<MyTicketsTab> {
  List<QueueTicket>? _items;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final items = await QueueApi.tickets();
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _open(QueueTicket t) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => TicketDetailScreen(ticketId: t.id)));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_error != null && _items == null) {
      body = MessageView.error(_error!, _load);
    } else if (_items == null) {
      return const LoadingView(text: 'Loading your tickets...');
    } else if (_items!.isEmpty) {
      body = const MessageView(
        icon: Icons.confirmation_number_outlined,
        title: 'No tickets yet',
        message: 'Open the Counters tab and choose a service to get a queue number.',
      );
    } else {
      final active = _items!.where((t) => t.isActive).toList();
      final history = _items!.where((t) => !t.isActive).toList();
      body = ListView(padding: const EdgeInsets.all(16), children: [
        if (active.isNotEmpty) ...[
          const _SectionTitle('Active'),
          ...active.map((t) => MaxWidth(child: TicketTile(ticket: t, onTap: () => _open(t), highlight: true))),
        ],
        if (history.isNotEmpty) ...[
          const _SectionTitle('History'),
          ...history.map((t) => MaxWidth(child: TicketTile(ticket: t, onTap: () => _open(t)))),
        ],
      ]);
    }
    return RefreshIndicator(onRefresh: _load, child: body);
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary)),
      );
}

/// Ticket row used in user and operator lists.
class TicketTile extends StatelessWidget {
  final QueueTicket ticket;
  final VoidCallback onTap;
  final bool highlight;
  final bool showUser;
  final Widget? trailing;

  const TicketTile({super.key, required this.ticket, required this.onTap, this.highlight = false, this.showUser = false, this.trailing});

  @override
  Widget build(BuildContext context) {
    final t = ticket;
    final scheme = Theme.of(context).colorScheme;
    final sub = <String>[
      if (showUser) t.userName else t.counterName,
      '${fmtDate(t.ticketDate)} ${fmtTime(t.createdAt)}',
      if (t.status == 'waiting') '${t.peopleAhead} ahead',
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: highlight ? scheme.primaryContainer.withAlpha(120) : null,
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: Text(t.ticketCode,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
        title: Text(showUser ? '${t.counterCode} · ${t.counterName}' : t.counterName, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          sub + ((t.note != null && t.note!.isNotEmpty) ? '\n"${t.note}"' : ''),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: trailing ?? StatusChip(t.status),
      ),
    );
  }
}
