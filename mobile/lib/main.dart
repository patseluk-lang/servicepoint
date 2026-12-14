import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/api_exception.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/login_screen.dart';
import 'features/work_orders/dashboard_screen.dart';
import 'features/work_orders/widgets.dart';

void main() {
  runApp(
    // Automatic retries are off: a failed request is shown to the technician with a "Try again" button.
    ProviderScope(retry: (retryCount, error) => null, child: const ServicePointApp()),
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
        AsyncData() => const DashboardScreen(),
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
