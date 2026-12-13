import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nc2r/services/api_service.dart';

class _UsersAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  bool repeatPage = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final page = int.parse(options.uri.queryParameters['page']!);
    return ResponseBody.fromString(
      jsonEncode({
        'users': [
          {
            'id': page,
            'name': 'User $page',
            'email': 'user$page@example.test',
            'role': 'user',
          },
        ],
        'next_page': repeatPage ? page : (page == 1 ? 2 : null),
      }),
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
  test(
    'loads all matching user pages and rejects invalid pagination',
    () async {
      final adapter = _UsersAdapter();
      final api = ApiService(
        dio: Dio(BaseOptions(baseUrl: ApiService.baseUrl))
          ..httpClientAdapter = adapter,
      );
      final users = await api.fetchUsers(query: 'name & email');
      expect(users.map((user) => user.id), [1, 2]);
      expect(      adapter.requests.map((request) => request.uri.queryParameters['q']), [
        'name & email',
        'name & email',
      ]);
      adapter.repeatPage = true;
      await expectLater(api.fetchUsers(), throwsA(isA<ApiException>()));
    },
  );
}
