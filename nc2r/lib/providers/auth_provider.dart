import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_user.dart';
import '../services/api_service.dart';
import '../services/offline_session.dart';
import '../services/social_auth_service.dart';
import 'api_provider.dart';
import 'refresh_provider.dart';

/// Holds the logged-in user. `null` when logged out.
/// The Sanctum token lives on [ApiService] (attached to every request)
/// and is persisted in secure storage so sessions survive restarts.
class AuthNotifier extends AsyncNotifier<AppUser?> {
  DateTime? _lastActive;
  bool get _offlineEnabled =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  OfflineSessionStore get _sessionStore =>
      OfflineSessionStore(ref.read(tokenStorageProvider));

  @override
  Future<AppUser?> build() async {
    ref.listen(refreshTickProvider, (_, _) {
      unawaited(
        ref.read(apiServiceProvider).syncActivity().catchError((
          Object error,
          StackTrace stack,
        ) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stack,
              library: 'activity synchronization',
            ),
          );
        }),
      );
      unawaited(
        recordActivity().catchError((Object error, StackTrace stack) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stack,
              library: 'offline session',
            ),
          );
          return false;
        }),
      );
    });
    final storage = ref.read(tokenStorageProvider);
    final token = await storage.read();
    if (token == null) return null;

    final api = ref.read(apiServiceProvider);
    api.setToken(token);

    final storedSession = _offlineEnabled ? await _sessionStore.read() : null;
    final session = storedSession?.token == token ? storedSession : null;
    if (session != null && !session.isValidAt(DateTime.now().toUtc())) {
      api.setToken(null);
      await storage.clear();
      await _sessionStore.clear();
      return null;
    }

    try {
      final user = await api.fetchUser();
      await _saveActivity(user);
      return user;
    } on ApiException catch (error) {
      if (_offlineEnabled &&
          error.isConnectionFailure &&
          session != null &&
          !session.user.isAdmin &&
          !session.user.isViewer) {
        await _saveActivity(session.user);
        return session.user;
      }
      if (error.statusCode != 401 && error.statusCode != 403) rethrow;
      api.setToken(null);
      await storage.clear();
      if (_offlineEnabled) await _sessionStore.clear();
      return null;
    }
  }

  Future<void> _saveActivity(AppUser user) async {
    ref.read(apiServiceProvider).setCurrentUser(user.id);
    if (!_offlineEnabled) return;
    if (user.isAdmin || user.isViewer) {
      await _sessionStore.clear();
      _lastActive = null;
      return;
    }
    final token = await ref.read(tokenStorageProvider).read();
    if (token == null) {
      throw StateError('Cannot save a session without a token.');
    }
    final now = DateTime.now().toUtc();
    await _sessionStore.write(user, now, token);
    _lastActive = now;
  }

  /// Returns false if the learner's three-day inactivity limit has expired.
  Future<bool> recordActivity() async {
    final user = state.value;
    if (!_offlineEnabled || user == null || user.isAdmin || user.isViewer) {
      return true;
    }
    final lastActive = _lastActive;
    final now = DateTime.now().toUtc();
    if (lastActive == null ||
        !OfflineSession.isActiveWithinLimit(lastActive, now)) {
      ref.read(apiServiceProvider).setToken(null);
      await ref.read(tokenStorageProvider).clear();
      await _sessionStore.clear();
      _lastActive = null;
      state = const AsyncValue.data(null);
      return false;
    }
    await _saveActivity(user);
    return true;
  }

  /// Returns the email to verify when the account needs a code, otherwise null.
  Future<String?> login(String email, String password) async {
    state = const AsyncValue.loading();
    try {
      final api = ref.read(apiServiceProvider);
      final result = await api.login(email, password);
      api.setToken(result.token);
      await ref.read(tokenStorageProvider).write(result.token);
      await _saveActivity(result.user);
      state = AsyncValue.data(result.user);
      return null;
    } on ApiException catch (e) {
      if (e.code == 'email_unverified') {
        state = const AsyncValue.data(null);
        return email;
      }
      state = AsyncValue.error(e, StackTrace.current);
      return null;
    } catch (e, st) {
      state = AsyncValue.error(e, st);
      return null;
    }
  }

  /// Returns the email to verify once the code has been sent, otherwise null.
  Future<String?> register(String name, String email) async {
    state = const AsyncValue.loading();
    try {
      await ref.read(apiServiceProvider).register(name, email);
      state = const AsyncValue.data(null);
      return email;
    } catch (e, st) {
      state = AsyncValue.error(e, st);
      return null;
    }
  }

  /// Confirms the emailed code. Returns a setup token when a password must be
  /// chosen next, or null if the user was signed in. Errors are rethrown
  /// so the OTP screen can show them without replacing the pending step.
  Future<String?> verifyEmail(String email, String code) async {
    final result = await ref.read(apiServiceProvider).verifyEmail(email, code);
    if (result.setupToken != null) return result.setupToken;
    await _signIn(result.user!, result.token!);
    return null;
  }

  Future<void> setPassword(
    String email,
    String setupToken,
    String password,
    String passwordConfirmation,
  ) async {
    final result = await ref
        .read(apiServiceProvider)
        .setPassword(email, setupToken, password, passwordConfirmation);
    await _signIn(result.user, result.token);
  }

  Future<void> _signIn(AppUser user, String token) async {
    ref.read(apiServiceProvider).setToken(token);
    await ref.read(tokenStorageProvider).write(token);
    await _saveActivity(user);
    state = AsyncValue.data(user);
  }

  Future<void> resendVerification(String email) =>
      ref.read(apiServiceProvider).resendVerification(email);

  /// Runs a social sign-in. A cancelled provider screen leaves state untouched.
  Future<void> loginWithGoogle() => _social(
    (social) => social.googleIdToken(),
    (api, token) => api.loginWithGoogle(token),
  );

  Future<void> loginWithFacebook() => _social(
    (social) => social.facebookAccessToken(),
    (api, token) => api.loginWithFacebook(token),
  );

  Future<void> _social(
    Future<String> Function(SocialAuthService) getToken,
    Future<({AppUser user, String token})> Function(ApiService, String)
    exchange,
  ) async {
    final previous = state;
    state = const AsyncValue.loading();
    try {
      final providerToken = await getToken(SocialAuthService());
      final api = ref.read(apiServiceProvider);
      final result = await exchange(api, providerToken);
      api.setToken(result.token);
      await ref.read(tokenStorageProvider).write(result.token);
      await _saveActivity(result.user);
      state = AsyncValue.data(result.user);
    } on SocialLoginCancelled {
      state = previous;
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> logout() async {
    final api = ref.read(apiServiceProvider);
    try {
      await api.logout();
    } on ApiException catch (error) {
      if (error.isConnectionFailure) {
        await api.recordActivity('Signed out locally while offline');
      }
      rethrow;
    } finally {
      api.setToken(null);
      await ref.read(tokenStorageProvider).clear();
      if (_offlineEnabled) await _sessionStore.clear();
      _lastActive = null;
      state = const AsyncValue.data(null);
    }
  }

  Future<void> updateName(String name) async {
    final updated = await ref.read(apiServiceProvider).updateProfile(name);
    state = AsyncValue.data(updated);
  }

  Future<void> updateProfileDetails({
    required String name,
    required String bio,
    required String phone,
    required String location,
  }) async {
    final updated = await ref
        .read(apiServiceProvider)
        .updateProfile(name, bio: bio, phone: phone, location: location);
    state = AsyncValue.data(updated);
  }

  Future<void> uploadAvatar(String filePath) async {
    final updated = await ref.read(apiServiceProvider).uploadAvatar(filePath);
    state = AsyncValue.data(updated);
  }

  Future<void> removeAvatar() async {
    final updated = await ref.read(apiServiceProvider).removeAvatar();
    state = AsyncValue.data(updated);
  }
}

final authProvider = AsyncNotifierProvider<AuthNotifier, AppUser?>(
  AuthNotifier.new,
);

/// Convenience selector: true while a user is logged in.
final isLoggedInProvider = Provider<bool>(
  (ref) => ref.watch(authProvider).value != null,
);
