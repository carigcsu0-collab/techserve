import 'dart:convert';

import '../models/app_user.dart';
import 'token_storage.dart';

class OfflineSession {
  const OfflineSession({
    required this.user,
    required this.lastActive,
    required this.token,
  });

  final AppUser user;
  final DateTime lastActive;
  final String token;

  bool isValidAt(DateTime now) => isActiveWithinLimit(lastActive, now);

  static bool isActiveWithinLimit(DateTime lastActive, DateTime now) {
    final elapsed = now.difference(lastActive);
    return !elapsed.isNegative && elapsed < const Duration(days: 3);
  }
}

class OfflineSessionStore {
  OfflineSessionStore(this._storage);

  final TokenStorage _storage;

  Future<OfflineSession?> read() async {
    final raw = await _storage.readOfflineSession();
    if (raw == null) return null;
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return OfflineSession(
      user: AppUser.fromJson(json['user'] as Map<String, dynamic>),
      lastActive: DateTime.parse(json['last_active'] as String),
      token: json['token'] as String,
    );
  }

  Future<void> write(AppUser user, DateTime lastActive, String token) =>
      _storage.writeOfflineSession(
        jsonEncode({
          'user': user.toJson(),
          'last_active': lastActive.toUtc().toIso8601String(),
          'token': token,
        }),
      );

  Future<void> clear() => _storage.clearOfflineSession();
}
