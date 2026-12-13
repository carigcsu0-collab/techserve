import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';

import '../providers/api_provider.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';

@visibleForTesting
String pushDiagnosticCode(Object error) {
  if (error is ApiException) {
    if (error.isConnectionFailure) return 'network';
    switch (error.statusCode) {
      case 401:
        return 'api_unauthorized';
      case 403:
        return 'api_forbidden';
      case 404:
        return 'api_not_found';
      case 422:
        return 'api_invalid';
      case 429:
        return 'api_throttled';
    }
    if (error.statusCode != null && error.statusCode! >= 500) {
      return 'api_server_error';
    }
    return 'other';
  }
  final String details;
  if (error is FirebaseException) {
    details = '${error.code} ${error.message ?? ''}'.toUpperCase();
  } else if (error is PlatformException) {
    details = '${error.code} ${error.message ?? ''}'.toUpperCase();
  } else {
    return 'other';
  }
  if (details.contains('SERVICE_NOT_AVAILABLE') ||
      details.contains('SERVICE-UNAVAILABLE')) {
    return 'service_unavailable';
  }
  if (details.contains('FIS_AUTH_ERROR') ||
      details.contains('AUTHENTICATION_FAILED')) {
    return 'firebase_auth';
  }
  if (details.contains('API_KEY_INVALID') ||
      details.contains('INVALID-API-KEY')) {
    return 'invalid_api_key';
  }
  if (details.contains('MISSING_SENDER_ID')) return 'missing_sender_id';
  if (details.contains('MISSING_INSTANCEID_SERVICE')) return 'missing_service';
  if (details.contains('PERMISSION_DENIED') ||
      details.contains('PERMISSION-DENIED')) {
    return 'permission_denied';
  }
  if (details.contains('NETWORK_ERROR') ||
      details.contains('NETWORK-REQUEST-FAILED')) {
    return 'network';
  }
  return 'other';
}

class PushRegistration extends ConsumerStatefulWidget {
  const PushRegistration({
    super.key,
    required this.userId,
    required this.child,
    this.enablePush = true,
  });

  final int userId;
  final Widget child;
  final bool enablePush;

  @override
  ConsumerState<PushRegistration> createState() => _PushRegistrationState();
}

class _PushRegistrationState extends ConsumerState<PushRegistration>
    with WidgetsBindingObserver {
  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<RemoteMessage>? _messageSubscription;
  bool _registering = false;

  bool get _isAndroid =>
      widget.enablePush && !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    if (_isAndroid) {
      WidgetsBinding.instance.addObserver(this);
      unawaited(_register());
    }
  }

  @override
  void dispose() {
    if (_isAndroid) WidgetsBinding.instance.removeObserver(this);
    _tokenSubscription?.cancel();
    _messageSubscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_register());
  }

  Future<void> _registerToken(String token) async {
    if (!mounted || ref.read(authProvider).value?.id != widget.userId) return;
    await ref.read(apiServiceProvider).registerNotificationDevice(token);
  }

  Future<void> _sendDiagnostic(String stage, Object error) async {
    if (!mounted || ref.read(authProvider).value?.id != widget.userId) return;
    try {
      await ref
          .read(apiServiceProvider)
          .reportPushDiagnostic(stage, pushDiagnosticCode(error));
    } catch (diagnosticError, diagnosticStack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: diagnosticError,
          stack: diagnosticStack,
          library: 'push diagnostics',
        ),
      );
    }
  }

  void _report(String stage, Object error, StackTrace stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'push notifications',
      ),
    );
    unawaited(_sendDiagnostic(stage, error));
    if (mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text(
            'Push notifications are unavailable. Check your connection and notification settings.',
          ),
        ),
      );
    }
  }

  Future<void> _register() async {
    if (_registering) return;
    _registering = true;
    var stage = 'initialize';
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      final messaging = FirebaseMessaging.instance;
      stage = 'permission';
      final permission = await messaging.requestPermission();
      if (permission.authorizationStatus == AuthorizationStatus.denied) return;
      _tokenSubscription ??= messaging.onRegistered.listen(
        (token) {
          unawaited(
            _registerToken(token).catchError(
              (Object error, StackTrace stack) =>
                  _report('device_registration', error, stack),
            ),
          );
        },
        onError: (Object error, StackTrace stack) =>
            _report('registration_events', error, stack),
      );
      _messageSubscription ??= FirebaseMessaging.onMessage.listen(
        (_) {
          if (mounted) {
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'You have a new notification. Open Notifications to view it.',
                ),
              ),
            );
          }
        },
        onError: (Object error, StackTrace stack) =>
            _report('message_events', error, stack),
      );
      stage = 'register';
      await messaging.register();
    } catch (error, stack) {
      _report(stage, error, stack);
    } finally {
      _registering = false;
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: ref.read(apiServiceProvider).activitySyncError,
    builder: (context, error, child) => Column(
      children: [
        if (error != null)
          Material(
            color: Theme.of(context).colorScheme.errorContainer,
            child: SafeArea(
              bottom: false,
              child: ListTile(
                title: Text(error),
                trailing: TextButton(
                  onPressed: () {
                    unawaited(
                      ref.read(apiServiceProvider).syncActivity().catchError((
                        Object failure,
                        StackTrace stack,
                      ) {
                        FlutterError.reportError(
                          FlutterErrorDetails(
                            exception: failure,
                            stack: stack,
                            library: 'activity synchronization',
                          ),
                        );
                      }),
                    );
                  },
                  child: const Text('Retry'),
                ),
              ),
            ),
          ),
        Expanded(child: child!),
      ],
    ),
    child: widget.child,
  );
}
