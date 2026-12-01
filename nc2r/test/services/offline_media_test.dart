import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nc2r/services/offline_media.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.contentType);
  final String contentType;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromBytes(
    [1, 2, 3],
    200,
    headers: {
      Headers.contentTypeHeader: [contentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('downloads are scoped to account and URL, and can be removed', () async {
    SharedPreferences.setMockInitialValues({});
    final directory = await Directory.systemTemp.createTemp('nc2r_media_test_');
    addTearDown(() async {
      await directory.delete(recursive: true);
    });
    const url = 'https://example.test/video';
    final store = OfflineMediaStore(
      directory: () async => directory,
      dio: Dio()..httpClientAdapter = _Adapter('video/mp4'),
    );

    await store.download(1, 42, url);
    final file = await store.find(1, 42, url);
    expect(await file!.readAsBytes(), [1, 2, 3]);
    expect(await store.find(2, 42, url), isNull);
    expect(await store.find(1, 42, '$url?changed'), isNull);

    await store.remove(1, 42, url);
    expect(await file.exists(), isFalse);
    expect(await store.find(1, 42, url), isNull);
  });

  test('does not register an HTML response as a downloaded video', () async {
    SharedPreferences.setMockInitialValues({});
    final directory = await Directory.systemTemp.createTemp('nc2r_media_test_');
    addTearDown(() async {
      await directory.delete(recursive: true);
    });
    const url = 'https://example.test/video';
    final store = OfflineMediaStore(
      directory: () async => directory,
      dio: Dio()..httpClientAdapter = _Adapter('text/html'),
    );

    await expectLater(store.download(1, 42, url), throwsFormatException);
    expect(await store.find(1, 42, url), isNull);
  });
}
