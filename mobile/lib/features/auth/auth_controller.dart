import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_exception.dart';
import '../../core/token_store.dart';
import '../../models/user.dart';
import '../../providers.dart';

/// The signed-in technician, or null when nobody is signed in.
class AuthController extends AsyncNotifier<User?> {
  static const _userKey = 'user';

  @override
  FutureOr<User?> build() async {
    final tokens = await ref.read(tokenStoreProvider).read();
    if (tokens == null) {
      return null;
    }
    final store = ref.read(localStoreProvider);
    try {
      final json = await ref.read(apiClientProvider).get('/me') as Map<String, dynamic>;
      await store.setMeta(_userKey, jsonEncode(json));
      return User.fromJson(json);
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        await ref.read(tokenStoreProvider).clear();
        return null;
      }
      // Without a connection the app opens with the last known user and works from the phone's data.
      final cached = await store.meta(_userKey);
      if (e.isNetworkError && cached != null) {
        return User.fromJson(jsonDecode(cached) as Map<String, dynamic>);
      }
      rethrow;
    }
  }

  /// Throws [ApiException] with a message for the user when sign-in fails.
  Future<void> login(String email, String password) async {
    final api = ref.read(apiClientProvider);
    final store = ref.read(localStoreProvider);
    final json = await api.postPublic('/auth/login', {'email': email, 'password': password}) as Map<String, dynamic>;
    final userJson = json['user'] as Map<String, dynamic>;
    final user = User.fromJson(userJson);
    final tokens = Tokens(
      accessToken: json['accessToken'] as String,
      refreshToken: json['refreshToken'] as String,
    );

    if (!user.isTechnician) {
      await api.postPublic('/auth/logout', {'refreshToken': tokens.refreshToken});
      throw const ApiException(
        statusCode: 403,
        code: 'NOT_A_TECHNICIAN',
        message: 'This app is for technicians. Dispatchers and administrators use the web API.',
      );
    }

    // Data on the phone belongs to one technician. A different technician starts clean.
    final previous = await store.meta(_userKey);
    if (previous != null && (jsonDecode(previous) as Map<String, dynamic>)['id'] != user.id) {
      await store.clearAll();
      await ref.read(photoStoreProvider).clear();
    }
    await store.setMeta(_userKey, jsonEncode(userJson));
    await ref.read(tokenStoreProvider).save(tokens);
    state = AsyncData(user);
  }

  /// Refuses while there are actions not sent yet: signing out would lose them.
  Future<void> logout() async {
    final store = ref.read(localStoreProvider);
    if ((await store.queue()).isNotEmpty) {
      throw const ApiException(
        statusCode: 409,
        code: 'UNSENT_CHANGES',
        message: 'Some changes are not sent to the server yet. Connect to the network and sync before signing out.',
      );
    }
    final tokens = await ref.read(tokenStoreProvider).read();
    if (tokens != null) {
      try {
        await ref.read(apiClientProvider).postPublic('/auth/logout', {'refreshToken': tokens.refreshToken});
      } on ApiException {
        // Signing out locally is enough when the server cannot be reached.
      }
    }
    await ref.read(tokenStoreProvider).clear();
    await store.clearAll();
    await ref.read(photoStoreProvider).clear();
    state = const AsyncData(null);
  }

  /// Called by the API client when the refresh token is no longer valid.
  void sessionExpired() {
    // While build() is still running it handles the 401 itself.
    if (state.value != null) {
      state = const AsyncData(null);
    }
  }
}

final authProvider = AsyncNotifierProvider<AuthController, User?>(AuthController.new);
