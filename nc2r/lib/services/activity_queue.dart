import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

class ActivityQueue {
  ActivityQueue(String server)
    : _server = base64Url.encode(utf8.encode(server));

  final String _server;
  final _random = Random.secure();
  Future<void> _tail = Future.value();

  String _key(int userId) => 'activity_queue_${_server}_$userId';

  Future<T> _locked<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> add(int userId, String kind, String description) {
    final occurredAt = DateTime.now().toUtc().toIso8601String();
    return _locked(() async {
      final prefs = await SharedPreferences.getInstance();
      final events = prefs.getStringList(_key(userId)) ?? <String>[];
      final id = List.generate(
        16,
        (_) => _random.nextInt(256),
      ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
      events.add(
        jsonEncode({
          'id': id,
          'kind': kind,
          'description': description,
          'occurred_at': occurredAt,
        }),
      );
      if (!await prefs.setStringList(_key(userId), events)) {
        throw StateError('Could not save activity on this device.');
      }
    });
  }

  Future<List<Map<String, dynamic>>> pending(int userId) => _locked(() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_key(userId)) ?? <String>[])
        .take(100)
        .map((event) => jsonDecode(event) as Map<String, dynamic>)
        .toList();
  });

  Future<void> acknowledge(int userId, Set<String> ids) => _locked(() async {
    final prefs = await SharedPreferences.getInstance();
    final remaining = (prefs.getStringList(_key(userId)) ?? <String>[])
        .where(
          (event) =>
              !ids.contains((jsonDecode(event) as Map<String, dynamic>)['id']),
        )
        .toList();
    if (!await prefs.setStringList(_key(userId), remaining)) {
      throw StateError('Could not acknowledge synced activity.');
    }
  });
}
