import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/api_provider.dart';
import '../providers/auth_provider.dart';

class PushRegistration extends ConsumerStatefulWidget {
  const PushRegistration({
    super.key,
    required this.userId,
    required this.child,
  });

  final int userId;
  final Widget child;

  @override
  ConsumerState<PushRegistration> createState() => _PushRegistrationState();
}

class _PushRegistrationState extends ConsumerState<PushRegistration>
    with WidgetsBindingObserver {
  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<RemoteMessage>? _messageSubscription;
  bool _registering = false;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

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

  void _report(Object error, StackTrace stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'push notifications',
      ),
    );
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
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      final messaging = FirebaseMessaging.instance;
      final permission = await messaging.requestPermission();
      if (permission.authorizationStatus == AuthorizationStatus.denied) return;
      _tokenSubscription ??= messaging.onRegistered.listen((token) {
        unawaited(_registerToken(token).catchError(_report));
      }, onError: _report);
      _messageSubscription ??= FirebaseMessaging.onMessage.listen((_) {
        if (mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
              content: Text(
                'You have a new notification. Open Notifications to view it.',
              ),
            ),
          );
        }
      }, onError: _report);
      await messaging.register();
    } catch (error, stack) {
      _report(error, stack);
    } finally {
      _registering = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
