import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/admin_models.dart';
import '../models/app_notification.dart';
import '../models/app_user.dart';
import '../models/exam.dart';
import '../models/lesson.dart';
import '../models/qualification.dart';
import '../models/question.dart';
import '../models/quiz.dart';
import '../models/quiz_result.dart';
import '../models/quiz_submission.dart';
import 'activity_queue.dart';
import 'offline_course_store.dart';
import 'offline_media.dart';

/// Wraps a failed request with its HTTP status code (when available) so
/// callers can distinguish e.g. a 404 ("not found yet") from a real
/// failure (timeout, 500, auth) instead of treating every error the same.
class ApiException implements Exception {
  final String message;
  final int? statusCode;

  /// Machine-readable reason from the API (e.g. `email_unverified`).
  final String? code;
  final bool isConnectionFailure;

  const ApiException(
    this.message, {
    this.statusCode,
    this.code,
    this.isConnectionFailure = false,
  });

  bool get isNotFound => statusCode == 404;

  @override
  String toString() => message;
}

class ApiService {
  /// Android emulators reach the host machine's localhost via 10.0.2.2;
  /// desktop/web targets use localhost directly.
  /// Override at launch: flutter run --dart-define=API_URL=https://host/path/api
  static String get baseUrl {
    const defined = String.fromEnvironment('API_URL');
    if (defined.isNotEmpty) return defined;
    return 'https://dtc-main-pc.tail9ac631.ts.net/app2/api';
  }

  final Dio _dio;
  final OfflineCourseStore _offlineCourses;
  final OfflineMediaStore _offlineMedia;
  final ActivityQueue _activityQueue;
  int? _cacheUserId;
  Future<bool>? _syncing;
  bool _removingCourse = false;
  final ValueNotifier<String?> offlineSyncError = ValueNotifier(null);
  final ValueNotifier<String?> activitySyncError = ValueNotifier(null);
  Future<void>? _syncingActivity;

  ApiService({
    Dio? dio,
    OfflineCourseStore? offlineCourses,
    OfflineMediaStore? offlineMedia,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: baseUrl,
               headers: {'Accept': 'application/json'},
               connectTimeout: const Duration(seconds: 10),
               receiveTimeout: const Duration(seconds: 15),
             ),
           ),
       _offlineCourses = offlineCourses ?? OfflineCourseStore(baseUrl),
       _offlineMedia = offlineMedia ?? OfflineMediaStore(),
       _activityQueue = ActivityQueue(baseUrl);

  void setToken(String? token) {
    if (token == null) {
      _dio.options.headers.remove('Authorization');
      _cacheUserId = null;
      offlineSyncError.value = null;
      activitySyncError.value = null;
    } else {
      _dio.options.headers['Authorization'] = 'Bearer $token';
    }
  }

  void setCurrentUser(int id) {
    if (_cacheUserId != id) {
      offlineSyncError.value = null;
    }
    _cacheUserId = id;
  }

  Future<void> recordActivity(String description, {bool screen = false}) async {
    final userId = _cacheUserId;
    if (userId == null) return;
    try {
      await _activityQueue.add(
        userId,
        screen ? 'screen' : 'action',
        description,
      );
    } catch (error) {
      activitySyncError.value = 'Could not save activity on this device.';
      rethrow;
    }
    if (_cacheUserId == userId) await syncActivity();
  }

  Future<void> syncActivity() {
    final existing = _syncingActivity;
    if (existing != null) return existing;
    final userId = _cacheUserId;
    final future = _syncActivity().catchError((Object error, StackTrace stack) {
      if (_cacheUserId == userId && activitySyncError.value == null) {
        activitySyncError.value = 'Activity could not be synchronized.';
      }
      Error.throwWithStackTrace(error, stack);
    });
    _syncingActivity = future;
    return future.whenComplete(() {
      if (identical(_syncingActivity, future)) _syncingActivity = null;
    });
  }

  Future<void> _syncActivity() async {
    final userId = _cacheUserId;
    if (userId == null) return;
    while (_cacheUserId == userId) {
      final events = await _activityQueue.pending(userId);
      if (_cacheUserId != userId) return;
      if (events.isEmpty) {
        activitySyncError.value = null;
        return;
      }
      try {
        await _post('/activity/screens', {'events': events});
      } on ApiException catch (error) {
        if (_cacheUserId != userId) return;
        activitySyncError.value = error.isConnectionFailure
            ? 'Activity is saved on this device and will sync when online.'
            : 'Activity could not sync: ${error.message}';
        if (error.isConnectionFailure) return;
        rethrow;
      }
      await _activityQueue.acknowledge(
        userId,
        events.map((event) => event['id'] as String).toSet(),
      );
    }
  }

  int? get _offlineUserId =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? _cacheUserId
      : null;

  Future<List<Map<String, dynamic>>> _downloadedCourses() async {
    final userId = _offlineUserId;
    return userId == null ? [] : _offlineCourses.courses(userId);
  }

  Future<Map<String, dynamic>?> _courseFor(
    bool Function(Map<String, dynamic>) matches,
  ) async {
    for (final course in await _downloadedCourses()) {
      if (matches(course)) return course;
    }
    return null;
  }

  int _courseId(Map<String, dynamic> course) =>
      course['detail']['qualification']['id'] as int;

  Future<({bool downloaded, int pending})> offlineCourseStatus(int id) async {
    final userId = _offlineUserId;
    final course = userId == null
        ? null
        : await _offlineCourses.course(userId, id);
    return (
      downloaded: course != null,
      pending: course == null ? 0 : (course['pending'] as List).length,
    );
  }

  Future<void> downloadOfflineCourse(
    int id, {
    void Function(int completed, int total)? onProgress,
    void Function(int completed, int total, int received, int bytes)?
    onFileProgress,
    CancelToken? cancelToken,
  }) async {
    void checkCancelled() {
      if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    }

    final userId = _offlineUserId;
    if (userId == null) {
      throw StateError('Offline courses require Android sign-in.');
    }
    if (!await syncOfflineActions()) {
      throw const ApiException(
        'Connect to the internet to download a course.',
        isConnectionFailure: true,
      );
    }
    checkCancelled();
    final previous = await _offlineCourses.course(userId, id);
    final revision = (previous?['revision'] as int?) ?? 0;
    final package = await _get('/qualifications/$id/offline');
    checkCancelled();
    final detail = package['detail'] as Map<String, dynamic>;
    final lessons = (detail['lessons'] as List).cast<Map<String, dynamic>>();
    final files = lessons
        .where((lesson) => lesson['media_url'] != null)
        .toList();
    onProgress?.call(0, files.length);
    for (var index = 0; index < files.length; index++) {
      checkCancelled();
      if (_offlineUserId != userId) {
        throw StateError('The signed-in user changed.');
      }
      final lesson = files[index];
      final lessonId = lesson['id'] as int;
      final url = lesson['media_url'] as String;
      if (await _offlineMedia.find(userId, lessonId, url) == null) {
        onFileProgress?.call(index, files.length, 0, -1);
        await _offlineMedia.download(
          userId,
          lessonId,
          url,
          onProgress: (received, bytes) =>
              onFileProgress?.call(index, files.length, received, bytes),
          cancelToken: cancelToken,
        );
      }
      onProgress?.call(index + 1, files.length);
    }
    checkCancelled();
    if (_offlineUserId != userId) {
      throw StateError('The signed-in user changed.');
    }
    await _offlineCourses.save(userId, id, package, expectedRevision: revision);
    await recordActivity('Downloaded offline course #$id');
  }

  Future<void> removeOfflineCourse(
    int id, {
    required bool discardPending,
  }) async {
    final userId = _offlineUserId;
    if (userId == null) {
      throw const ApiException('Sign in to manage offline courses.');
    }
    if (_syncing != null || _removingCourse) {
      throw const ApiException(
        'Please wait for offline synchronization to finish.',
      );
    }
    _removingCourse = true;
    try {
      await _offlineCourses.remove(
        userId,
        id,
        discardPending: discardPending,
        removeMedia: (course) async {
          for (final item in course['detail']['lessons'] as List) {
            final lesson = item as Map<String, dynamic>;
            final url = lesson['media_url'] as String?;
            if (url != null) {
              await _offlineMedia.remove(userId, lesson['id'] as int, url);
            }
          }
        },
      );
      offlineSyncError.value = null;
      await recordActivity('Removed offline course #$id');
    } finally {
      _removingCourse = false;
    }
  }

  /// Returns false when offline or while a course is being removed. Other
  /// failures remain visible, and queued actions are retained for retry.
  Future<bool> syncOfflineActions() {
    if (_removingCourse) return Future.value(false);
    final current = _syncing;
    if (current != null) return current;
    final future = _syncOfflineActions();
    _syncing = future;
    return future
        .then(
          (result) {
            if (result) offlineSyncError.value = null;
            return result;
          },
          onError: (Object error, StackTrace stack) {
            offlineSyncError.value = error is ApiException
                ? error.message
                : 'Offline progress could not be synchronized.';
            Error.throwWithStackTrace(error, stack);
          },
        )
        .whenComplete(() {
          if (identical(_syncing, future)) _syncing = null;
        });
  }

  void _syncForRead() {
    unawaited(
      syncOfflineActions().catchError((Object error, StackTrace stack) {
        if (error is! ApiException) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stack,
              library: 'offline synchronization',
            ),
          );
        }
        return false;
      }),
    );
  }

  Future<bool> _syncOfflineActions() async {
    final userId = _offlineUserId;
    if (userId == null) return true;
    for (final course in await _offlineCourses.courses(userId)) {
      final courseId = _courseId(course);
      final pending = (course['pending'] as List).cast<Map<String, dynamic>>();
      for (final action in pending) {
        if (_offlineUserId != userId) {
          throw StateError('The signed-in user changed.');
        }
        final payload = Map<String, dynamic>.from(action)..remove('expected');
        try {
          final response = await _dio.post('/offline/actions', data: payload);
          final result =
              (response.data as Map<String, dynamic>)['result']
                  as Map<String, dynamic>;
          final expected = action['expected'] as Map<String, dynamic>;
          if (expected.entries.any(
            (entry) => result[entry.key] != entry.value,
          )) {
            throw const ApiException(
              'The server graded an offline result differently. Progress is retained; contact support before syncing.',
            );
          }
          if (_offlineUserId != userId) {
            throw StateError('The signed-in user changed.');
          }
          await _offlineCourses.acknowledge(
            userId,
            courseId,
            action['action_id'] as String,
          );
        } on DioException catch (error) {
          if (_isConnectionFailure(error)) return false;
          throw ApiException(
            'Could not sync offline progress: ${_message(error)}',
            statusCode: error.response?.statusCode,
          );
        }
      }
    }
    return true;
  }

  // ---- Auth ----

  Future<({AppUser user, String token})> login(
    String email,
    String password,
  ) async {
    final data = await _post('/login', {'email': email, 'password': password});
    return _authPayload(data);
  }

  /// Step 1: sends a verification code to the email. No password yet.
  Future<void> register(String name, String email) async {
    await _post('/register', {'name': name, 'email': email});
  }

  /// Returns a setup token when the user must still choose a password,
  /// otherwise the signed-in session.
  Future<({AppUser? user, String? token, String? setupToken})> verifyEmail(
    String email,
    String code,
  ) async {
    final data = await _post('/verify-email', {'email': email, 'code': code});
    if (data['password_required'] == true) {
      return (
        user: null,
        token: null,
        setupToken: data['setup_token'] as String,
      );
    }
    final auth = _authPayload(data);
    return (user: auth.user, token: auth.token, setupToken: null);
  }

  Future<({AppUser user, String token})> setPassword(
    String email,
    String setupToken,
    String password,
    String passwordConfirmation,
  ) async {
    final data = await _post('/set-password', {
      'email': email,
      'setup_token': setupToken,
      'password': password,
      'password_confirmation': passwordConfirmation,
    });
    return _authPayload(data);
  }

  Future<void> resendVerification(String email) async {
    await _post('/resend-verification', {'email': email});
  }

  Future<void> logout() async {
    await _post('/logout', {});
    setToken(null);
  }

  Future<({AppUser user, String token})> loginWithGoogle(
    String idToken,
  ) async => _authPayload(await _post('/auth/google', {'id_token': idToken}));

  Future<({AppUser user, String token})> loginWithFacebook(
    String accessToken,
  ) async => _authPayload(
    await _post('/auth/facebook', {'access_token': accessToken}),
  );

  ({AppUser user, String token}) _authPayload(Map<String, dynamic> data) {
    return (
      user: AppUser.fromJson(data['user'] as Map<String, dynamic>),
      token: data['token'] as String,
    );
  }

  /// Fetch the authenticated user (used to restore a session on launch).
  Future<AppUser> fetchUser() async {
    final data = await _get('/user');
    return AppUser.fromJson(data);
  }

  Future<({List<AppNotification> notifications, bool hasMore})>
  fetchNotifications(int page) async {
    final data = await _get('/notifications?page=$page');
    return (
      notifications: (data['data'] as List<dynamic>)
          .map((item) => AppNotification.fromJson(item as Map<String, dynamic>))
          .toList(),
      hasMore: (data['current_page'] as int) < (data['last_page'] as int),
    );
  }

  Future<void> markNotificationRead(int id) async {
    await _post('/notifications/$id/read', {});
  }

  Future<void> registerNotificationDevice(String token) async {
    await _post('/notification-devices', {'token': token});
  }

  Future<void> reportPushDiagnostic(String stage, String code) async {
    await _post('/notification-diagnostics', {'stage': stage, 'code': code});
  }

  Future<int> sendAnnouncement(
    String title,
    String body,
    String audience,
  ) async {
    final data = await _post('/admin/announcements', {
      'title': title,
      'body': body,
      'audience': audience,
    });
    return data['recipients'] as int;
  }

  /// Only the fields passed are sent; the server keeps the rest unchanged.
  /// Pass an empty string to clear bio, phone, or location.
  Future<AppUser> updateProfile(
    String name, {
    String? bio,
    String? phone,
    String? location,
  }) async {
    final data = await _put('/user/profile', {
      'name': name,
      'bio': ?bio,
      'phone': ?phone,
      'location': ?location,
    });
    return AppUser.fromJson(data['user'] as Map<String, dynamic>);
  }

  Future<AppUser> uploadAvatar(String filePath) async {
    final data = await _sendForm('POST', '/user/avatar', {
      'avatar': await MultipartFile.fromFile(filePath),
    });
    return AppUser.fromJson(data['user'] as Map<String, dynamic>);
  }

  Future<AppUser> removeAvatar() async {
    final data = await _delete('/user/avatar');
    return AppUser.fromJson(data['user'] as Map<String, dynamic>);
  }

  Future<void> changePassword({
    required String currentPassword,
    required String password,
    required String passwordConfirmation,
  }) async {
    await _put('/user/password', {
      'current_password': currentPassword,
      'password': password,
      'password_confirmation': passwordConfirmation,
    });
  }

  // ---- Lessons ----

  Future<List<Lesson>> fetchLessons() async {
    _syncForRead();
    final courses = await _downloadedCourses();
    List<Lesson> lessons;
    try {
      final hasPending = courses.any(
        (course) => (course['pending'] as List).isNotEmpty,
      );
      final userId = _offlineUserId;
      final data = hasPending && userId != null
          ? await _cached('/lessons', userId)
          : await _get('/lessons');
      lessons = ((data?['lessons'] as List<dynamic>?) ?? [])
          .map((l) => Lesson.fromJson(l as Map<String, dynamic>))
          .toList();
    } on ApiException catch (error) {
      if (!error.isConnectionFailure || courses.isEmpty) rethrow;
      lessons = [];
    }
    final byId = {for (final lesson in lessons) lesson.id: lesson};
    for (final course in courses) {
      for (final lesson in course['detail']['lessons'] as List) {
        final item = Lesson.fromJson(lesson as Map<String, dynamic>);
        byId[item.id] = item;
      }
    }
    return byId.values.toList()
      ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
  }

  // ---- Qualifications ----

  Future<List<Qualification>> fetchQualifications() async {
    _syncForRead();
    final courses = await _downloadedCourses();
    List<Qualification> qualifications;
    try {
      final hasPending = courses.any(
        (course) => (course['pending'] as List).isNotEmpty,
      );
      final userId = _offlineUserId;
      final data = hasPending && userId != null
          ? await _cached('/qualifications', userId)
          : await _get('/qualifications');
      qualifications = ((data?['qualifications'] as List<dynamic>?) ?? [])
          .map((q) => Qualification.fromJson(q as Map<String, dynamic>))
          .toList();
    } on ApiException catch (error) {
      if (!error.isConnectionFailure || courses.isEmpty) rethrow;
      qualifications = [];
    }
    final byId = {for (final item in qualifications) item.id: item};
    for (final course in courses) {
      final item = Qualification.fromJson(
        course['detail']['qualification'] as Map<String, dynamic>,
      );
      byId[item.id] = item;
    }
    return byId.values.toList()
      ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
  }

  /// Returns the qualification plus its lessons, with lock state for the current user.
  Future<
    ({Qualification qualification, List<Lesson> lessons, ExamStatuses exams})
  >
  fetchQualification(int id) async {
    _syncForRead();
    final userId = _offlineUserId;
    final course = userId == null
        ? null
        : await _offlineCourses.course(userId, id);
    final data = course == null
        ? await _get('/qualifications/$id')
        : course['detail'] as Map<String, dynamic>;
    return (
      qualification: Qualification.fromJson(
        data['qualification'] as Map<String, dynamic>,
      ),
      lessons: (data['lessons'] as List<dynamic>)
          .map((l) => Lesson.fromJson(l as Map<String, dynamic>))
          .toList(),
      exams: ExamStatuses.fromJson(data['exams'] as Map<String, dynamic>?),
    );
  }

  // ---- Pre-test / post-test ----

  Future<ExamPaper> fetchExam(int qualificationId, String type) async {
    final userId = _offlineUserId;
    final course = userId == null
        ? null
        : await _offlineCourses.course(userId, qualificationId);
    if (course != null) return _offlineCourses.exam(course, type);
    final data = await _get('/qualifications/$qualificationId/exams/$type');
    return ExamPaper.fromJson(data['exam'] as Map<String, dynamic>);
  }

  Future<ExamResult> submitExam(int examId, Map<int, String> answers) async {
    final userId = _offlineUserId;
    if (userId != null) {
      final course = await _courseFor(
        (course) => (course['exams'] as Map<String, dynamic>).values.any(
          (exam) => exam['id'] == examId,
        ),
      );
      if (_offlineUserId != userId) {
        throw StateError('The signed-in user changed.');
      }
      if (course != null) {
        return _offlineCourses.submitExam(
          userId,
          _courseId(course),
          examId,
          answers,
        );
      }
    }
    final data = await _post('/exams/$examId/submit', {
      'answers': answers.map((key, value) => MapEntry(key.toString(), value)),
    });
    return ExamResult.fromJson(data);
  }

  Future<void> completeLesson(int lessonId) async {
    final userId = _offlineUserId;
    if (userId != null) {
      final course = await _courseFor(
        (course) => (course['detail']['lessons'] as List).any(
          (lesson) => lesson['id'] == lessonId,
        ),
      );
      if (_offlineUserId != userId) {
        throw StateError('The signed-in user changed.');
      }
      if (course != null) {
        await _offlineCourses.completeLesson(
          userId,
          _courseId(course),
          lessonId,
        );
        return;
      }
    }
    await _post('/lessons/$lessonId/complete', {});
  }

  // ---- Admin: pre-test / post-test ----

  Future<({AdminExam pre, AdminExam post})> fetchAdminExams(
    int qualificationId,
  ) async {
    final data = await _get('/admin/qualifications/$qualificationId/exams');
    final exams = data['exams'] as Map<String, dynamic>;
    return (
      pre: AdminExam.fromJson(exams['pre'] as Map<String, dynamic>),
      post: AdminExam.fromJson(exams['post'] as Map<String, dynamic>),
    );
  }

  Future<void> updateExam(
    int examId, {
    required int passingScore,
    int? questionCount,
  }) async {
    await _put('/admin/exams/$examId', {
      'passing_score': passingScore,
      'question_count': questionCount,
    });
  }

  Future<void> createExamQuestion(
    int examId, {
    required String questionText,
    required String questionType,
    required List<String> options,
    required String correctAnswer,
  }) async {
    await _post('/admin/exams/$examId/questions', {
      'question_text': questionText,
      'question_type': questionType,
      'options': options,
      'correct_answer': correctAnswer,
    });
  }

  Future<void> bulkCreateExamQuestions(
    int examId,
    List<Map<String, dynamic>> questions,
  ) async {
    await _post('/admin/exams/$examId/questions/bulk', {
      'questions': questions,
    });
  }

  Future<void> updateExamQuestion(
    int id, {
    required String questionText,
    required String questionType,
    required List<String> options,
    required String correctAnswer,
  }) async {
    await _put('/admin/exam-questions/$id', {
      'question_text': questionText,
      'question_type': questionType,
      'options': options,
      'correct_answer': correctAnswer,
    });
  }

  Future<void> deleteExamQuestion(int id) async {
    await _delete('/admin/exam-questions/$id');
  }

  // ---- Quizzes ----

  Future<Quiz> fetchQuiz(int lessonId) async {
    final course = await _courseFor(
      (course) =>
          (course['quizzes'] as Map<String, dynamic>).containsKey('$lessonId'),
    );
    if (course != null) {
      final lesson = (course['detail']['lessons'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((item) => item['id'] == lessonId);
      if (lesson['is_unlocked'] != true) {
        throw StateError('This lesson is locked.');
      }
      return Quiz.fromJson(
        (course['quizzes'] as Map<String, dynamic>)['$lessonId']
            as Map<String, dynamic>,
      );
    }
    final data = await _get('/lessons/$lessonId/quiz');
    return Quiz.fromJson(data['quiz'] as Map<String, dynamic>);
  }

  /// [answers] maps question id -> selected/entered answer.
  Future<QuizResult> submitQuiz(int quizId, Map<int, String> answers) async {
    final userId = _offlineUserId;
    if (userId != null) {
      final course = await _courseFor(
        (course) => (course['quizzes'] as Map<String, dynamic>).values.any(
          (quiz) => quiz['id'] == quizId,
        ),
      );
      if (_offlineUserId != userId) {
        throw StateError('The signed-in user changed.');
      }
      if (course != null) {
        return _offlineCourses.submitQuiz(
          userId,
          _courseId(course),
          quizId,
          answers,
        );
      }
    }
    final data = await _post('/quizzes/$quizId/submit', {
      'answers': answers.map((key, value) => MapEntry(key.toString(), value)),
    });
    return QuizResult.fromJson(data);
  }

  // ---- Admin: lessons ----

  /// [onUploadProgress] receives bytes sent so far and the total, for file uploads.
  Future<Lesson> createLesson({
    required String title,
    required String description,
    required String mediaType,
    required int orderIndex,
    int? qualificationId,
    String? mediaUrl,
    String? mediaFilePath,
    void Function(int sent, int total)? onUploadProgress,
  }) async {
    final uploadId = mediaFilePath == null
        ? null
        : await _uploadInChunks(mediaFilePath, onUploadProgress);
    final data = await _sendForm('POST', '/admin/lessons', {
      'title': title,
      'description': description,
      'media_type': mediaType,
      'order_index': '$orderIndex',
      if (qualificationId != null) 'qualification_id': '$qualificationId',
      if (mediaUrl != null && mediaUrl.isNotEmpty) 'media_url': mediaUrl,
      'upload_id': ?uploadId,
    });
    return Lesson.fromJson(data['lesson'] as Map<String, dynamic>);
  }

  /// Pass [clearQualification] to move the lesson out of its qualification.
  Future<Lesson> updateLesson(
    int id, {
    String? title,
    String? description,
    String? mediaType,
    int? orderIndex,
    int? qualificationId,
    bool clearQualification = false,
    String? mediaUrl,
    String? mediaFilePath,
    void Function(int sent, int total)? onUploadProgress,
  }) async {
    final uploadId = mediaFilePath == null
        ? null
        : await _uploadInChunks(mediaFilePath, onUploadProgress);
    // Multipart PUT isn't parsed by PHP — Laravel method-spoofs via _method.
    final data = await _sendForm('POST', '/admin/lessons/$id', {
      '_method': 'PUT',
      'title': ?title,
      'description': ?description,
      'media_type': ?mediaType,
      if (orderIndex != null) 'order_index': '$orderIndex',
      if (clearQualification)
        'qualification_id': ''
      else if (qualificationId != null)
        'qualification_id': '$qualificationId',
      if (mediaUrl != null && mediaUrl.isNotEmpty) 'media_url': mediaUrl,
      'upload_id': ?uploadId,
    });
    return Lesson.fromJson(data['lesson'] as Map<String, dynamic>);
  }

  static const _chunkSize = 4 * 1024 * 1024;
  static const _chunkRetries = 6;

  /// Sends the file in small pieces so a dropped connection only retries one piece
  /// instead of failing the whole upload. Returns the server's upload id.
  Future<String> _uploadInChunks(
    String filePath,
    void Function(int sent, int total)? onProgress,
  ) async {
    final file = File(filePath);
    final total = await file.length();
    final name = filePath.split(RegExp(r'[\\/]')).last;

    final started = await _post('/admin/uploads', {
      'name': name,
      'size': '$total',
    });
    final uploadId = started['upload_id'] as String;

    final reader = await file.open();
    try {
      var offset = 0;
      onProgress?.call(0, total);
      while (offset < total) {
        await reader.setPosition(offset);
        final bytes = await reader.read(
          total - offset < _chunkSize ? total - offset : _chunkSize,
        );
        await _sendChunk(uploadId, offset, bytes);
        offset += bytes.length;
        onProgress?.call(offset, total);
      }
    } finally {
      await reader.close();
    }
    return uploadId;
  }

  Future<void> _sendChunk(String uploadId, int offset, List<int> bytes) async {
    for (var attempt = 1; ; attempt++) {
      try {
        await _dio.post(
          '/admin/uploads/$uploadId/chunk',
          data: FormData.fromMap({
            'offset': '$offset',
            'chunk': MultipartFile.fromBytes(bytes, filename: 'chunk'),
          }),
          options: Options(receiveTimeout: const Duration(minutes: 2)),
        );
        return;
      } on DioException catch (e) {
        final status = e.response?.statusCode;
        // Client errors (validation, auth, 404) won't fix themselves by retrying.
        final retryable = status == null || status >= 500 || status == 429;
        if (!retryable || attempt >= _chunkRetries) {
          throw ApiException(_message(e), statusCode: status);
        }
        await Future<void>.delayed(Duration(seconds: attempt * 2));
      }
    }
  }

  Future<void> deleteLesson(int id) async {
    await _delete('/admin/lessons/$id');
  }

  // ---- Admin: quizzes ----

  Future<Quiz> upsertQuiz(int lessonId, int passingScore) async {
    final data = await _post('/admin/lessons/$lessonId/quiz', {
      'passing_score': '$passingScore',
    });
    return Quiz.fromJson(data['quiz'] as Map<String, dynamic>);
  }

  Future<Quiz> updateQuiz(int quizId, int passingScore) async {
    final data = await _put('/admin/quizzes/$quizId', {
      'passing_score': '$passingScore',
    });
    return Quiz.fromJson(data['quiz'] as Map<String, dynamic>);
  }

  Future<void> deleteQuiz(int quizId) async {
    await _delete('/admin/quizzes/$quizId');
  }

  Future<List<QuizSubmission>> quizSubmissions(int quizId) async {
    final data = await _get('/admin/quizzes/$quizId/submissions');
    return (data['submissions'] as List<dynamic>)
        .map((s) => QuizSubmission.fromJson(s as Map<String, dynamic>))
        .toList();
  }

  Future<void> deleteQuizSubmission(int quizId, int submissionId) async {
    await _delete('/admin/quizzes/$quizId/submissions/$submissionId');
  }

  // ---- Admin: dashboard, activity, users ----

  Future<({DashboardStats stats, List<AuditEntry> recent})>
  fetchDashboard() async {
    final data = await _get('/admin/dashboard');
    return (
      stats: DashboardStats.fromJson(data['stats'] as Map<String, dynamic>),
      recent: (data['recent_activity'] as List<dynamic>)
          .map((l) => AuditEntry.fromJson(l as Map<String, dynamic>))
          .toList(),
    );
  }

  Future<List<AuditEntry>> fetchAuditLogs() async {
    final data = await _get('/admin/audit-logs');
    return (data['logs'] as List<dynamic>)
        .map((l) => AuditEntry.fromJson(l as Map<String, dynamic>))
        .toList();
  }

  Future<({List<UserActivityEntry> logs, int? nextBefore})> fetchUserActivity({
    int? before,
  }) async {
    final data = await _get(
      '/admin/activity-logs${before == null ? '' : '?before=$before'}',
    );
    return (
      logs: (data['logs'] as List<dynamic>)
          .map(
            (item) => UserActivityEntry.fromJson(item as Map<String, dynamic>),
          )
          .toList(),
      nextBefore: data['next_before'] as int?,
    );
  }

  Future<Uint8List> fetchUserAvatar(int userId) async {
    try {
      final response = await _dio.get<List<int>>(
        '/admin/users/$userId/avatar',
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) {
        throw const ApiException('The user avatar is empty.');
      }
      return Uint8List.fromList(bytes);
    } on DioException catch (error) {
      throw ApiException(
        'Could not load a user avatar: ${_message(error)}',
        statusCode: error.response?.statusCode,
        isConnectionFailure: _isConnectionFailure(error),
      );
    }
  }

  Future<List<ManagedUser>> fetchUsers({String query = ''}) async {
    final users = <ManagedUser>[];
    var page = 1;
    while (true) {
      final data = await _get(
        '/admin/users?page=$page${query.isEmpty ? '' : '&q=${Uri.encodeQueryComponent(query)}'}',
      );
      users.addAll(
        (data['users'] as List<dynamic>).map(
          (u) => ManagedUser.fromJson(u as Map<String, dynamic>),
        ),
      );
      final nextPage = data['next_page'] as int?;
      if (nextPage == null) return users;
      if (nextPage <= page) {
        throw const ApiException(
          'Invalid user-list pagination from the server.',
        );
      }
      page = nextPage;
    }
  }

  Future<UserDetail> fetchUserDetail(int id) async {
    final data = await _get('/admin/users/$id');
    return UserDetail.fromJson(data);
  }

  Future<ManagedUser> updateUserRole(int id, String role) async {
    final data = await _put('/admin/users/$id/role', {'role': role});
    return ManagedUser.fromJson(data['user'] as Map<String, dynamic>);
  }

  Future<ManagedUser> createUser({
    required String name,
    required String email,
    required String password,
    required String role,
  }) async {
    final data = await _post('/admin/users', {
      'name': name,
      'email': email,
      'password': password,
      'role': role,
    });
    return ManagedUser.fromJson(data['user'] as Map<String, dynamic>);
  }

  Future<ManagedUser> updateUser(
    int id, {
    required String name,
    required String email,
    required String role,
    String? password,
  }) async {
    final data = await _put('/admin/users/$id', {
      'name': name,
      'email': email,
      'role': role,
      if (password != null && password.isNotEmpty) 'password': password,
    });
    return ManagedUser.fromJson(data['user'] as Map<String, dynamic>);
  }

  Future<void> deleteUser(int id) async {
    await _delete('/admin/users/$id');
  }

  Future<void> resetUserLearningData(int id) async {
    await _post('/admin/users/$id/reset-learning', {});
  }

  // ---- Admin: qualifications ----

  Future<List<Qualification>> fetchAdminQualifications() async {
    final data = await _get('/admin/qualifications');
    return (data['qualifications'] as List<dynamic>)
        .map((q) => Qualification.fromJson(q as Map<String, dynamic>))
        .toList();
  }

  Future<Qualification> createQualification({
    required String title,
    required String description,
  }) async {
    final data = await _post('/admin/qualifications', {
      'title': title,
      'description': description,
    });
    return Qualification.fromJson(
      data['qualification'] as Map<String, dynamic>,
    );
  }

  Future<Qualification> updateQualification(
    int id, {
    String? title,
    String? description,
  }) async {
    final data = await _put('/admin/qualifications/$id', {
      'title': ?title,
      'description': ?description,
    });
    return Qualification.fromJson(
      data['qualification'] as Map<String, dynamic>,
    );
  }

  Future<void> deleteQualification(int id) async {
    await _delete('/admin/qualifications/$id');
  }

  Future<void> reorderQualifications(List<int> ids) async {
    await _put('/admin/qualifications/reorder', {'ids': ids});
  }

  // ---- Admin: lesson ordering ----

  /// [ids] must list every lesson in [qualificationId] (null = unassigned) exactly once.
  Future<void> reorderLessons(int? qualificationId, List<int> ids) async {
    await _put('/admin/lessons/reorder', {
      'qualification_id': qualificationId,
      'ids': ids,
    });
  }

  // ---- Admin: questions ----

  Future<Question> createQuestion(
    int quizId, {
    required String questionText,
    required String questionType,
    List<String>? options,
    required String correctAnswer,
  }) async {
    final data = await _post('/admin/quizzes/$quizId/questions', {
      'question_text': questionText,
      'question_type': questionType,
      'options': options,
      'correct_answer': correctAnswer,
    });
    return Question.fromJson(data['question'] as Map<String, dynamic>);
  }

  Future<Question> updateQuestion(
    int id, {
    required String questionText,
    required String questionType,
    List<String>? options,
    required String correctAnswer,
  }) async {
    final data = await _put('/admin/questions/$id', {
      'question_text': questionText,
      'question_type': questionType,
      'options': options,
      'correct_answer': correctAnswer,
    });
    return Question.fromJson(data['question'] as Map<String, dynamic>);
  }

  Future<void> deleteQuestion(int id) async {
    await _delete('/admin/questions/$id');
  }

  // ---- HTTP helpers ----

  String _cacheKey(String path, int userId) =>
      'offline_api_${baseUrl}_${userId}_$path';

  Future<Map<String, dynamic>?> _cached(String path, int userId) async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_cacheKey(path, userId));
    return cached == null ? null : jsonDecode(cached) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> _get(String path) async {
    final userId = _cacheUserId;
    final cacheable =
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        userId != null &&
        (path == '/lessons' ||
            path == '/qualifications' ||
            RegExp(r'^/qualifications/\d+$').hasMatch(path));
    try {
      final response = await _dio.get(path);
      final data = response.data as Map<String, dynamic>;
      if (cacheable) {
        final prefs = await SharedPreferences.getInstance();
        if (!await prefs.setString(_cacheKey(path, userId), jsonEncode(data))) {
          throw StateError('Could not save offline lesson data.');
        }
      }
      return data;
    } on DioException catch (e) {
      if (cacheable && _isConnectionFailure(e)) {
        final cached = await _cached(path, userId);
        if (cached != null) return cached;
      }
      throw ApiException(
        _message(e),
        statusCode: e.response?.statusCode,
        isConnectionFailure: _isConnectionFailure(e),
      );
    }
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await _dio.post(path, data: body);
      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      throw ApiException(
        _message(e),
        statusCode: e.response?.statusCode,
        code: _code(e),
        isConnectionFailure: _isConnectionFailure(e),
      );
    }
  }

  Future<Map<String, dynamic>> _put(
    String path,
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await _dio.put(path, data: body);
      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      throw ApiException(_message(e), statusCode: e.response?.statusCode);
    }
  }

  Future<Map<String, dynamic>> _delete(String path) async {
    try {
      final response = await _dio.delete(path);
      final data = response.data;
      return data is Map<String, dynamic> ? data : {};
    } on DioException catch (e) {
      throw ApiException(_message(e), statusCode: e.response?.statusCode);
    }
  }

  Future<Map<String, dynamic>> _sendForm(
    String method,
    String path,
    Map<String, dynamic> fields, {
    void Function(int sent, int total)? onUploadProgress,
  }) async {
    try {
      final response = await _dio.request(
        path,
        data: FormData.fromMap(fields),
        // Big uploads are stored on the server before it replies, so allow a longer wait.
        options: Options(
          method: method,
          receiveTimeout: onUploadProgress != null
              ? const Duration(minutes: 10)
              : null,
        ),
        onSendProgress: onUploadProgress,
      );
      final data = response.data;
      if (data is! Map<String, dynamic>) {
        throw ApiException(
          'The server sent an unexpected reply (HTTP ${response.statusCode}). Please try again.',
          statusCode: response.statusCode,
        );
      }
      return data;
    } on DioException catch (e) {
      throw ApiException(_message(e), statusCode: e.response?.statusCode);
    }
  }

  String? _code(DioException e) {
    final data = e.response?.data;
    if (data is Map<String, dynamic> && data['code'] is String) {
      return data['code'] as String;
    }

    return null;
  }

  bool _isConnectionFailure(DioException e) =>
      e.response == null &&
      (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout);

  String _message(DioException e) {
    final data = e.response?.data;
    if (data is Map<String, dynamic>) {
      if (data['message'] is String) return data['message'] as String;
      final errors = data['errors'];
      if (errors is Map<String, dynamic> && errors.isNotEmpty) {
        final first = errors.values.first;
        if (first is List && first.isNotEmpty) return first.first.toString();
      }
    }
    return switch (e.type) {
      DioExceptionType.connectionTimeout || DioExceptionType.receiveTimeout =>
        'Connection timed out. Is the API server running?',
      DioExceptionType.connectionError =>
        'Cannot reach the server. Check your connection and API_URL.',
      _ => 'Request failed (${e.response?.statusCode ?? 'no response'})',
    };
  }
}
