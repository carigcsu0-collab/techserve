import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nc2r/services/activity_queue.dart';
import 'package:nc2r/services/api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ActivityAdapter implements HttpClientAdapter {
  bool offline = true;
  bool loseReply = false;
  final batches = <List<Map<String, dynamic>>>[];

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
    final body = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    batches.add((body['events'] as List).cast<Map<String, dynamic>>());
    if (loseReply) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'response lost',
      );
    }
    return ResponseBody.fromString(
      '{"message":"Activity recorded."}',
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
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('offline activity survives restart and stays with its user', () async {
    final adapter = _ActivityAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final first = ApiService(dio: dio);
    first.setToken('token');
    first.setCurrentUser(1);
    final started = DateTime.now().toUtc();
    await first.recordActivity('Lesson #5', screen: true);
    expect(first.activitySyncError.value, contains('saved on this device'));

    adapter.offline = false;
    final restarted = ApiService(dio: dio);
    restarted.setToken('token');
    restarted.setCurrentUser(2);
    await restarted.syncActivity();
    expect(adapter.batches, isEmpty);

    restarted.setCurrentUser(1);
    await restarted.syncActivity();
    expect(adapter.batches, hasLength(1));
    final event = adapter.batches.single.single;
    expect(event['kind'], 'screen');
    expect(event['description'], 'Lesson #5');
    expect(
      DateTime.parse(event['occurred_at'] as String).isBefore(started),
      isFalse,
    );
    expect(restarted.activitySyncError.value, isNull);
    await restarted.syncActivity();
    expect(adapter.batches, hasLength(1));
  });

  test(
    'lost replies retry the same event id and large queues are batched',
    () async {
      final adapter = _ActivityAdapter()
        ..offline = false
        ..loseReply = true;
      final api = ApiService(dio: Dio()..httpClientAdapter = adapter);
      api.setToken('token');
      api.setCurrentUser(1);
      await api.recordActivity('Home', screen: true);
      expect(api.activitySyncError.value, isNotNull);
      adapter.loseReply = false;
      await api.syncActivity();
      expect(adapter.batches[0].single['id'], adapter.batches[1].single['id']);

      final queue = ActivityQueue(ApiService.baseUrl);
      for (var i = 0; i < 101; i++) {
        await queue.add(1, 'screen', 'Home');
      }
      adapter.batches.clear();
      await api.syncActivity();
      expect(adapter.batches.map((batch) => batch.length), [100, 1]);
    },
  );
}
