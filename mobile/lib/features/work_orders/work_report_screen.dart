import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/spare_part.dart';
import '../../models/work_order.dart';
import 'work_orders_repository.dart';

/// Reads the time spent. Returns minutes, or null when the text is not 1 to 10080 whole minutes.
int? parseLaborMinutes(String text) {
  final value = int.tryParse(text.trim());
  return (value != null && value >= 1 && value <= 10080) ? value : null;
}

/// Final report. On the server, completing the work order writes off every recorded part in one
/// transaction. Without a connection the completion waits in the queue and is sent later.
class WorkReportScreen extends ConsumerStatefulWidget {
  const WorkReportScreen({super.key, required this.order});

  final WorkOrder order;

  @override
  ConsumerState<WorkReportScreen> createState() => _WorkReportScreenState();
}

class _WorkReportScreenState extends ConsumerState<WorkReportScreen> {
  final _formKey = GlobalKey<FormState>();
  final _work = TextEditingController();
  final _minutes = TextEditingController();

  @override
  void dispose() {
    _work.dispose();
    _minutes.dispose();
    super.dispose();
  }

  Future<void> _complete() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    final work = _work.text.trim();
    final minutes = parseLaborMinutes(_minutes.text)!;
    await runLocalChange(
      ref,
      widget.order.id,
      (repo) => repo.complete(widget.order, workPerformed: work, laborMinutes: minutes),
    );
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final shortage = order.parts.where((p) => !p.enoughStock).toList();

    return Scaffold(
      appBar: AppBar(title: Text('Complete ${order.number}')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _work,
              minLines: 4,
              maxLines: 10,
              maxLength: 5000,
              decoration: const InputDecoration(
                labelText: 'Work performed',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Describe the work performed' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _minutes,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Time spent, minutes', border: OutlineInputBorder()),
              validator: (v) => parseLaborMinutes(v ?? '') == null ? 'Whole minutes from 1 to 10080' : null,
            ),
            const SizedBox(height: 20),
            Text('Parts to write off', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            if (order.parts.isEmpty) const Text('No parts'),
            for (final p in order.parts) Text('${p.name} (${p.sku}): ${formatQuantity(p.quantity)} ${p.unit}'),
            if (shortage.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Not enough in stock: ${shortage.map((p) => p.sku).join(', ')}. '
                'The work order cannot be completed until the stock is replenished or the quantity is corrected.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(onPressed: _complete, child: const Text('Complete work order')),
          ],
        ),
      ),
    );
  }
}
