import 'package:flutter/material.dart';

import '../../models/work_order.dart';

String formatDateTime(DateTime value) {
  final d = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}';
}

Color priorityColor(String priority, ColorScheme scheme) {
  return switch (priority) {
    'CRITICAL' => scheme.error,
    'HIGH' => Colors.orange.shade700,
    'NORMAL' => scheme.primary,
    _ => scheme.outline,
  };
}

class PriorityBadge extends StatelessWidget {
  const PriorityBadge(this.priority, {super.key});

  final String priority;

  @override
  Widget build(BuildContext context) {
    final color = priorityColor(priority, Theme.of(context).colorScheme);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(border: Border.all(color: color), borderRadius: BorderRadius.circular(12)),
      child: Text(priority, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

class StatusText extends StatelessWidget {
  const StatusText(this.status, {super.key});

  final String status;

  @override
  Widget build(BuildContext context) {
    return Text(WorkOrderStatus.label(status), style: Theme.of(context).textTheme.labelLarge);
  }
}

/// Error text with a retry button, used while loading screens.
class LoadError extends StatelessWidget {
  const LoadError({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}
