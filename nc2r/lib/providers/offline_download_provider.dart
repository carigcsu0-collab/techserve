import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/background_download_service.dart';
import '../services/error_messages.dart';
import '../services/offline_media.dart';
import 'api_provider.dart';
import 'auth_provider.dart';
import 'lesson_provider.dart';

class OfflineDownloadStatus {
  const OfflineDownloadStatus({
    required this.userId,
    this.courseId,
    this.lessonId,
    this.running = true,
    this.completed = 0,
    this.total = 0,
    this.filePercent,
    this.notificationsEnabled = true,
    this.error,
  });

  final int userId;
  final int? courseId;
  final int? lessonId;
  final bool running;
  final int completed;
  final int total;
  final int? filePercent;
  final bool notificationsEnabled;
  final String? error;

  String get description {
    if (!running) {
      return error == null ? 'Download complete' : 'Download failed: $error';
    }
    if (total == 0) return 'Preparing download';
    if (completed >= total) return 'Finishing download';
    final file = courseId == null
        ? 'Downloading video'
        : 'Downloading file ${completed + 1} of $total';
    return filePercent == null ? file : '$file: $filePercent%';
  }

  OfflineDownloadStatus copyWith({
    bool? running,
    int? completed,
    int? total,
    int? filePercent,
    bool clearPercent = false,
    bool? notificationsEnabled,
    String? error,
  }) => OfflineDownloadStatus(
    userId: userId,
    courseId: courseId,
    lessonId: lessonId,
    running: running ?? this.running,
    completed: completed ?? this.completed,
    total: total ?? this.total,
    filePercent: clearPercent ? null : filePercent ?? this.filePercent,
    notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
    error: error ?? this.error,
  );
}

final backgroundDownloadServiceProvider = Provider<BackgroundDownloadService>(
  (ref) => BackgroundDownloadService(),
);

final offlineDownloadMediaProvider = Provider<OfflineMediaStore>(
  (ref) => OfflineMediaStore(),
);

final offlineRemovalInProgressProvider = StateProvider<bool>((ref) => false);

final offlineDownloadProvider =
    StateNotifierProvider<OfflineDownloadController, OfflineDownloadStatus?>(
      OfflineDownloadController.new,
    );

class OfflineDownloadController extends StateNotifier<OfflineDownloadStatus?> {
  OfflineDownloadController(this.ref) : super(null);

  final Ref ref;

  Future<void> downloadCourse(int userId, int courseId) async {
    if (state?.running == true || ref.read(offlineRemovalInProgressProvider)) {
      throw StateError(
        'Please wait for the current offline operation to finish.',
      );
    }
    state = OfflineDownloadStatus(userId: userId, courseId: courseId);
    await _run((cancelToken) async {
      await ref
          .read(apiServiceProvider)
          .downloadOfflineCourse(
            courseId,
            onProgress: (completed, total) =>
                _progress(completed, total, 0, -1),
            onFileProgress: _progress,
            cancelToken: cancelToken,
          );
      if (ref.read(authProvider).value?.id == userId) {
        ref.invalidate(offlineCourseStatusProvider(courseId));
        ref.invalidate(qualificationDetailProvider(courseId));
        ref.invalidate(qualificationsProvider);
        ref.invalidate(lessonProvider);
      }
    });
  }

  Future<void> downloadVideo(int userId, int lessonId, String url) async {
    if (state?.running == true || ref.read(offlineRemovalInProgressProvider)) {
      throw StateError(
        'Please wait for the current offline operation to finish.',
      );
    }
    state = OfflineDownloadStatus(userId: userId, lessonId: lessonId);
    await _run((cancelToken) async {
      _progress(0, 1, 0, -1);
      await ref
          .read(offlineDownloadMediaProvider)
          .download(
            userId,
            lessonId,
            url,
            onProgress: (received, bytes) => _progress(0, 1, received, bytes),
            cancelToken: cancelToken,
          );
      if (ref.read(authProvider).value?.id != userId) {
        throw StateError('The signed-in user changed.');
      }
      await ref
          .read(apiServiceProvider)
          .recordActivity('Downloaded video for lesson #$lessonId');
    });
  }

  Future<void> _run(Future<void> Function(CancelToken) download) async {
    final service = ref.read(backgroundDownloadServiceProvider);
    final cancelToken = CancelToken();
    var started = false;
    var timedOut = false;
    String? failure;
    service.setTimeoutHandler(() {
      timedOut = true;
      cancelToken.cancel('Android stopped the background download.');
    });
    try {
      final notificationsEnabled = await service.start();
      started = true;
      state = state!.copyWith(notificationsEnabled: notificationsEnabled);
      await download(cancelToken);
      if (cancelToken.isCancelled) throw cancelToken.cancelError!;
    } catch (error) {
      failure = timedOut
          ? 'Android stopped the background download. Please try again.'
          : switch (error) {
              FormatException() => error.message,
              StateError() => error.message,
              FileSystemException() =>
                'Could not save the media. Check device storage.',
              DioException() =>
                'Could not download the media. Check the connection and video URL.',
              PlatformException() =>
                error.message ?? 'Could not start the background download.',
              _ => friendlyError(error),
            };
    } finally {
      service.setTimeoutHandler(null);
      if (started) {
        try {
          await service.stop();
        } catch (error, stack) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stack,
              library: 'offline download',
            ),
          );
          failure ??= 'Could not stop the background download service.';
        }
      }
    }
    state = state!.copyWith(running: false, error: failure, clearPercent: true);
  }

  void _progress(int completed, int total, int received, int bytes) {
    final current = state;
    if (current == null || !current.running) return;
    final percent = bytes > 0 ? (received * 100 ~/ bytes).clamp(0, 100) : null;
    if (current.completed == completed &&
        current.total == total &&
        current.filePercent == percent) {
      return;
    }
    final next = current.copyWith(
      completed: completed,
      total: total,
      filePercent: percent,
      clearPercent: percent == null,
    );
    state = next;
    unawaited(
      ref
          .read(backgroundDownloadServiceProvider)
          .update(next.description, percent)
          .catchError((Object error, StackTrace stack) {
            FlutterError.reportError(
              FlutterErrorDetails(
                exception: error,
                stack: stack,
                library: 'offline download',
              ),
            );
          }),
    );
  }

  void dismiss() {
    if (state?.running == false) state = null;
  }
}
