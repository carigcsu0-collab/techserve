import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class OfflineMediaStore {
  OfflineMediaStore({Dio? dio, Future<Directory> Function()? directory})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 60),
            ),
          ),
      _directory = directory ?? getApplicationDocumentsDirectory;

  final Dio _dio;
  final Future<Directory> Function() _directory;

  String _key(int userId, int lessonId, String url) =>
      'offline_video_${userId}_${lessonId}_${base64Url.encode(utf8.encode(url))}';

  Future<File?> find(int userId, int lessonId, String url) async {
    final prefs = await SharedPreferences.getInstance();
    final raw =
        prefs.getString(_key(userId, lessonId, url)) ??
        prefs.getString('offline_video_${userId}_$lessonId');
    if (raw == null) return null;
    final entry = jsonDecode(raw) as Map<String, dynamic>;
    if (entry['url'] != url) return null;
    final file = File(entry['path'] as String);
    return await file.exists() ? file : null;
  }

  Future<void> download(
    int userId,
    int lessonId,
    String url, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final uri = Uri.parse(url);
    if (uri.scheme != 'https' && uri.scheme != 'http') {
      throw ArgumentError('The video must be an HTTP or HTTPS file.');
    }
    final root = await _directory();
    final folder = Directory(
      '${root.path}${Platform.pathSeparator}offline_media'
      '${Platform.pathSeparator}$userId',
    );
    await folder.create(recursive: true);
    final name = '${lessonId}_${DateTime.now().microsecondsSinceEpoch}';
    final temporary = File('${folder.path}${Platform.pathSeparator}$name.part');
    final completed = File(
      '${folder.path}${Platform.pathSeparator}$name.video',
    );
    var registered = false;
    try {
      final response = await _dio.download(
        url,
        temporary.path,
        onReceiveProgress: onProgress,
        cancelToken: cancelToken,
      );
      final contentType = response.headers.value(Headers.contentTypeHeader);
      if (contentType != null &&
          (contentType.startsWith('text/') ||
              contentType.contains('mpegurl') ||
              contentType.contains('json'))) {
        throw const FormatException(
          'The URL is not a downloadable video file.',
        );
      }
      if (await temporary.length() == 0) {
        throw const FormatException('The downloaded video is empty.');
      }
      await temporary.rename(completed.path);
      final prefs = await SharedPreferences.getInstance();
      final key = _key(userId, lessonId, url);
      final previous = prefs.getString(key);
      final saved = await prefs.setString(
        key,
        jsonEncode({'url': url, 'path': completed.path}),
      );
      if (!saved) throw StateError('Could not save the video download.');
      registered = true;
      if (previous != null) {
        final old = jsonDecode(previous) as Map<String, dynamic>;
        final oldFile = File(old['path'] as String);
        if (oldFile.path != completed.path && await oldFile.exists()) {
          await oldFile.delete();
        }
      }
    } finally {
      if (await temporary.exists()) await temporary.delete();
      if (!registered && await completed.exists()) await completed.delete();
    }
  }

  Future<void> remove(int userId, int lessonId, String url) async {
    final prefs = await SharedPreferences.getInstance();
    var key = _key(userId, lessonId, url);
    if (!prefs.containsKey(key)) key = 'offline_video_${userId}_$lessonId';
    final raw = prefs.getString(key);
    if (raw == null) return;
    final entry = jsonDecode(raw) as Map<String, dynamic>;
    if (entry['url'] != url) return;
    final file = File(entry['path'] as String);
    if (await file.exists()) await file.delete();
    if (!await prefs.remove(key)) {
      throw StateError('Could not remove the video download.');
    }
  }
}
