import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

enum _UpdateAction { later, install, playStore }

class AppUpdate {
  const AppUpdate({
    required this.currentVersion,
    required this.latestVersion,
    this.downloadUrl,
    this.fileName,
  });

  final String currentVersion;
  final String latestVersion;
  final String? downloadUrl;
  final String? fileName;
}

/// Checks the latest GitHub release on launch. Windows installs the release
/// asset; Android routes updates through Google Play. Web is updated by the
/// server.
class UpdateService {
  static const _latestReleaseUrl =
      'https://api.github.com/repos/carigcsu0-collab/techserve/releases/latest';
  static const _playStoreUrl =
      'https://play.google.com/store/apps/details?id=com.cagayanstateuniversity.techserve';

  static bool get supportsManualUpdates =>
      !kIsWeb && (Platform.isWindows || Platform.isAndroid);

  static Future<AppUpdate?> findUpdate() async {
    if (!supportsManualUpdates) return null;
    final info = await PackageInfo.fromPlatform();
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 8),
        headers: {'Accept': 'application/vnd.github+json'},
      ),
    );
    final response = await dio.get<Map<String, dynamic>>(_latestReleaseUrl);
    final data = response.data;
    if (data == null) {
      throw const FormatException('GitHub returned an empty release.');
    }

    final tag = data['tag_name'] as String? ?? '';
    if (tag.isEmpty) {
      throw const FormatException('GitHub release is missing its version tag.');
    }
    final latest = tag.startsWith('v') ? tag.substring(1) : tag;
    if (_compareVersions(latest, info.version) <= 0) return null;
    if (Platform.isAndroid) {
      return AppUpdate(currentVersion: info.version, latestVersion: latest);
    }

    final assets = (data['assets'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>();
    for (final asset in assets) {
      final name = asset['name'];
      final downloadUrl = asset['browser_download_url'];
      if (name is! String || downloadUrl is! String) continue;
      final matches = name.endsWith('.exe') && name.contains('setup');
      if (matches) {
        return AppUpdate(
          currentVersion: info.version,
          latestVersion: latest,
          downloadUrl: downloadUrl,
          fileName: name,
        );
      }
    }
    throw StateError('Release $tag has no installer for this device.');
  }

  static bool _prompting = false;
  static DateTime _lastCheck = DateTime.fromMillisecondsSinceEpoch(0);

  /// Shows an update prompt when a newer release exists. With [manual], also
  /// reports when the app is already up to date.
  static Future<void> checkAndPrompt(
    BuildContext context, {
    bool manual = false,
  }) async {
    if (_prompting) return;
    _prompting = true;
    _lastCheck = DateTime.now();
    try {
      final update = await findUpdate();
      if (!context.mounted) return;
      if (update == null) {
        if (manual) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('You have the latest version.')),
          );
        }
        return;
      }
      await _prompt(context, update);
    } on DioException catch (error) {
      if (!context.mounted) return;
      _reportCheckFailure(
        context,
        manual: manual,
        message: 'Could not check for updates: ${error.message}',
      );
    } on FormatException catch (error) {
      if (!context.mounted) return;
      _reportCheckFailure(
        context,
        manual: manual,
        message: 'Could not read the latest release: ${error.message}',
      );
    } on StateError catch (error) {
      if (!context.mounted) return;
      _reportCheckFailure(
        context,
        manual: manual,
        message: 'Could not prepare the update: ${error.message}',
      );
    } finally {
      _prompting = false;
    }
  }

  static void _reportCheckFailure(
    BuildContext context, {
    required bool manual,
    required String message,
  }) {
    if (!manual) {
      debugPrint(message);
      return;
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Could not check for updates. Please try again later.'),
      ),
    );
    debugPrint(message);
  }

  static Future<void> _prompt(BuildContext context, AppUpdate update) async {
    final action = await showDialog<_UpdateAction>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Update available'),
        content: Text(
          'Version ${update.latestVersion} is available. '
          'You have ${update.currentVersion}.'
          '${Platform.isAndroid ? '\nTo install it on Android, this version must also be published on Google Play.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, _UpdateAction.later),
            child: const Text('Later'),
          ),
          if (Platform.isAndroid)
            TextButton(
              onPressed: () => Navigator.pop(ctx, _UpdateAction.playStore),
              child: const Text('Open Google Play'),
            ),
          if (!Platform.isAndroid)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, _UpdateAction.install),
              child: const Text('Update now'),
            ),
        ],
      ),
    );
    if (action == _UpdateAction.playStore) {
      final opened = await launchUrl(
        Uri.parse(_playStoreUrl),
        mode: LaunchMode.externalApplication,
      );
      if (!opened && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open Google Play.')),
        );
      }
      return;
    }
    if (action != _UpdateAction.install || !context.mounted) return;

    await _downloadAndInstall(context, update);
  }

  static Future<void> _downloadAndInstall(
    BuildContext context,
    AppUpdate update,
  ) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final progress = ValueNotifier<double>(0);
    var dialogOpen = true;

    void closeDialog() {
      if (dialogOpen) {
        dialogOpen = false;
        navigator.pop();
      }
    }

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: Text('Downloading ${update.latestVersion}'),
        content: ValueListenableBuilder<double>(
          valueListenable: progress,
          builder: (ctx, value, _) =>
              LinearProgressIndicator(value: value > 0 ? value : null),
        ),
      ),
    );

    try {
      final dir = await getTemporaryDirectory();
      final downloadUrl = update.downloadUrl;
      final fileName = update.fileName;
      if (downloadUrl == null || fileName == null) {
        throw StateError('This update has no downloadable installer.');
      }
      final path = '${dir.path}${Platform.pathSeparator}$fileName';
      await Dio().download(
        downloadUrl,
        path,
        onReceiveProgress: (received, total) {
          if (total > 0) progress.value = received / total;
        },
      );
      closeDialog();

      final result = await OpenFilex.open(path);
      if (result.type != ResultType.done) {
        throw Exception(result.message);
      }
      // The installer replaces the running exe, so the app must close first.
      if (Platform.isWindows) exit(0);
    } catch (e) {
      closeDialog();
      messenger.showSnackBar(SnackBar(content: Text('Update failed: $e')));
    } finally {
      progress.dispose();
    }
  }

  /// Compares dotted versions numerically, ignoring any `+build` suffix.
  static int _compareVersions(String a, String b) {
    List<int> parts(String v) =>
        v.split('+').first.split('.').map((p) => int.tryParse(p) ?? 0).toList();

    final x = parts(a);
    final y = parts(b);
    for (var i = 0; i < 3; i++) {
      final xi = i < x.length ? x[i] : 0;
      final yi = i < y.length ? y[i] : 0;
      if (xi != yi) return xi.compareTo(yi);
    }
    return 0;
  }
}

/// Re-checks for a new release as the user moves between screens. Throttled
/// to once every 2 minutes to stay under GitHub's unauthenticated rate limit.
class UpdateNavigatorObserver extends NavigatorObserver {
  void _maybeCheck() {
    if (DateTime.now().difference(UpdateService._lastCheck) <
        const Duration(minutes: 2)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = navigator?.context;
      if (context != null && context.mounted) {
        UpdateService.checkAndPrompt(context);
      }
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _maybeCheck();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _maybeCheck();
}
