import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nc2r/models/app_user.dart';
import 'package:nc2r/providers/api_provider.dart';
import 'package:nc2r/providers/auth_provider.dart';
import 'package:nc2r/services/api_service.dart';
import 'package:nc2r/services/offline_session.dart';
import 'package:nc2r/services/token_storage.dart';

const user = AppUser(
  id: 1,
  name: 'Learner',
  email: 'learner@example.test',
  role: 'user',
  certificateUrl: null,
);

class _Storage extends TokenStorage {
  String? token = 'token';
  String? session;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> clear() async => token = null;

  @override
  Future<String?> readOfflineSession() async => session;

  @override
  Future<void> writeOfflineSession(String value) async => session = value;

  @override
  Future<void> clearOfflineSession() async => session = null;
}

class _Api extends ApiService {
  _Api(this.error);
  final ApiException error;
  int requests = 0;

  @override
  Future<AppUser> fetchUser() async {
    requests++;
    throw error;
  }
}

void main() {
  test('inactivity expires at three days and rejects a reversed clock', () {
    final lastActive = DateTime.utc(2026, 1, 1);
    final session = OfflineSession(
      user: user,
      lastActive: lastActive,
      token: 'token',
    );
    expect(session.isValidAt(lastActive.add(const Duration(days: 3))), isFalse);
    expect(
      session.isValidAt(lastActive.add(const Duration(days: 3, seconds: -1))),
      isTrue,
    );
    expect(
      session.isValidAt(lastActive.subtract(const Duration(seconds: 1))),
      isFalse,
    );
  });

  group('Android session restoration', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    Future<({ProviderContainer container, _Storage storage, _Api api})> start(
      DateTime lastActive,
      ApiException error,
    ) async {
      final storage = _Storage()
        ..session = jsonEncode({
          'user': user.toJson(),
          'last_active': lastActive.toUtc().toIso8601String(),
          'token': 'token',
        });
      final api = _Api(error);
      final container = ProviderContainer(
        overrides: [
          tokenStorageProvider.overrideWithValue(storage),
          apiServiceProvider.overrideWithValue(api),
        ],
      );
      addTearDown(container.dispose);
      return (container: container, storage: storage, api: api);
    }

    test('restores a recent learner when the server is unreachable', () async {
      final setup = await start(
        DateTime.now().toUtc().subtract(const Duration(days: 2)),
        const ApiException('offline', isConnectionFailure: true),
      );
      final restored = await setup.container.read(authProvider.future);
      expect(restored?.id, user.id);
      expect(setup.storage.token, 'token');
      final session = await OfflineSessionStore(setup.storage).read();
      expect(
        session!.lastActive.isAfter(
          DateTime.now().toUtc().subtract(const Duration(minutes: 1)),
        ),
        isTrue,
      );
    });

    test(
      'expired inactivity clears the session before contacting server',
      () async {
        final setup = await start(
          DateTime.now().toUtc().subtract(const Duration(days: 3, minutes: 1)),
          const ApiException('offline', isConnectionFailure: true),
        );
        expect(await setup.container.read(authProvider.future), isNull);
        expect(setup.api.requests, 0);
        expect(setup.storage.token, isNull);
        expect(setup.storage.session, isNull);
      },
    );

    test('revoked token does not allow cached offline sign-in', () async {
      final setup = await start(
        DateTime.now().toUtc(),
        const ApiException('Unauthorized', statusCode: 401),
      );
      expect(await setup.container.read(authProvider.future), isNull);
      expect(setup.storage.token, isNull);
      expect(setup.storage.session, isNull);
    });

    test('a cached session cannot be restored for a different token', () async {
      final setup = await start(
        DateTime.now().toUtc(),
        const ApiException('offline', isConnectionFailure: true),
      );
      setup.storage.token = 'different-token';
      await expectLater(
        setup.container.read(authProvider.future),
        throwsA(isA<ApiException>()),
      );
      expect(setup.storage.token, 'different-token');
    });
  });
}
