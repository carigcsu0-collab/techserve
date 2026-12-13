import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/exam.dart';
import '../models/question.dart';
import '../models/quiz_result.dart';

class OfflineCourseStore {
  OfflineCourseStore(String server)
    : _server = base64Url.encode(utf8.encode(server));

  final String _server;
  Future<void> _tail = Future.value();
  final Random _random = Random.secure();

  String _prefix(int userId) => 'offline_course_${_server}_${userId}_';
  String _key(int userId, int id) => '${_prefix(userId)}$id';

  Future<T> _locked<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<Map<String, dynamic>?> _read(
    SharedPreferences prefs,
    int userId,
    int id,
  ) async {
    final raw = prefs.getString(_key(userId, id));
    return raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
  }

  Future<void> _write(
    SharedPreferences prefs,
    int userId,
    int id,
    Map<String, dynamic> course,
  ) async {
    if (!await prefs.setString(_key(userId, id), jsonEncode(course))) {
      throw StateError('Could not save offline course data.');
    }
  }

  Future<Map<String, dynamic>?> course(int userId, int id) => _locked(() async {
    final prefs = await SharedPreferences.getInstance();
    return _read(prefs, userId, id);
  });

  Future<List<Map<String, dynamic>>> courses(int userId) => _locked(() async {
    final prefs = await SharedPreferences.getInstance();
    final prefix = _prefix(userId);
    final result = <Map<String, dynamic>>[];
    for (final key in prefs.getKeys().where((key) => key.startsWith(prefix))) {
      final raw = prefs.getString(key);
      if (raw != null) result.add(jsonDecode(raw) as Map<String, dynamic>);
    }
    return result;
  });

  Future<void> save(
    int userId,
    int id,
    Map<String, dynamic> course, {
    int? expectedRevision,
  }) => _locked(() async {
    final prefs = await SharedPreferences.getInstance();
    final previous = await _read(prefs, userId, id);
    final revision = (previous?['revision'] as int?) ?? 0;
    if (expectedRevision != null && revision != expectedRevision) {
      throw StateError('The course changed during download. Please retry.');
    }
    if (previous != null && (previous['pending'] as List).isNotEmpty) {
      throw StateError('Sync pending progress before updating this download.');
    }
    course['pending'] = <dynamic>[];
    course['revision'] = revision + 1;
    _updateProgress(course);
    await _write(prefs, userId, id, course);
  });

  Future<T> _edit<T>(
    int userId,
    int id,
    T Function(Map<String, dynamic>) change,
  ) => _locked(() async {
    final prefs = await SharedPreferences.getInstance();
    final data = await _read(prefs, userId, id);
    if (data == null) throw StateError('The offline course is not downloaded.');
    final result = change(data);
    data['revision'] = ((data['revision'] as int?) ?? 0) + 1;
    await _write(prefs, userId, id, data);
    return result;
  });

  Future<void> remove(
    int userId,
    int id, {
    required bool discardPending,
    required Future<void> Function(Map<String, dynamic>) removeMedia,
  }) => _locked(() async {
    final prefs = await SharedPreferences.getInstance();
    final data = await _read(prefs, userId, id);
    if (data == null) return;
    if (!discardPending && (data['pending'] as List).isNotEmpty) {
      throw StateError('Sync pending progress before removing this download.');
    }
    await removeMedia(data);
    if (!await prefs.remove(_key(userId, id))) {
      throw StateError('Could not remove the offline course.');
    }
  });

  Map<String, dynamic> _action(
    String type,
    int targetId,
    Map<int, String>? answers,
    Map<String, dynamic> expected,
    int learningResetVersion,
  ) => {
    'action_id': List.generate(
      16,
      (_) => _random.nextInt(256),
    ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(),
    'type': type,
    'target_id': targetId,
    'occurred_at': DateTime.now().toUtc().toIso8601String(),
    'learning_reset_version': learningResetVersion,
    if (answers != null)
      'answers': answers.map((key, value) => MapEntry(key.toString(), value)),
    'expected': expected,
  };

  static List<Map<String, dynamic>> _lessons(Map<String, dynamic> course) =>
      (course['detail']['lessons'] as List).cast<Map<String, dynamic>>();

  static Map<String, dynamic> _lesson(
    Map<String, dynamic> course,
    int lessonId,
  ) => _lessons(course).firstWhere((lesson) => lesson['id'] == lessonId);

  static void _requireUnlocked(Map<String, dynamic> lesson) {
    if (lesson['is_unlocked'] != true) {
      throw StateError('This lesson is locked.');
    }
  }

  static void _updateProgress(Map<String, dynamic> course) {
    final detail = course['detail'] as Map<String, dynamic>;
    final exams = detail['exams'] as Map<String, dynamic>;
    final pre = exams['pre'] as Map<String, dynamic>?;
    final preCompleted = pre == null || pre['taken'] == true;
    var previousCompleted = true;
    final lessons = _lessons(course);
    for (final lesson in lessons) {
      lesson['is_unlocked'] = preCompleted && previousCompleted;
      previousCompleted = lesson['is_completed'] == true;
    }
    final completed = lessons
        .where((lesson) => lesson['is_completed'] == true)
        .length;
    final qualification = detail['qualification'] as Map<String, dynamic>;
    qualification['lesson_count'] = lessons.length;
    qualification['completed_count'] = completed;
    qualification['progress'] = lessons.isEmpty
        ? 0.0
        : completed / lessons.length;
    qualification['is_completed'] =
        lessons.isNotEmpty && completed == lessons.length;
    final post = exams['post'] as Map<String, dynamic>?;
    if (post != null) {
      post['available'] =
          lessons.isNotEmpty &&
          completed == lessons.length &&
          (pre == null || pre['taken'] == true);
    }
  }

  static bool _correct(Question question, String? answer) {
    if (answer == null || question.correctAnswer == null) return false;
    if (question.isFreeText) {
      return answer.trim().toLowerCase() ==
          question.correctAnswer!.trim().toLowerCase();
    }
    return answer == question.correctAnswer;
  }

  Future<void> completeLesson(int userId, int courseId, int lessonId) =>
      _edit(userId, courseId, (course) {
        final lesson = _lesson(course, lessonId);
        _requireUnlocked(lesson);
        if (lesson['has_quiz'] == true) {
          throw StateError('Pass the lesson quiz to complete this lesson.');
        }
        lesson['is_completed'] = true;
        (course['pending'] as List).add(
          _action('lesson', lessonId, null, {
            'completed': true,
          }, (course['learning_reset_version'] as int?) ?? 0),
        );
        _updateProgress(course);
      });

  Future<QuizResult> submitQuiz(
    int userId,
    int courseId,
    int quizId,
    Map<int, String> answers,
  ) => _edit(userId, courseId, (course) {
    final quizzes = course['quizzes'] as Map<String, dynamic>;
    final quiz = quizzes.values.cast<Map<String, dynamic>>().firstWhere(
      (item) => item['id'] == quizId,
    );
    final lesson = _lesson(course, quiz['lesson_id'] as int);
    _requireUnlocked(lesson);
    final questions = (quiz['questions'] as List)
        .map((item) => Question.fromJson(item as Map<String, dynamic>))
        .toList();
    final correct = questions.where((q) => _correct(q, answers[q.id])).length;
    final score = questions.isEmpty
        ? 0
        : (100 * correct / questions.length).round();
    final passed = score >= (quiz['passing_score'] as int);
    if (passed) lesson['is_completed'] = true;
    (course['pending'] as List).add(
      _action('quiz', quizId, answers, {
        'score': score,
        'passed': passed,
      }, (course['learning_reset_version'] as int?) ?? 0),
    );
    _updateProgress(course);
    final lessons = _lessons(course);
    final index = lessons.indexWhere((item) => item['id'] == lesson['id']);
    final nextUnlocked =
        index >= 0 &&
        index + 1 < lessons.length &&
        lessons[index + 1]['is_unlocked'] == true;
    return QuizResult(
      score: score,
      passed: passed,
      nextLessonUnlocked: nextUnlocked,
      courseCompleted: false,
      certificateUrl: null,
    );
  });

  ExamPaper exam(Map<String, dynamic> course, String type) {
    final exam =
        (course['exams'] as Map<String, dynamic>)[type]
            as Map<String, dynamic>?;
    if (exam == null) throw StateError('This test is not downloaded.');
    final status =
        (course['detail']['exams'] as Map<String, dynamic>)[type]
            as Map<String, dynamic>?;
    if (type == 'post' && status?['available'] != true) {
      throw StateError('Finish all lessons to unlock the post-test.');
    }
    final questions = (exam['questions'] as List).map((item) {
      final question = Question.fromJson(item as Map<String, dynamic>);
      final options = [...question.options]..shuffle(_random);
      return Question(
        id: question.id,
        questionText: question.questionText,
        type: question.type,
        options: options,
        correctAnswer: question.correctAnswer,
      );
    }).toList()..shuffle(_random);
    return ExamPaper(
      id: exam['id'] as int,
      type: type,
      passingScore: exam['passing_score'] as int,
      questions: questions.take(exam['question_count'] as int).toList(),
    );
  }

  Future<ExamResult> submitExam(
    int userId,
    int courseId,
    int examId,
    Map<int, String> answers,
  ) => _edit(userId, courseId, (course) {
    final exams = course['exams'] as Map<String, dynamic>;
    final exam = exams.values.cast<Map<String, dynamic>>().firstWhere(
      (item) => item['id'] == examId,
    );
    final type = exam['type'] as String;
    final statuses = course['detail']['exams'] as Map<String, dynamic>;
    final status = statuses[type] as Map<String, dynamic>;
    if (type == 'post' && status['available'] != true) {
      throw StateError('Finish all lessons to unlock the post-test.');
    }
    final questions = (exam['questions'] as List).map(
      (item) => Question.fromJson(item as Map<String, dynamic>),
    );
    final total = exam['question_count'] as int;
    final correct = min(
      total,
      questions.where((q) => _correct(q, answers[q.id])).length,
    );
    final score = total == 0 ? 0 : (100 * correct / total).round();
    final passed = score >= (exam['passing_score'] as int);
    status['taken'] = true;
    status['passed'] = status['passed'] == true || passed;
    status['best_score'] = max((status['best_score'] as int?) ?? 0, score);
    (course['pending'] as List).add(
      _action('exam', examId, answers, {
        'score': score,
        'passed': passed,
      }, (course['learning_reset_version'] as int?) ?? 0),
    );
    _updateProgress(course);
    return ExamResult(
      score: score,
      correct: correct,
      total: total,
      passed: passed,
      type: type,
      certificateUrl: null,
    );
  });

  Future<void> acknowledge(int userId, int courseId, String actionId) =>
      _edit(userId, courseId, (course) {
        final pending = course['pending'] as List;
        if (pending.isEmpty || pending.first['action_id'] != actionId) {
          throw StateError('Offline actions are out of order.');
        }
        pending.removeAt(0);
      });
}
