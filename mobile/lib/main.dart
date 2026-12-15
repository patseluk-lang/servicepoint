import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/api_exception.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/login_screen.dart';
import 'features/work_orders/dashboard_screen.dart';
import 'features/work_orders/widgets.dart';
import 'offline/photo_store.dart';
import 'offline/sqlite_local_store.dart';
import 'offline/sync_controller.dart';
import 'providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await SqliteLocalStore.open();
  final photos = await PhotoStore.open();
  runApp(
    // Automatic retries are off: a failed request is shown to the technician with a "Try again" button.
    ProviderScope(
      retry: (retryCount, error) => null,
      overrides: [
        localStoreProvider.overrideWithValue(store),
        photoStoreProvider.overrideWithValue(photos),
      ],
      child: const ServicePointApp(),
    ),
  );
}

final _navigatorKey = GlobalKey<NavigatorState>();

class ServicePointApp extends ConsumerWidget {
  const ServicePointApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);

    // When the session ends on any screen, close everything that was opened on top of the home screen.
    ref.listen(authProvider, (previous, next) {
      if (previous?.value != null && next is AsyncData && next.value == null) {
        _navigatorKey.currentState?.popUntil((route) => route.isFirst);
      }
    });

    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'ServicePoint',
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal)),
      home: switch (auth) {
        AsyncData(value: null) => const LoginScreen(),
        AsyncData() => const _SignedIn(),
        AsyncError(:final error) => Scaffold(
            body: LoadError(
              message: error is ApiException ? error.message : 'Something went wrong.',
              onRetry: () => ref.invalidate(authProvider),
            ),
          ),
        _ => const Scaffold(body: Center(child: CircularProgressIndicator())),
      },
    );
  }
}

/// Keeps the sync running while a technician is signed in, and stops it after sign-out.
class _SignedIn extends ConsumerWidget {
  const _SignedIn();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(syncProvider);
    return const DashboardScreen();
  }
}
