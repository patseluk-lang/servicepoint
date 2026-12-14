import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_exception.dart';
import '../../core/token_store.dart';
import '../../models/user.dart';
import '../../providers.dart';

/// The signed-in technician, or null when nobody is signed in.
class AuthController extends AsyncNotifier<User?> {
  @override
  FutureOr<User?> build() async {
    final tokens = await ref.read(tokenStoreProvider).read();
    if (tokens == null) {
      return null;
    }
    try {
      final json = await ref.read(apiClientProvider).get('/me');
      return User.fromJson(json as Map<String, dynamic>);
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        await ref.read(tokenStoreProvider).clear();
        return null;
      }
      rethrow;
    }
  }

  /// Throws [ApiException] with a message for the user when sign-in fails.
  Future<void> login(String email, String password) async {
    final api = ref.read(apiClientProvider);
    final json = await api.postPublic('/auth/login', {'email': email, 'password': password}) as Map<String, dynamic>;
    final user = User.fromJson(json['user'] as Map<String, dynamic>);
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

    await ref.read(tokenStoreProvider).save(tokens);
    state = AsyncData(user);
  }

  Future<void> logout() async {
    final store = ref.read(tokenStoreProvider);
    final tokens = await store.read();
    if (tokens != null) {
      try {
        await ref.read(apiClientProvider).postPublic('/auth/logout', {'refreshToken': tokens.refreshToken});
      } on ApiException {
        // Signing out locally is enough when the server cannot be reached.
      }
    }
    await store.clear();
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
