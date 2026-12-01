import 'package:flutter/services.dart';

class BackgroundDownloadService {
  static const _channel = MethodChannel('techserve/download');

  Future<bool> start() async {
    final result = await _channel.invokeMethod<bool>('start');
    if (result == null) {
      throw StateError('Download service returned no status.');
    }
    return result;
  }

  Future<void> update(String text, int? percent) => _channel.invokeMethod(
    'update',
    {'text': text, 'progress': percent ?? -1},
  );

  Future<void> stop() => _channel.invokeMethod('stop');

  void setTimeoutHandler(void Function()? callback) {
    _channel.setMethodCallHandler(
      callback == null
          ? null
          : (call) async {
              if (call.method == 'timeout') callback();
            },
    );
  }
}
