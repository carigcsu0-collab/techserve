import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persists the Sanctum token in platform secure storage
/// (Keychain on iOS, EncryptedSharedPreferences/Keystore on Android).
class TokenStorage {
  static const _key = 'auth_token';
  static const _sessionKey = 'offline_session';

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  Future<String?> read() => _storage.read(key: _key);

  Future<void> write(String token) => _storage.write(key: _key, value: token);

  Future<void> clear() => _storage.delete(key: _key);

  Future<String?> readOfflineSession() => _storage.read(key: _sessionKey);

  Future<void> writeOfflineSession(String value) =>
      _storage.write(key: _sessionKey, value: value);

  Future<void> clearOfflineSession() => _storage.delete(key: _sessionKey);
}
