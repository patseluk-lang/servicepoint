import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:servicepoint/features/work_orders/work_order_details_screen.dart';
import 'package:servicepoint/offline/photo_store.dart';
import 'package:servicepoint/offline/queue_entry.dart';
import 'package:servicepoint/providers.dart';

import 'api_client_test.dart' show MemoryTokenStore;
import 'support/fixtures.dart';
import 'support/memory_local_store.dart';

// The second text is a comment written with the Ukrainian keyboard.
const _texts = ['Bearing is noisy', 'Шумить підшипник'];

void main() {
  for (final text in _texts) {
    testWidgets('a comment typed in the dialog is queued and shown in the work order: $text', (tester) async {
      tester.view.physicalSize = const Size(1080, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final store = MemoryLocalStore();
      await store.saveServerOrder(orderJson());
      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            localStoreProvider.overrideWithValue(store),
            tokenStoreProvider.overrideWithValue(MemoryTokenStore()),
            photoStoreProvider.overrideWithValue(PhotoStore(Directory.systemTemp)),
          ],
          child: const MaterialApp(home: WorkOrderDetailsScreen(workOrderId: 'wo-1')),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add comment'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), text);
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      expect(store.entries.single.type, QueueEntry.comment);
      expect(store.entries.single.payload['text'], text);
      expect(find.text('Comments'), findsOneWidget);

      // Removing the scope stops the periodic sync timer.
      await tester.pumpWidget(const SizedBox());
    });
  }
}
