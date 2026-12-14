import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_exception.dart';
import '../../models/work_order.dart';
import 'action_errors.dart';
import 'order_refresh.dart';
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
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(workOrdersRepositoryProvider).recordDiagnostics(widget.order, _text.text.trim());
      refreshOrder(ref, widget.order.id);
      if (mounted) {
        Navigator.of(context).pop();
      }
    } on ApiException catch (e) {
      refreshOrder(ref, widget.order.id);
      if (mounted) {
        showActionError(context, e);
        setState(() => _busy = false);
      }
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
            FilledButton(
              onPressed: _busy ? null : _save,
              child: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Save diagnostics'),
            ),
          ],
        ),
      ),
    );
  }
}
