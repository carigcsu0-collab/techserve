import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nc2r/services/api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Adapter implements HttpClientAdapter {
  bool offline = false;
  int status = 200;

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
    return ResponseBody.fromString(
      jsonEncode({
        'lessons': [
          {
            'id': 42,
            'title': 'Cached lesson',
            'description': 'Description',
            'media_url': 'https://example.test/video',
            'media_type': 'video',
            'order_index': 1,
            'is_unlocked': true,
            'is_completed': false,
          },
        ],
      }),
      status,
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
    'uses the same learner’s cached lessons only on connection failure',
    () async {
      final adapter = _Adapter();
      final api = ApiService(
        dio: Dio(BaseOptions(baseUrl: ApiService.baseUrl))
          ..httpClientAdapter = adapter,
      );
      api.setCurrentUser(1);
      expect((await api.fetchLessons()).single.id, 42);
      adapter.offline = true;
      expect((await api.fetchLessons()).single.id, 42);
      api.setCurrentUser(2);
      await expectLater(api.fetchLessons(), throwsA(isA<ApiException>()));
      api.setCurrentUser(1);
      adapter.offline = false;
      adapter.status = 401;
      await expectLater(
        api.fetchLessons(),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 401)),
      );
    },
  );
}
