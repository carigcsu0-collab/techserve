import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shimmer/shimmer.dart';
import 'package:video_player/video_player.dart';

import '../models/lesson.dart';
import '../providers/offline_download_provider.dart';
import '../services/offline_media.dart';
import 'activity_page.dart';
import 'offline_download_status_tile.dart';

/// Renders the lesson media: chewie video player or cached network image.
class LessonMedia extends ConsumerStatefulWidget {
  final Lesson lesson;
  final int? offlineUserId;
  final bool courseDownloaded;

  const LessonMedia({
    super.key,
    required this.lesson,
    this.offlineUserId,
    this.courseDownloaded = false,
  });

  @override
  ConsumerState<LessonMedia> createState() => _LessonMediaState();
}

class _LessonMediaState extends ConsumerState<LessonMedia> {
  VideoPlayerController? _videoController;
  ChewieController? _chewieController;
  Object? _error;
  final _offlineMedia = OfflineMediaStore();
  bool _downloaded = false;
  bool _removing = false;
  int _generation = 0;
  File? _imageFile;

  @override
  void initState() {
    super.initState();
    if (widget.lesson.isVideo && widget.lesson.mediaUrl != null) {
      _initVideo(widget.lesson.mediaUrl!);
    } else if (widget.lesson.mediaUrl != null) {
      _initImage(widget.lesson.mediaUrl!);
    }
  }

  @override
  void didUpdateWidget(LessonMedia oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Same widget instance can be reused (e.g. after a refresh swaps in a
    // newly-unlocked lesson) — reinitialize media instead of leaking the
    // old controller and silently showing stale content.
    if (oldWidget.lesson.mediaUrl == widget.lesson.mediaUrl &&
        oldWidget.lesson.mediaType == widget.lesson.mediaType &&
        oldWidget.lesson.id == widget.lesson.id &&
        oldWidget.offlineUserId == widget.offlineUserId) {
      return;
    }
    _generation++;
    _disposeVideo();
    setState(() {
      _error = null;
      _downloaded = false;
      _removing = false;
      _imageFile = null;
    });
    if (widget.lesson.isVideo && widget.lesson.mediaUrl != null) {
      _initVideo(widget.lesson.mediaUrl!);
    } else if (widget.lesson.mediaUrl != null) {
      _initImage(widget.lesson.mediaUrl!);
    }
  }

  Future<void> _initImage(String url) async {
    final userId = widget.offlineUserId;
    if (userId == null) return;
    final generation = _generation;
    try {
      final file = await _offlineMedia.find(userId, widget.lesson.id, url);
      if (mounted && generation == _generation) {
        setState(() => _imageFile = file);
      }
    } catch (error) {
      if (mounted && generation == _generation) setState(() => _error = error);
    }
  }

  Future<void> _initVideo(String url) async {
    final generation = _generation;
    VideoPlayerController? controller;
    try {
      final userId = widget.offlineUserId;
      final file = userId == null
          ? null
          : await _offlineMedia.find(userId, widget.lesson.id, url);
      if (!mounted || generation != _generation) return;
      setState(() => _downloaded = file != null);
      final activeController = file == null
          ? VideoPlayerController.networkUrl(Uri.parse(url))
          : VideoPlayerController.file(file);
      controller = activeController;
      await activeController.initialize();
      // The url this controller was created for may no longer match the
      // widget's current lesson (rapid updates, or disposed mid-flight).
      if (!mounted || generation != _generation) {
        activeController.dispose();
        return;
      }
      setState(() {
        _videoController = activeController;
        _chewieController = ChewieController(
          videoPlayerController: activeController,
          autoPlay: false,
          looping: false,
          customControls: _LessonVideoControls(lessonId: widget.lesson.id),
        );
      });
    } catch (e) {
      controller?.dispose();
      if (mounted && generation == _generation) setState(() => _error = e);
    }
  }

  Future<void> _toggleDownload() async {
    final userId = widget.offlineUserId;
    final url = widget.lesson.mediaUrl;
    if (userId == null ||
        url == null ||
        _removing ||
        ref.read(offlineDownloadProvider)?.running == true ||
        ref.read(offlineRemovalInProgressProvider)) {
      return;
    }
    final lessonId = widget.lesson.id;
    if (!_downloaded) {
      unawaited(
        ref
            .read(offlineDownloadProvider.notifier)
            .downloadVideo(userId, lessonId, url),
      );
      return;
    }
    final generation = _generation;
    final removal = ref.read(offlineRemovalInProgressProvider.notifier);
    removal.state = true;
    setState(() => _removing = true);
    try {
      await _offlineMedia.remove(userId, lessonId, url);
      trackActivity(ref, 'Removed video for lesson #$lessonId');
      if (!mounted || generation != _generation) return;
      setState(() => _downloaded = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Download removed.')));
    } catch (error) {
      if (mounted && generation == _generation) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Video download failed: $error')),
        );
      }
    } finally {
      removal.state = false;
      if (mounted && generation == _generation) {
        setState(() => _removing = false);
      }
    }
  }

  void _retryVideo() {
    if (_removing) return;
    final url = widget.lesson.mediaUrl;
    if (url == null) return;
    _generation++;
    _disposeVideo();
    setState(() => _error = null);
    _initVideo(url);
  }

  void _disposeVideo() {
    _chewieController?.dispose();
    _videoController?.dispose();
    _chewieController = null;
    _videoController = null;
  }

  @override
  void dispose() {
    _generation++;
    _disposeVideo();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<OfflineDownloadStatus?>(offlineDownloadProvider, (
      previous,
      next,
    ) {
      if (previous?.running == true &&
          next?.running == false &&
          next?.error == null &&
          next?.userId == widget.offlineUserId &&
          next?.lessonId == widget.lesson.id) {
        setState(() => _downloaded = true);
      }
    });
    final download = ref.watch(offlineDownloadProvider);
    final removing = ref.watch(offlineRemovalInProgressProvider);
    final visibleDownload = download?.userId == widget.offlineUserId
        ? download
        : null;
    final url = widget.lesson.mediaUrl;

    if (url == null) {
      return const _MediaPlaceholder(icon: Icons.lock, label: 'Locked');
    }

    if (!widget.lesson.isVideo) {
      if (_error != null) {
        return const _MediaPlaceholder(
          icon: Icons.error_outline,
          label: 'Image could not be loaded',
        );
      }
      final file = _imageFile;
      if (file != null) {
        return Image.file(
          file,
          fit: BoxFit.cover,
          height: 220,
          width: double.infinity,
          errorBuilder: (_, _, _) => const _MediaPlaceholder(
            icon: Icons.broken_image,
            label: 'Downloaded image could not be loaded',
          ),
        );
      }
      return CachedNetworkImage(
        imageUrl: url,
        fit: BoxFit.cover,
        height: 220,
        width: double.infinity,
        placeholder: (_, _) => const _ShimmerMediaPlaceholder(),
        errorWidget: (_, _, _) => const _MediaPlaceholder(
          icon: Icons.broken_image,
          label: 'Failed to load image',
        ),
      );
    }

    final chewie = _chewieController;
    Widget player;
    if (_error != null) {
      player = _MediaPlaceholder(
        icon: Icons.error_outline,
        label: 'Video could not be loaded',
        actionLabel: 'Retry',
        onAction: _retryVideo,
      );
    } else if (chewie == null) {
      player = const _ShimmerMediaPlaceholder();
    } else {
      player = AspectRatio(
        aspectRatio: 16 / 9,
        child: Chewie(controller: chewie),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        player,
        if (visibleDownload != null)
          OfflineDownloadStatusTile(
            status: visibleDownload,
            onDismiss: ref.read(offlineDownloadProvider.notifier).dismiss,
          ),
        if (widget.offlineUserId != null && !widget.courseDownloaded)
          TextButton.icon(
            onPressed: _removing || removing || download?.running == true
                ? null
                : _toggleDownload,
            icon: Icon(_downloaded ? Icons.delete_outline : Icons.download),
            label: Text(_downloaded ? 'Remove download' : 'Download video'),
          ),
      ],
    );
  }
}

class _LessonVideoControls extends ConsumerStatefulWidget {
  const _LessonVideoControls({required this.lessonId});

  final int lessonId;

  @override
  ConsumerState<_LessonVideoControls> createState() =>
      _LessonVideoControlsState();
}

class _LessonVideoControlsState extends ConsumerState<_LessonVideoControls> {
  bool _rewinding = false;

  Future<void> _perform(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Video control failed. Please try again.'),
          ),
        );
      }
    }
  }

  Future<void> _rewind(VideoPlayerController video) async {
    if (_rewinding) return;
    setState(() => _rewinding = true);
    final target = video.value.position - const Duration(seconds: 10);
    await _perform(() async {
      await video.seekTo(target.isNegative ? Duration.zero : target);
      if (mounted) {
        trackActivity(ref, 'Rewound video for lesson #${widget.lessonId}');
      }
    });
    if (mounted) setState(() => _rewinding = false);
  }

  @override
  Widget build(BuildContext context) {
    final chewie = ChewieController.of(context);
    final video = chewie.videoPlayerController;
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: video,
      builder: (context, value, _) => Align(
        alignment: Alignment.bottomCenter,
        child: ColoredBox(
          color: Colors.black87,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              VideoProgressIndicator(video, allowScrubbing: false),
              Row(
                children: [
                  IconButton(
                    color: Colors.white,
                    tooltip: value.isPlaying ? 'Pause' : 'Play',
                    icon: Icon(
                      value.isPlaying ? Icons.pause : Icons.play_arrow,
                    ),
                    onPressed: () => _perform(() async {
                      if (value.isPlaying) {
                        await video.pause();
                      } else {
                        await video.play();
                      }
                      if (mounted) {
                        trackActivity(
                          ref,
                          '${value.isPlaying ? 'Paused' : 'Played'} video for lesson #${widget.lessonId}',
                        );
                      }
                    }),
                  ),
                  IconButton(
                    color: Colors.white,
                    tooltip: 'Rewind 10 seconds',
                    icon: const Icon(Icons.replay_10),
                    onPressed: _rewinding || value.position == Duration.zero
                        ? null
                        : () => _rewind(video),
                  ),
                  IconButton(
                    color: Colors.white,
                    tooltip: value.volume == 0 ? 'Unmute' : 'Mute',
                    icon: Icon(
                      value.volume == 0 ? Icons.volume_off : Icons.volume_up,
                    ),
                    onPressed: () => _perform(() async {
                      await video.setVolume(value.volume == 0 ? 1 : 0);
                      if (mounted) {
                        trackActivity(
                          ref,
                          '${value.volume == 0 ? 'Unmuted' : 'Muted'} video for lesson #${widget.lessonId}',
                        );
                      }
                    }),
                  ),
                  const Spacer(),
                  PopupMenuButton<double>(
                    tooltip: 'Playback speed',
                    initialValue: value.playbackSpeed,
                    onSelected: (speed) => _perform(() async {
                      await video.setPlaybackSpeed(speed);
                      if (mounted) {
                        trackActivity(
                          ref,
                          'Changed playback speed for lesson #${widget.lessonId}',
                        );
                      }
                    }),
                    itemBuilder: (_) => [
                      for (final speed in chewie.playbackSpeeds)
                        PopupMenuItem(value: speed, child: Text('${speed}x')),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        '${value.playbackSpeed}x',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                  IconButton(
                    color: Colors.white,
                    tooltip: chewie.isFullScreen
                        ? 'Exit full screen'
                        : 'Full screen',
                    icon: Icon(
                      chewie.isFullScreen
                          ? Icons.fullscreen_exit
                          : Icons.fullscreen,
                    ),
                    onPressed: () {
                      final entering = !chewie.isFullScreen;
                      chewie.toggleFullScreen();
                      trackActivity(
                        ref,
                        '${entering ? 'Entered' : 'Exited'} full screen for lesson #${widget.lessonId}',
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shimmer skeleton shown while an image or video is loading — replaces
/// the plain spinner with a placeholder that reads as "media incoming".
class _ShimmerMediaPlaceholder extends StatelessWidget {
  const _ShimmerMediaPlaceholder();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Shimmer.fromColors(
      baseColor: colors.surfaceContainerHighest,
      highlightColor: colors.surface,
      child: Container(
        height: 220,
        width: double.infinity,
        color: Colors.white,
      ),
    );
  }
}

class _MediaPlaceholder extends StatelessWidget {
  final IconData icon;
  final String? label;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _MediaPlaceholder({
    required this.icon,
    this.label,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 220,
      width: double.infinity,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
          if (label != null) ...[const SizedBox(height: 8), Text(label!)],
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 8),
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}
