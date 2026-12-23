import 'dart:async';

import 'package:flutter/services.dart';

enum SharedKind { audio, image }

class SharedInput {
  const SharedInput({this.path, this.kind, this.error});
  final String? path;
  final SharedKind? kind;
  final String? error;

  factory SharedInput.fromMap(Map<Object?, Object?> map) {
    final error = map['error'] as String?;
    final path = map['path'] as String?;
    final kind = switch (map['kind']) {
      'audio' => SharedKind.audio,
      'image' => SharedKind.image,
      _ => null,
    };
    if (error == null && (path == null || kind == null)) {
      return const SharedInput(error: 'This shared file is not supported.');
    }
    return SharedInput(path: path, kind: kind, error: error);
  }
}

class ShareInbox {
  ShareInbox({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('artisan_quote/shared_input');
  final MethodChannel _channel;
  final _events = StreamController<SharedInput>.broadcast();
  final _seen = <String>{};
  Stream<SharedInput> get events => _events.stream;

  void _receive(Object? value) {
    if (value is! Map) return;
    final input = SharedInput.fromMap(value.cast<Object?, Object?>());
    if (input.path != null && !_seen.add(input.path!)) return;
    if (!_events.isClosed) _events.add(input);
  }

  Future<void> start() async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'sharedFile') _receive(call.arguments);
    });
    try {
      _receive(await _channel.invokeMethod<Object?>('getInitialSharedFile'));
    } on MissingPluginException {
      // Widget tests and non-Android targets do not provide this channel.
    } on PlatformException {
      _receive({'error': 'Could not open the shared file.'});
    }
  }

  Future<void> dispose() async {
    _channel.setMethodCallHandler(null);
    await _events.close();
  }
}
