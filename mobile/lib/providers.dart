import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config.dart';
import 'core/api_client.dart';
import 'core/token_store.dart';
import 'features/auth/auth_controller.dart';
import 'offline/local_store.dart';
import 'offline/photo_store.dart';
import 'offline/sync_engine.dart';

final tokenStoreProvider = Provider<TokenStore>((ref) => SecureTokenStore());

/// Opened in main() before the app starts and passed in as an override.
final localStoreProvider = Provider<LocalStore>((ref) {
  throw UnimplementedError('localStoreProvider must be overridden in main()');
});

/// Opened in main() too: it needs the app documents folder.
final photoStoreProvider = Provider<PhotoStore>((ref) {
  throw UnimplementedError('photoStoreProvider must be overridden in main()');
});

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    baseUrl: apiBaseUrl,
    tokens: ref.watch(tokenStoreProvider),
    // Read lazily: the auth controller itself uses this client.
    onSessionExpired: () => ref.read(authProvider.notifier).sessionExpired(),
  );
});

final syncEngineProvider = Provider<SyncEngine>((ref) {
  return SyncEngine(
    api: ref.watch(apiClientProvider),
    store: ref.watch(localStoreProvider),
    photos: ref.watch(photoStoreProvider),
  );
});
