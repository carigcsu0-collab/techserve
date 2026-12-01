import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nc2r/models/lesson.dart';
import 'package:nc2r/widgets/lesson_media.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _VideoPlatform extends VideoPlayerPlatform {
  final events = StreamController<VideoEvent>.broadcast();
  final seeks = <Duration>[];
  Duration position = const Duration(seconds: 30);
  double speed = 1;
  DataSource? source;

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    source = options.dataSource;
    return 1;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => events.stream;

  @override
  Future<void> dispose(int playerId) async {}

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> play(int playerId) async {}

  @override
  Future<void> pause(int playerId) async {}

  @override
  Future<Duration> getPosition(int playerId) async => position;

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    seeks.add(position);
    this.position = position;
  }

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {
    this.speed = speed;
  }

  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}

void main() {
  testWidgets('video allows rewind and speed changes but not forward seeking', (
    tester,
  ) async {
    final previous = VideoPlayerPlatform.instance;
    final platform = _VideoPlatform();
    VideoPlayerPlatform.instance = platform;
    addTearDown(() async {
      VideoPlayerPlatform.instance = previous;
      await platform.events.close();
    });

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: LessonMedia(
              lesson: Lesson(
                id: 1,
                title: 'Lesson',
                description: '',
                mediaUrl: 'https://example.test/video.mp4',
                mediaType: 'video',
                orderIndex: 1,
                isUnlocked: true,
                isCompleted: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    platform.events.add(
      VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(minutes: 2),
        size: const Size(640, 360),
      ),
    );
    await tester.pumpAndSettle();

    final progress = tester.widget<VideoProgressIndicator>(
      find.byType(VideoProgressIndicator),
    );
    expect(progress.allowScrubbing, isFalse);
    final progressCenter = tester.getCenter(
      find.byType(VideoProgressIndicator),
    );
    await tester.tapAt(progressCenter);
    await tester.dragFrom(progressCenter, const Offset(150, 0));
    await tester.pump();
    expect(platform.seeks, isEmpty);

    await tester.tap(find.byTooltip('Play'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.byTooltip('Rewind 10 seconds'));
    await tester.pump();
    expect(platform.seeks, [const Duration(seconds: 20)]);

    await tester.tap(find.byTooltip('Playback speed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1.5x').last);
    await tester.pumpAndSettle();
    expect(platform.speed, 1.5);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('downloaded video is opened as a local file', (tester) async {
    const url = 'https://example.test/video.mp4';
    final directory = Directory.systemTemp.createTempSync('nc2r_video_test_');
    final file = File('${directory.path}${Platform.pathSeparator}video.mp4');
    file.writeAsBytesSync([1, 2, 3]);
    final key = 'offline_video_1_1_${base64Url.encode(utf8.encode(url))}';
    SharedPreferences.setMockInitialValues({
      key: jsonEncode({'url': url, 'path': file.path}),
    });
    final previous = VideoPlayerPlatform.instance;
    final platform = _VideoPlatform();
    VideoPlayerPlatform.instance = platform;
    addTearDown(() async {
      VideoPlayerPlatform.instance = previous;
      await platform.events.close();
      directory.deleteSync(recursive: true);
    });

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: LessonMedia(
              offlineUserId: 1,
              courseDownloaded: true,
              lesson: Lesson(
                id: 1,
                title: 'Lesson',
                description: '',
                mediaUrl: url,
                mediaType: 'video',
                orderIndex: 1,
                isUnlocked: true,
                isCompleted: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(platform.source?.sourceType, DataSourceType.file);
    expect(platform.source?.uri, file.uri.toString());
    platform.events.add(
      VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(minutes: 2),
        size: const Size(640, 360),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(VideoProgressIndicator), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
