import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/work_order.dart';
import 'work_orders_repository.dart';

class DiagnosticsScreen extends ConsumerStatefulWidget {
  const DiagnosticsScreen({super.key, required this.order});

  final WorkOrder order;

  @override
  ConsumerState<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends ConsumerState<DiagnosticsScreen> {
  late final _text = TextEditingController(text: widget.order.diagnosticsText ?? '');
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    final text = _text.text.trim();
    await runLocalChange(ref, widget.order.id, (repo) => repo.recordDiagnostics(widget.order, text));
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Diagnostics ${widget.order.number}')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(widget.order.problemDescription),
            const SizedBox(height: 16),
            TextFormField(
              controller: _text,
              minLines: 5,
              maxLines: 12,
              maxLength: 5000,
              decoration: const InputDecoration(
                labelText: 'What did you find?',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Describe the diagnostics result' : null,
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _save, child: const Text('Save diagnostics')),
          ],
        ),
      ),
    );
  }
}
