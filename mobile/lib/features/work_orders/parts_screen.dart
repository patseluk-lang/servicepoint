import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_exception.dart';
import '../../models/spare_part.dart';
import '../../models/work_order.dart';
import 'action_errors.dart';
import 'order_refresh.dart';
import 'widgets.dart';
import 'work_orders_repository.dart';

/// Spare parts used in one work order. Parts are written off from stock only when the work order is completed.
class PartsScreen extends ConsumerStatefulWidget {
  const PartsScreen({super.key, required this.workOrderId});

  final String workOrderId;

  @override
  ConsumerState<PartsScreen> createState() => _PartsScreenState();
}

class _PartsScreenState extends ConsumerState<PartsScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() change) async {
    setState(() => _busy = true);
    try {
      await change();
    } on ApiException catch (e) {
      if (mounted) {
        showActionError(context, e);
      }
    } finally {
      refreshOrder(ref, widget.workOrderId);
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _add(WorkOrder order) async {
    final picked = await Navigator.of(context).push<SparePart>(
      MaterialPageRoute(builder: (_) => const PartPickerScreen()),
    );
    if (picked == null || !mounted) {
      return;
    }
    final quantity = await askQuantity(context, picked);
    if (quantity == null) {
      return;
    }
    await _run(() => ref.read(workOrdersRepositoryProvider).setPart(order, picked.id, quantity));
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(workOrderProvider(widget.workOrderId));

    return Scaffold(
      appBar: AppBar(title: const Text('Parts used')),
      floatingActionButton: switch (async) {
        AsyncData(:final value) when !value.isClosed => FloatingActionButton.extended(
            onPressed: _busy ? null : () => _add(value),
            icon: const Icon(Icons.add),
            label: const Text('Add part'),
          ),
        _ => null,
      },
      body: switch (async) {
        AsyncData(:final value) => value.parts.isEmpty
            ? const Center(child: Text('No parts recorded yet'))
            : ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
                children: [
                  for (final line in value.parts)
                    Card(
                      child: ListTile(
                        title: Text(line.name),
                        subtitle: Text(
                          '${line.sku}  ${formatQuantity(line.quantity)} ${line.unit}'
                          '${line.enoughStock ? '' : '\nNot enough in stock'}',
                          style: line.enoughStock ? null : TextStyle(color: Theme.of(context).colorScheme.error),
                        ),
                        isThreeLine: !line.enoughStock,
                        trailing: value.isClosed
                            ? null
                            : IconButton(
                                tooltip: 'Remove',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: _busy
                                    ? null
                                    : () => _run(() => ref.read(workOrdersRepositoryProvider).removePart(value, line.id)),
                              ),
                      ),
                    ),
                ],
              ),
        AsyncError(:final error) => LoadError(
            message: error is ApiException ? error.message : 'Could not load the work order.',
            onRetry: () => refreshOrder(ref, widget.workOrderId),
          ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

Future<double?> askQuantity(BuildContext context, SparePart part) {
  final controller = TextEditingController();
  final formKey = GlobalKey<FormState>();
  return showDialog<double>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(part.name),
      content: Form(
        key: formKey,
        child: TextFormField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Quantity, ${part.unit}',
            helperText: 'In stock: ${formatQuantity(part.quantityOnHand)} ${part.unit}',
          ),
          validator: (v) => parseQuantity(v ?? '') == null ? 'A positive number, up to 3 decimals' : null,
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (formKey.currentState!.validate()) {
              Navigator.of(context).pop(parseQuantity(controller.text));
            }
          },
          child: const Text('Add'),
        ),
      ],
    ),
  );
}

class PartPickerScreen extends ConsumerStatefulWidget {
  const PartPickerScreen({super.key});

  @override
  ConsumerState<PartPickerScreen> createState() => _PartPickerScreenState();
}

class _PartPickerScreenState extends ConsumerState<PartPickerScreen> {
  String _search = '';
  late Future<List<SparePart>> _parts = _load();

  Future<List<SparePart>> _load() => ref.read(workOrdersRepositoryProvider).searchParts(_search);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Choose a part')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Name or SKU',
                border: OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.search,
              onSubmitted: (value) => setState(() {
                _search = value;
                _parts = _load();
              }),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<SparePart>>(
              future: _parts,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  final error = snapshot.error;
                  return LoadError(
                    message: error is ApiException ? error.message : 'Could not load the catalogue.',
                    onRetry: () => setState(() => _parts = _load()),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final parts = snapshot.data!;
                if (parts.isEmpty) {
                  return const Center(child: Text('Nothing found'));
                }
                return ListView.builder(
                  itemCount: parts.length,
                  itemBuilder: (context, i) {
                    final part = parts[i];
                    final empty = part.quantityOnHand <= 0;
                    return ListTile(
                      title: Text(part.name),
                      subtitle: Text('${part.sku}  in stock ${formatQuantity(part.quantityOnHand)} ${part.unit}'),
                      trailing: empty ? Icon(Icons.warning_amber, color: Theme.of(context).colorScheme.error) : null,
                      onTap: () => Navigator.of(context).pop(part),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
