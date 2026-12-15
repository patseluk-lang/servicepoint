import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config.dart';
import '../../core/api_exception.dart';
import 'auth_controller.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).value;

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(leading: const Icon(Icons.person_outline), title: Text(user?.fullName ?? ''), subtitle: const Text('Name')),
          ListTile(leading: const Icon(Icons.email_outlined), title: Text(user?.email ?? ''), subtitle: const Text('Email')),
          ListTile(leading: const Icon(Icons.badge_outlined), title: Text(user?.role ?? ''), subtitle: const Text('Role')),
          const ListTile(leading: Icon(Icons.dns_outlined), title: Text(apiBaseUrl), subtitle: Text('Server')),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            icon: const Icon(Icons.logout),
            label: const Text('Sign out'),
            onPressed: () async {
              // Take what is needed first: after sign-out this screen is gone and its ref cannot be used.
              final auth = ref.read(authProvider.notifier);
              final messenger = ScaffoldMessenger.of(context);
              try {
                await auth.logout();
              } on ApiException catch (e) {
                messenger.showSnackBar(SnackBar(content: Text(e.message), duration: const Duration(seconds: 6)));
              }
            },
          ),
        ],
      ),
    );
  }
}
