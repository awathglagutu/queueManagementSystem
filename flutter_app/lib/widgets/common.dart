import 'package:flutter/material.dart';

import '../services/api_client.dart';

/// Shared UI pieces: loading/empty/error states, status chips, snack bars, formatting.

class LoadingView extends StatelessWidget {
  final String text;
  const LoadingView({super.key, this.text = 'Loading...'});

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(text, style: Theme.of(context).textTheme.bodyMedium),
        ]),
      );
}

/// Used for both empty and error states. Wrapped in a ListView so pull-to-refresh still works.
class MessageView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool isError;

  const MessageView({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.isError = false,
  });

  factory MessageView.error(Object error, VoidCallback onRetry) {
    final network = error is ApiException && error.isNetworkError;
    return MessageView(
      icon: network ? Icons.wifi_off_rounded : Icons.error_outline_rounded,
      title: network ? 'Connection problem' : 'Something went wrong',
      message: error.toString(),
      actionLabel: 'Try again',
      onAction: onRetry,
      isError: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 64, color: isError ? scheme.error : scheme.outline),
                  const SizedBox(height: 16),
                  Text(title, style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
                  if (message != null) ...[
                    const SizedBox(height: 8),
                    Text(message!, textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
                  ],
                  if (actionLabel != null && onAction != null) ...[
                    const SizedBox(height: 20),
                    FilledButton.tonalIcon(onPressed: onAction, icon: const Icon(Icons.refresh), label: Text(actionLabel!)),
                  ],
                ]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String statusLabel(String s) => switch (s) {
      'waiting' => 'Waiting',
      'called' => 'Called',
      'serving' => 'Serving',
      'completed' => 'Completed',
      'cancelled' => 'Cancelled',
      'no_show' => 'No-show',
      _ => s,
    };

/// Wording for operator action buttons.
String actionLabel(String s) => switch (s) {
      'called' => 'Call',
      'serving' => 'Start serving',
      'completed' => 'Complete',
      'no_show' => 'No-show',
      'waiting' => 'Back to queue',
      'cancelled' => 'Cancel',
      _ => s,
    };

Color statusColor(String s) => switch (s) {
      'waiting' => const Color(0xFF1E6FD9),
      'called' => const Color(0xFFE08A00),
      'serving' => const Color(0xFF7B4DDB),
      'completed' => const Color(0xFF1F9D55),
      'cancelled' => const Color(0xFF6B7280),
      'no_show' => const Color(0xFFD14343),
      _ => Colors.grey,
    };

class StatusChip extends StatelessWidget {
  final String status;
  const StatusChip(this.status, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Color.alphaBlend(c.withAlpha(30), Colors.white),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.withAlpha(90)),
      ),
      child: Text(statusLabel(status), style: TextStyle(color: c, fontWeight: FontWeight.w600, fontSize: 12)),
    );
  }
}

void showMessage(BuildContext context, String text, {bool error = false}) {
  final scheme = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text),
      backgroundColor: error ? scheme.error : null,
      behavior: SnackBarBehavior.floating,
    ));
}

Future<bool> confirm(BuildContext context, String title, String message, {String ok = 'Yes', bool danger = false}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error) : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(ok),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// "2026-12-05 08:50:00" -> "08:50"
String fmtTime(String? dt) => (dt != null && dt.length >= 16) ? dt.substring(11, 16) : '-';

/// "2026-12-05" -> "5 Dec 2026"
String fmtDate(String? d) {
  if (d == null || d.length < 10) return '-';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final p = d.substring(0, 10).split('-');
  final m = int.tryParse(p[1]) ?? 1;
  return '${int.tryParse(p[2]) ?? p[2]} ${months[(m - 1).clamp(0, 11)]} ${p[0]}';
}

String todayString() {
  final n = DateTime.now();
  return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

/// Full-width primary button with built-in loading spinner.
class BusyButton extends StatelessWidget {
  final bool busy;
  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;

  const BusyButton({super.key, required this.busy, required this.onPressed, required this.label, this.icon});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        height: 50,
        child: FilledButton.icon(
          onPressed: busy ? null : onPressed,
          icon: busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
              : Icon(icon ?? Icons.check),
          label: Text(busy ? 'Please wait...' : label),
        ),
      );
}

/// Inline red banner for errors returned by the API (e.g. business rule rejections).
class ErrorBanner extends StatelessWidget {
  final String message;
  const ErrorBanner(this.message, {super.key});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(color: s.errorContainer, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Icon(Icons.error_outline, color: s.onErrorContainer),
        const SizedBox(width: 10),
        Expanded(child: Text(message, style: TextStyle(color: s.onErrorContainer))),
      ]),
    );
  }
}

/// Keeps content readable on tablets / landscape by capping its width.
class MaxWidth extends StatelessWidget {
  final Widget child;
  final double width;
  const MaxWidth({super.key, required this.child, this.width = 640});

  @override
  Widget build(BuildContext context) =>
      Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: width), child: child));
}
