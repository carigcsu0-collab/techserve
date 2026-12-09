import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nc2r/models/app_user.dart';
import 'package:nc2r/providers/api_provider.dart';
import 'package:nc2r/providers/auth_provider.dart';
import 'package:nc2r/services/api_service.dart';
import 'package:nc2r/widgets/push_registration.dart';

class _Auth extends AuthNotifier {
  @override
  Future<AppUser?> build() async => const AppUser(
    id: 1,
    name: 'Learner',
    email: 'learner@example.test',
    role: 'user',
    certificateUrl: null,
  );
}

class _Api extends ApiService {
  final reports = <(String, String)>[];

  @override
  Future<void> reportPushDiagnostic(String stage, String code) async {
    reports.add((stage, code));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('classifies known Firebase errors without returning their messages', () {
    expect(
      pushDiagnosticCode(
        FirebaseException(
          plugin: 'firebase_messaging',
          code: 'unknown',
          message: 'java.io.IOException: SERVICE_NOT_AVAILABLE private-data',
        ),
      ),
      'service_unavailable',
    );
    expect(
      pushDiagnosticCode(
        PlatformException(code: 'unknown', message: 'FIS_AUTH_ERROR'),
      ),
      'firebase_auth',
    );
    expect(
      pushDiagnosticCode(
        PlatformException(code: 'unknown', message: 'private-data'),
      ),
      'other',
    );
  });

  test(
    'classifies device registration failures without exposing their text',
    () {
      expect(
        pushDiagnosticCode(const ApiException('private-data', statusCode: 500)),
        'api_server_error',
      );
      expect(
        pushDiagnosticCode(
          const ApiException('private-data', isConnectionFailure: true),
        ),
        'network',
      );
    },
  );

  testWidgets('reports initialization failures to the API', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.firebase_core_platform_interface.FirebaseCoreHostApi.initializeCore',
      StandardMessageCodec(),
    );
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler(
      channel,
      (message) async => ['unknown', 'SERVICE_NOT_AVAILABLE', null],
    );
    final previousErrorHandler = FlutterError.onError;
    final errors = <FlutterErrorDetails>[];
    FlutterError.onError = errors.add;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      FlutterError.onError = previousErrorHandler;
      tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler(
        channel,
        null,
      );
    });
    final api = _Api();
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(_Auth.new),
        apiServiceProvider.overrideWithValue(api),
      ],
    );
    addTearDown(container.dispose);
    await container.read(authProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: PushRegistration(userId: 1, child: Text('Course')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    FlutterError.onError = previousErrorHandler;
    debugDefaultTargetPlatformOverride = null;
    expect(api.reports, [('initialize', 'service_unavailable')]);
    expect(errors, hasLength(1));
    expect(
      find.text(
        'Push notifications are unavailable. Check your connection and notification settings.',
      ),
      findsOneWidget,
    );
  });
}
