import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:nc2r/services/api_service.dart';
import 'package:nc2r/services/offline_course_store.dart';
import 'package:nc2r/services/offline_media.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _package() => {
  'learning_reset_version': 4,
  'detail': {
    'qualification': {
      'id': 5,
      'title': 'Course',
      'description': 'Description',
      'order_index': 1,
    },
    'lessons': [
      {
        'id': 1,
        'qualification_id': 5,
        'title': 'First',
        'description': 'Lesson',
        'media_url': 'https://example.test/first.mp4',
        'media_type': 'video',
        'order_index': 1,
        'is_unlocked': false,
        'is_completed': false,
        'has_quiz': true,
      },
      {
        'id': 2,
        'qualification_id': 5,
        'title': 'Second',
        'description': 'Lesson',
        'media_url': 'https://example.test/second.jpg',
        'media_type': 'image',
        'order_index': 2,
        'is_unlocked': false,
        'is_completed': false,
        'has_quiz': false,
      },
    ],
    'exams': {
      'pre': {
        'id': 10,
        'items': 1,
        'passing_score': 75,
        'taken': false,
        'passed': false,
        'best_score': null,
      },
      'post': {
        'id': 11,
        'items': 1,
        'passing_score': 75,
        'taken': false,
        'passed': false,
        'best_score': null,
        'available': false,
      },
    },
  },
  'quizzes': {
    '1': {
      'id': 20,
      'lesson_id': 1,
      'passing_score': 75,
      'questions': [
        {
          'id': 21,
          'question_text': 'Quiz',
          'question_type': 'identification',
          'options': <String>[],
          'correct_answer': 'Answer',
        },
      ],
    },
  },
  'exams': {
    'pre': {
      'id': 10,
      'type': 'pre',
      'passing_score': 75,
      'question_count': 1,
      'questions': [
        {
          'id': 30,
          'question_text': 'Pre',
          'question_type': 'multiple_choice',
          'options': ['yes', 'no'],
          'correct_answer': 'yes',
        },
      ],
    },
    'post': {
      'id': 11,
      'type': 'post',
      'passing_score': 75,
      'question_count': 1,
      'questions': [
        {
          'id': 31,
          'question_text': 'Post',
          'question_type': 'multiple_choice',
          'options': ['yes', 'no'],
          'correct_answer': 'yes',
        },
      ],
    },
  },
};

class _SyncAdapter implements HttpClientAdapter {
  bool offline = true;
  bool mismatch = false;
  final actions = <Map<String, dynamic>>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (offline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    }
    final bytes = await requestStream!.expand((chunk) => chunk).toList();
    final action = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    actions.add(action);
    final result = action['type'] == 'lesson'
        ? {'completed': true}
        : {
            'score': mismatch ? 0 : 100,
            'passed': !mismatch,
            if (action['target_id'] == 11)
              'certificate_url': 'https://example.test/certificate.pdf',
          };
    return ResponseBody.fromString(
      jsonEncode({'result': result}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _DownloadAdapter implements HttpClientAdapter {
  _DownloadAdapter({this.media = false});

  final bool media;
  bool failMedia = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (media && failMedia && options.path.endsWith('second.jpg')) {
      return ResponseBody.fromString('Not found', 404);
    }
    return media
        ? ResponseBody.fromBytes(
            [1, 2, 3],
            200,
            headers: {
              Headers.contentTypeHeader: ['application/octet-stream'],
              Headers.contentLengthHeader: ['3'],
            },
          )
        : ResponseBody.fromString(
            jsonEncode(_package()),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test(
    'offline assessments unlock lessons and persist ordered progress',
    () async {
      final store = OfflineCourseStore('test');
      await store.save(1, 5, _package());
      await expectLater(
        store.submitQuiz(1, 5, 20, {21: 'answer'}),
        throwsStateError,
      );
      await expectLater(
        store.submitExam(1, 5, 11, {31: 'yes'}),
        throwsStateError,
      );

      final pre = await store.submitExam(1, 5, 10, {30: 'yes'});
      expect(pre.score, 100);
      final quiz = await store.submitQuiz(1, 5, 20, {21: '  ANSWER '});
      expect(quiz.passed, isTrue);
      expect(quiz.nextLessonUnlocked, isTrue);
      await store.completeLesson(1, 5, 2);
      final post = await store.submitExam(1, 5, 11, {31: 'yes'});
      expect(post.passed, isTrue);

      final restored = await OfflineCourseStore('test').course(1, 5);
      expect(restored!['detail']['qualification']['completed_count'], 2);
      expect(restored['detail']['exams']['post']['available'], isTrue);
      expect(
        (restored['pending'] as List).map((action) => action['type']).toList(),
        ['exam', 'quiz', 'lesson', 'exam'],
      );
      expect(
        (restored['pending'] as List)
            .map((action) => action['learning_reset_version'])
            .toSet(),
        {4},
      );
      expect(await store.course(2, 5), isNull);
      await expectLater(store.save(1, 5, _package()), throwsStateError);
      final oldRevision = restored['revision'] as int;
      for (final action in List<Map<String, dynamic>>.from(
        restored['pending'],
      )) {
        await store.acknowledge(1, 5, action['action_id'] as String);
      }
      await expectLater(
        store.save(1, 5, _package(), expectedRevision: oldRevision),
        throwsStateError,
      );
    },
  );

  test('retains offline actions and synchronizes them in order', () async {
    final store = OfflineCourseStore('test');
    await store.save(1, 5, _package());
    final adapter = _SyncAdapter();
    final api = ApiService(
      dio: Dio(BaseOptions(baseUrl: ApiService.baseUrl))
        ..httpClientAdapter = adapter,
      offlineCourses: store,
    )..setCurrentUser(1);
    await api.submitExam(10, {30: 'yes'});
    await api.submitQuiz(20, {21: 'answer'});
    await api.completeLesson(2);
    await api.submitExam(11, {31: 'yes'});
    expect(await api.syncOfflineActions(), isFalse);
    expect((await api.offlineCourseStatus(5)).pending, 4);
    final detail = await api.fetchQualification(5);
    expect(detail.lessons.every((lesson) => lesson.isCompleted), isTrue);
    expect((await api.fetchLessons()).length, 2);
    expect((await api.fetchQualifications()).single.completedCount, 2);

    adapter.offline = false;
    adapter.mismatch = true;
    await expectLater(api.syncOfflineActions(), throwsA(isA<ApiException>()));
    expect((await api.offlineCourseStatus(5)).pending, 4);
    expect(api.offlineSyncError.value, isNotNull);
    expect((await api.fetchQualification(5)).lessons.length, 2);
    adapter.mismatch = false;
    expect(await api.syncOfflineActions(), isTrue);
    expect((await api.offlineCourseStatus(5)).pending, 0);
    expect(api.offlineSyncError.value, isNull);
    final types = adapter.actions.map((action) => action['type']).toList();
    expect(types.sublist(types.length - 4), ['exam', 'quiz', 'lesson', 'exam']);
    expect(adapter.actions[0]['action_id'], adapter.actions[1]['action_id']);
    expect(api.latestSyncedCertificate, 'https://example.test/certificate.pdf');
  });

  test('a failed pre-test opens lessons but a failed quiz does not', () async {
    final store = OfflineCourseStore('test');
    await store.save(1, 5, _package());
    final pre = await store.submitExam(1, 5, 10, {30: 'no'});
    expect(pre.passed, isFalse);
    final quiz = await store.submitQuiz(1, 5, 20, {21: 'wrong'});
    expect(quiz.passed, isFalse);
    var course = (await store.course(1, 5))!;
    expect(course['detail']['lessons'][0]['is_unlocked'], isTrue);
    expect(course['detail']['lessons'][1]['is_unlocked'], isFalse);
    await store.submitQuiz(1, 5, 20, {21: 'answer'});
    course = (await store.course(1, 5))!;
    expect(course['detail']['lessons'][1]['is_unlocked'], isTrue);
  });

  test(
    'course becomes available only after every media download succeeds',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'nc2r_course_test_',
      );

      addTearDown(() => directory.delete(recursive: true));
      final mediaAdapter = _DownloadAdapter(media: true)..failMedia = true;
      final media = OfflineMediaStore(
        dio: Dio()..httpClientAdapter = mediaAdapter,
        directory: () async => directory,
      );
      final store = OfflineCourseStore('test');
      final api = ApiService(
        dio: Dio(BaseOptions(baseUrl: ApiService.baseUrl))
          ..httpClientAdapter = _DownloadAdapter(),
        offlineCourses: store,
        offlineMedia: media,
      )..setCurrentUser(1);

      await expectLater(
        api.downloadOfflineCourse(5),
        throwsA(isA<DioException>()),
      );
      expect((await api.offlineCourseStatus(5)).downloaded, isFalse);
      mediaAdapter.failMedia = false;
      final progress = <int>[];
      final fileProgress = <(int, int, int, int)>[];
      await api.downloadOfflineCourse(
        5,
        onProgress: (done, _) => progress.add(done),
        onFileProgress: (done, total, received, bytes) =>
            fileProgress.add((done, total, received, bytes)),
      );
      expect(progress, [0, 1, 2]);
      expect(fileProgress, contains((1, 2, 3, 3)));
      expect((await api.offlineCourseStatus(5)).downloaded, isTrue);
      expect(
        await media.find(1, 1, 'https://example.test/first.mp4'),
        isNotNull,
      );
      expect(
        await media.find(1, 2, 'https://example.test/second.jpg'),
        isNotNull,
      );
      await api.submitExam(10, {30: 'yes'});
      await expectLater(
        api.removeOfflineCourse(5, discardPending: false),
        throwsStateError,
      );
      expect((await api.offlineCourseStatus(5)).pending, 1);
      await api.removeOfflineCourse(5, discardPending: true);
      expect((await api.offlineCourseStatus(5)).downloaded, isFalse);
      expect(await media.find(1, 1, 'https://example.test/first.mp4'), isNull);
      expect(await media.find(1, 2, 'https://example.test/second.jpg'), isNull);
    },
  );
}
