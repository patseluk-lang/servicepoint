import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config.dart';
import 'core/api_client.dart';
import 'core/token_store.dart';
import 'features/auth/auth_controller.dart';

final tokenStoreProvider = Provider<TokenStore>((ref) => SecureTokenStore());

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    baseUrl: apiBaseUrl,
    tokens: ref.watch(tokenStoreProvider),
    // Read lazily: the auth controller itself uses this client.
    onSessionExpired: () => ref.read(authProvider.notifier).sessionExpired(),
  );
});
