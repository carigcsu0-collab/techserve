import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/exam.dart';
import '../models/lesson.dart';
import '../models/qualification.dart';
import 'api_provider.dart';
import 'auth_provider.dart';
import 'refresh_provider.dart';

class LessonNotifier extends AsyncNotifier<List<Lesson>> {
  @override
  Future<List<Lesson>> build() {
    ref.listen(refreshTickProvider, (_, _) => unawaited(refresh()));
    final userId = ref.watch(authProvider.select((auth) => auth.value?.id));
    if (userId == null) return Future.value([]);
    return ref.read(apiServiceProvider).fetchLessons();
  }

  /// Refreshes from the server. On failure, keeps the last good (possibly
  /// optimistic) data on screen instead of replacing it with an error state
  /// — losing the just-applied unlock over a transient network blip would
  /// be worse than briefly showing slightly-stale data. The error is still
  /// reported so callers can react if they need to.
  Future<void> refresh() async {
    final userId = ref.read(authProvider).value?.id;
    if (userId == null) return;
    final previous = state.value;
    final result = await AsyncValue.guard(
      () => ref.read(apiServiceProvider).fetchLessons(),
    );
    if (ref.read(authProvider).value?.id != userId) return;
    final certificate = ref.read(apiServiceProvider).latestSyncedCertificate;
    if (certificate != null) {
      ref.read(authProvider.notifier).setCertificate(certificate);
    }
    state = result.hasError && previous != null
        ? AsyncValue.data(previous)
        : result;
  }

  /// Optimistically mark [lessonId] completed and unlock the next lesson in
  /// the same qualification. Lessons in other qualifications are unaffected.
  /// [refresh] then pulls the authoritative list (freshly unlocked lessons
  /// include media_url).
  void applyQuizPass(int lessonId) {
    final lessons = state.value;
    if (lessons == null) return;

    final index = lessons.indexWhere((l) => l.id == lessonId);
    if (index < 0) return;

    final qualificationId = lessons[index].qualificationId;
    final updated = [...lessons];
    updated[index] = updated[index].copyWith(isCompleted: true);

    for (var i = index + 1; i < updated.length; i++) {
      if (updated[i].qualificationId == qualificationId) {
        updated[i] = updated[i].copyWith(isUnlocked: true);
        break;
      }
    }
    state = AsyncValue.data(updated);
    ref.invalidate(qualificationsProvider);
  }
}

final lessonProvider = AsyncNotifierProvider<LessonNotifier, List<Lesson>>(
  LessonNotifier.new,
);

final offlineCourseStatusProvider = FutureProvider.autoDispose
    .family<({bool downloaded, int pending}), int>((ref, id) {
      ref.watch(refreshTickProvider);
      ref.watch(authProvider.select((auth) => auth.value?.id));
      return ref.read(apiServiceProvider).offlineCourseStatus(id);
    });

final qualificationsProvider = FutureProvider<List<Qualification>>((ref) {
  ref.watch(refreshTickProvider);
  if (ref.watch(authProvider.select((auth) => auth.value?.id)) == null) {
    return Future.value([]);
  }
  return ref.read(apiServiceProvider).fetchQualifications();
});

final qualificationDetailProvider = FutureProvider.autoDispose
    .family<
      ({Qualification qualification, List<Lesson> lessons, ExamStatuses exams}),
      int
    >((ref, id) {
      ref.watch(refreshTickProvider);
      if (ref.watch(authProvider.select((auth) => auth.value?.id)) == null) {
        throw StateError('Sign in to view this qualification.');
      }
      return ref.read(apiServiceProvider).fetchQualification(id);
    });

/// Admin view: includes all qualifications.
final adminQualificationsProvider = FutureProvider<List<Qualification>>((ref) {
  ref.watch(refreshTickProvider);
  return ref.read(apiServiceProvider).fetchAdminQualifications();
});
