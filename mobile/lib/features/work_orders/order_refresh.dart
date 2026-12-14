import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'work_orders_repository.dart';

/// Reloads one work order and the technician's list after a change or a failed change.
void refreshOrder(WidgetRef ref, String id) {
  ref.invalidate(workOrderProvider(id));
  ref.invalidate(myWorkOrdersProvider);
}
