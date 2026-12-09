import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nc2r/models/app_user.dart';
import 'package:nc2r/models/exam.dart';
import 'package:nc2r/models/lesson.dart';
import 'package:nc2r/models/qualification.dart';
import 'package:nc2r/providers/api_provider.dart';
import 'package:nc2r/providers/auth_provider.dart';
import 'package:nc2r/providers/lesson_provider.dart';
import 'package:nc2r/providers/offline_download_provider.dart';
import 'package:nc2r/screens/qualification_detail_screen.dart';
import 'package:nc2r/services/api_service.dart';
import 'package:nc2r/services/background_download_service.dart';
import 'package:nc2r/services/offline_media.dart';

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

class _BackgroundService extends BackgroundDownloadService {
  int starts = 0;
  int stops = 0;
  bool notificationsEnabled = true;
  bool failStart = false;
  void Function()? timeoutHandler;
  final updates = <(String, int?)>[];
  final stopGate = Completer<void>();

  @override
  Future<bool> start() async {
    starts++;
    if (failStart) {
      throw PlatformException(code: 'start_failed', message: 'Not allowed');
    }
    return notificationsEnabled;
  }

  @override
  Future<void> update(String text, int? percent) async {
    updates.add((text, percent));
  }

  @override
  Future<void> stop() async {
    stops++;
    await stopGate.future;
  }

  @override
  void setTimeoutHandler(void Function()? callback) {
    timeoutHandler = callback;
  }
}

class _Media extends OfflineMediaStore {
  final gate = Completer<void>();
  int downloads = 0;
  void Function(int, int)? report;

  @override
  Future<void> download(
    int userId,
    int lessonId,
    String url, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    downloads++;
    report = onProgress;
    await Future.any([
      gate.future,
      if (cancelToken != null)
        cancelToken.whenCancel.then((error) => throw error),
    ]);
  }
}

class _CourseApi extends ApiService {
  final gate = Completer<void>();
  void Function(int, int, int, int)? report;

  @override
  Future<void> downloadOfflineCourse(
    int id, {
    void Function(int, int)? onProgress,
    void Function(int, int, int, int)? onFileProgress,
    CancelToken? cancelToken,
  }) async {
    report = onFileProgress;
    onProgress?.call(0, 1);
    await gate.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'video download reports progress and stays busy until service stops',
    () async {
      final service = _BackgroundService()..notificationsEnabled = false;
      final media = _Media();
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(_Auth.new),
          backgroundDownloadServiceProvider.overrideWithValue(service),
          offlineDownloadMediaProvider.overrideWithValue(media),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authProvider.future);
      final controller = container.read(offlineDownloadProvider.notifier);
      final result = controller.downloadVideo(
        1,
        10,
        'https://example.test/a.mp4',
      );
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(offlineDownloadProvider)!.notificationsEnabled,
        isFalse,
      );
      media.report!(25, 100);
      expect(container.read(offlineDownloadProvider)!.filePercent, 25);
      expect(service.updates.last, ('Downloading video: 25%', 25));

      await expectLater(
        controller.downloadVideo(1, 11, 'https://example.test/b.mp4'),
        throwsStateError,
      );
      expect(media.downloads, 1);
      media.gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(service.stops, 1);
      expect(container.read(offlineDownloadProvider)!.running, isTrue);
      service.stopGate.complete();
      await result;
      expect(
        container.read(offlineDownloadProvider)!.description,
        'Download complete',
      );
      controller.dismiss();
      expect(container.read(offlineDownloadProvider), isNull);
    },
  );

  test(
    'service startup failures are visible and do not start a download',
    () async {
      final service = _BackgroundService()..failStart = true;
      final media = _Media();
      final container = ProviderContainer(
        overrides: [
          backgroundDownloadServiceProvider.overrideWithValue(service),
          offlineDownloadMediaProvider.overrideWithValue(media),
        ],
      );
      addTearDown(container.dispose);
      await container
          .read(offlineDownloadProvider.notifier)
          .downloadVideo(1, 10, 'https://example.test/a.mp4');
      final status = container.read(offlineDownloadProvider)!;
      expect(status.running, isFalse);
      expect(status.description, 'Download failed: Not allowed');
      expect(media.downloads, 0);
      expect(service.stops, 0);
    },
  );

  test('Android timeout cancels the download and reports failure', () async {
    final service = _BackgroundService()..stopGate.complete();
    final media = _Media();
    final container = ProviderContainer(
      overrides: [
        backgroundDownloadServiceProvider.overrideWithValue(service),
        offlineDownloadMediaProvider.overrideWithValue(media),
      ],
    );
    addTearDown(container.dispose);
    final result = container
        .read(offlineDownloadProvider.notifier)
        .downloadVideo(1, 10, 'https://example.test/a.mp4');
    await Future<void>.delayed(Duration.zero);
    service.timeoutHandler!();
    await result;
    expect(
      container.read(offlineDownloadProvider)!.error,
      'Android stopped the background download. Please try again.',
    );
    expect(service.stops, 1);
    expect(service.timeoutHandler, isNull);
  });

  testWidgets('course progress remains visible after navigating away', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final service = _BackgroundService()..stopGate.complete();
    final api = _CourseApi();
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(_Auth.new),
        apiServiceProvider.overrideWithValue(api),
        backgroundDownloadServiceProvider.overrideWithValue(service),
        qualificationDetailProvider.overrideWith(
          (ref, id) async => (
            qualification: const Qualification(
              id: 5,
              title: 'Course',
              description: 'Description',
            ),
            lessons: <Lesson>[],
            exams: const ExamStatuses(),
          ),
        ),
        offlineCourseStatusProvider.overrideWith(
          (ref, id) async => (downloaded: false, pending: 0),
        ),
      ],
    );
    var disposed = false;
    addTearDown(() {
      if (!disposed) container.dispose();
    });
    await container.read(authProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        const QualificationDetailScreen(qualificationId: 5),
                  ),
                ),
                child: const Text('Open course'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open course'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Download course'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    api.report!(0, 1, 25, 100);
    await tester.pump();
    expect(find.text('Downloading file 1 of 1: 25%'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator).first,
          )
          .value,
      0.25,
    );

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open course'));
    await tester.pumpAndSettle();
    expect(find.text('Downloading file 1 of 1: 25%'), findsOneWidget);
    api.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Download complete'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    disposed = true;
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('qualification progress follows the displayed lessons', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    var completed = 1;
    var total = 2;
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(_Auth.new),
        qualificationDetailProvider.overrideWith(
          (ref, id) async => (
            qualification: Qualification.fromJson({
              'id': 5,
              'title': 'Course',
              'description': 'Description',
            }),
            lessons: List.generate(
              total,
              (index) => Lesson(
                id: index + 1,
                title: 'Lesson ${index + 1}',
                description: 'Description',
                mediaUrl: null,
                mediaType: 'image',
                orderIndex: index + 1,
                isUnlocked: true,
                isCompleted: index < completed,
                qualificationId: 5,
              ),
            ),
            exams: const ExamStatuses(),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(authProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: QualificationDetailScreen(qualificationId: 5),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 of 2 lessons completed'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator).first,
          )
          .value,
      0.5,
    );

    completed = 2;
    container.invalidate(qualificationDetailProvider(5));
    await tester.pumpAndSettle();
    expect(find.text('Completed. All 2 lessons passed.'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator).first,
          )
          .value,
      1,
    );

    total = 0;
    container.invalidate(qualificationDetailProvider(5));
    await tester.pumpAndSettle();
    expect(find.text('0 of 0 lessons completed'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator).first,
          )
          .value,
      0,
    );
    debugDefaultTargetPlatformOverride = null;
  });
}
