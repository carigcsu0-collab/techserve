import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/qualification.dart';
import '../providers/api_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/lesson_provider.dart';
import '../services/error_messages.dart';
import '../widgets/app_page_route.dart';
import '../widgets/lesson_tile.dart';
import '../widgets/shimmer_lesson_list.dart';
import 'lesson_detail_screen.dart';
import 'exam_screen.dart';

class QualificationDetailScreen extends ConsumerStatefulWidget {
  final int qualificationId;
  final String? fallbackTitle;

  const QualificationDetailScreen({
    super.key,
    required this.qualificationId,
    this.fallbackTitle,
  });

  @override
  ConsumerState<QualificationDetailScreen> createState() =>
      _QualificationDetailScreenState();
}

class _QualificationDetailScreenState
    extends ConsumerState<QualificationDetailScreen> {
  bool _downloading = false;
  int _completed = 0;
  int _total = 0;

  Future<void> _download() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Download for offline use?'),
        content: const Text(
          'This downloads the course, its media and assessments to this device. '
          'It may use significant storage and data.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Download'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _downloading = true;
      _completed = 0;
      _total = 0;
    });
    try {
      await ref
          .read(apiServiceProvider)
          .downloadOfflineCourse(
            widget.qualificationId,
            onProgress: (completed, total) {
              if (mounted) {
                setState(() {
                  _completed = completed;
                  _total = total;
                });
              }
            },
          );
      if (!mounted) return;
      ref.invalidate(offlineCourseStatusProvider(widget.qualificationId));
      ref.invalidate(qualificationDetailProvider(widget.qualificationId));
      ref.invalidate(qualificationsProvider);
      await ref.read(lessonProvider.notifier).refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Course downloaded for offline use.')),
        );
      }
    } catch (error) {
      if (mounted) {
        final message = switch (error) {
          FormatException() => error.message,
          StateError() => error.message,
          FileSystemException() =>
            'Could not save the media. Check device storage.',
          DioException() =>
            'Could not download the media. Check the connection and video URL.',
          _ => friendlyError(error),
        };
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Download failed: $message')));
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _sync() async {
    try {
      final api = ref.read(apiServiceProvider);
      final synced = await api.syncOfflineActions();
      if (!mounted) return;
      if (api.latestSyncedCertificate != null) {
        ref
            .read(authProvider.notifier)
            .setCertificate(api.latestSyncedCertificate!);
      }
      ref.invalidate(offlineCourseStatusProvider(widget.qualificationId));
      ref.invalidate(qualificationDetailProvider(widget.qualificationId));
      ref.invalidate(qualificationsProvider);
      await ref.read(lessonProvider.notifier).refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              synced
                  ? 'Offline progress synchronized.'
                  : 'No connection. Progress remains saved on this device.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyError(error))));
      }
    }
  }

  Future<void> _removeDownload() async {
    final api = ref.read(apiServiceProvider);
    ({bool downloaded, int pending}) status;
    try {
      status = await api.offlineCourseStatus(widget.qualificationId);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyError(error))));
      }
      return;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove offline course?'),
        content: Text(
          status.pending == 0
              ? 'The downloaded course and its media will be removed from this device.'
              : 'This removes the downloaded course and discards ${status.pending} '
                    'result(s) not yet confirmed by the server. Some may already '
                    'have reached the server.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _downloading = true);
    try {
      await api.removeOfflineCourse(
        widget.qualificationId,
        discardPending: status.pending > 0,
      );
      if (!mounted) return;
      ref.invalidate(offlineCourseStatusProvider(widget.qualificationId));
      ref.invalidate(qualificationDetailProvider(widget.qualificationId));
      ref.invalidate(qualificationsProvider);
      await ref.read(lessonProvider.notifier).refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Offline course removed.')),
        );
      }
    } catch (error) {
      if (mounted) {
        final message = error is StateError
            ? error.message
            : friendlyError(error);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not remove download: $message')),
        );
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final qualificationId = widget.qualificationId;
    final detail = ref.watch(qualificationDetailProvider(qualificationId));
    final supported =
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        ref.watch(authProvider).value?.isAdmin == false;
    final status = supported
        ? ref.watch(offlineCourseStatusProvider(qualificationId))
        : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.fallbackTitle ?? 'Qualification'),
        actions: [
          if (supported && (status?.value?.pending ?? 0) > 0)
            IconButton(
              tooltip: 'Sync offline progress',
              onPressed: _downloading ? null : _sync,
              icon: const Icon(Icons.sync),
            ),
          if (supported && status?.value?.downloaded == true)
            IconButton(
              tooltip: 'Remove offline course',
              onPressed: _downloading ? null : _removeDownload,
              icon: const Icon(Icons.delete_outline),
            ),
          if (supported)
            IconButton(
              tooltip: status?.value?.downloaded == true
                  ? 'Update offline course'
                  : 'Download course',
              onPressed: _downloading ? null : _download,
              icon: Icon(
                status?.value?.downloaded == true
                    ? Icons.download_done
                    : Icons.download,
              ),
            ),
        ],
      ),
      body: detail.when(
        loading: () => const ShimmerLessonList(),
        error: (error, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(friendlyError(error), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: () => ref.invalidate(
                  qualificationDetailProvider(qualificationId),
                ),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
        data: (data) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(qualificationDetailProvider(qualificationId));
            await ref.read(qualificationDetailProvider(qualificationId).future);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              ValueListenableBuilder<String?>(
                valueListenable: ref.read(apiServiceProvider).offlineSyncError,
                builder: (context, error, _) => error == null
                    ? const SizedBox.shrink()
                    : ListTile(
                        leading: const Icon(Icons.sync_problem),
                        title: const Text('Offline progress needs attention'),
                        subtitle: Text(error),
                      ),
              ),
              if (_downloading)
                ListTile(
                  title: Text(
                    _total == 0
                        ? 'Preparing download'
                        : 'Downloading course media: $_completed of $_total',
                  ),
                  subtitle: LinearProgressIndicator(
                    value: _total == 0 ? null : _completed / _total,
                  ),
                ),
              if (status?.hasError == true)
                ListTile(title: Text(friendlyError(status!.error!))),
              if (status?.value?.downloaded == true)
                ListTile(
                  leading: const Icon(Icons.offline_pin),
                  title: const Text('Available offline'),
                  subtitle: Text(
                    (status?.value?.pending ?? 0) > 0
                        ? '${status!.value!.pending} result(s) waiting to sync.'
                        : 'Progress syncs automatically when online.',
                  ),
                ),
              _Header(qualification: data.qualification),
              if (data.exams.pre != null)
                _ExamCard(
                  title: 'Pre-Test',
                  subtitle: data.exams.pre!.taken
                      ? 'Done — score ${data.exams.pre!.bestScore ?? 0}%'
                      : 'Required before you can start the lessons '
                            '(${data.exams.pre!.items} items)',
                  icon: Icons.fact_check_outlined,
                  done: data.exams.pre!.taken,
                  buttonLabel: data.exams.pre!.taken ? 'Retake' : 'Start',
                  onPressed: () => _openExam(context, ref, 'pre'),
                ),
              for (final lesson in data.lessons)
                LessonTile(
                  lesson: lesson,
                  onTap: () async {
                    if (!lesson.isUnlocked) {
                      final needsPre =
                          data.exams.pre != null && !data.exams.pre!.taken;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            needsPre
                                ? 'Take the Pre-Test first to unlock the lessons.'
                                : 'Complete the previous lesson to unlock this one.',
                          ),
                        ),
                      );
                      return;
                    }
                    await Navigator.of(context).push(
                      SlidePageRoute(
                        builder: (_) => LessonDetailScreen(lesson: lesson),
                      ),
                    );
                    if (!context.mounted) return;
                    // Pick up the newly unlocked lesson and updated progress.
                    ref.invalidate(
                      qualificationDetailProvider(qualificationId),
                    );
                    ref.invalidate(
                      offlineCourseStatusProvider(qualificationId),
                    );
                    ref.invalidate(qualificationsProvider);
                  },
                ),
              if (data.lessons.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(
                    child: Text(
                      'Lessons for this qualification are coming soon.',
                    ),
                  ),
                ),
              if (data.exams.post != null)
                _ExamCard(
                  title: 'Post-Test',
                  subtitle: !data.exams.post!.available
                      ? 'Finish all lessons to unlock (${data.exams.post!.items} items)'
                      : data.exams.post!.taken
                      ? 'Best score ${data.exams.post!.bestScore ?? 0}%'
                            '${data.exams.post!.passed ? ' — passed' : ''}'
                      : '${data.exams.post!.items} items',
                  icon: Icons.workspace_premium_outlined,
                  done: data.exams.post!.passed,
                  buttonLabel: data.exams.post!.taken ? 'Retake' : 'Start',
                  onPressed: data.exams.post!.available
                      ? () => _openExam(context, ref, 'post')
                      : null,
                ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openExam(
    BuildContext context,
    WidgetRef ref,
    String type,
  ) async {
    await Navigator.of(context).push(
      SlidePageRoute(
        builder: (_) =>
            ExamScreen(qualificationId: widget.qualificationId, type: type),
      ),
    );
    if (!context.mounted) return;
    ref.invalidate(qualificationDetailProvider(widget.qualificationId));
    ref.invalidate(offlineCourseStatusProvider(widget.qualificationId));
    ref.invalidate(qualificationsProvider);
  }
}

class _ExamCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool done;
  final String buttonLabel;
  final VoidCallback? onPressed;

  const _ExamCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.done,
    required this.buttonLabel,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: ListTile(
        leading: Icon(
          done ? Icons.check_circle : icon,
          color: done ? Colors.green : null,
        ),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: FilledButton(onPressed: onPressed, child: Text(buttonLabel)),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final Qualification qualification;

  const _Header({required this.qualification});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = qualification;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      color: theme.colorScheme.primaryContainer,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            q.title,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            q.description,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(height: 16),
          LinearProgressIndicator(value: q.progress, minHeight: 8),
          const SizedBox(height: 8),
          Text(
            q.isCompleted
                ? 'Completed. All ${q.lessonCount} lessons passed.'
                : '${q.completedCount} of ${q.lessonCount} lessons completed',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}
