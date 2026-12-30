/// Video downloads on iOS background `URLSession`s (port of `MediaDownloadEngine.swift`, the Swift side is
/// `ios/Runner/BackgroundDownloadChannel.swift`, channel `app.yorin/bg_download`): a download keeps going while the app
/// is suspended and the system relaunches the app when it finishes. Native moves each finished file into the item's
/// folder itself; this class asks for the events that came in while Dart was away and passes live ones on.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'media_download_engine.dart';
import 'media_download_models.dart';

class BackgroundMediaDownloadEngine implements MediaDownloadEngine {
  BackgroundMediaDownloadEngine({required this.root, MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('app.yorin/bg_download') {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'event') _emit((call.arguments as Map).cast<String, Object?>());
    });
    _ready = _handshake();
  }

  @override
  final Directory root;
  final MethodChannel _channel;
  final _events = StreamController<MediaDownloadEvent>.broadcast();
  late final Future<void> _ready;

  @override
  Stream<MediaDownloadEvent> get events => _events.stream;

  @override
  Directory folder(String itemId) => Directory(p.join(root.path, itemId));

  Future<void> _handshake() async {
    try {
      await root.create(recursive: true);
      final pending = await _channel.invokeListMethod<Object?>('ready', {'root': root.path}) ?? const [];
      for (final event in pending) {
        _emit((event as Map).cast<String, Object?>());
      }
    } on MissingPluginException {
      // No native side (tests): events come from the test.
    }
  }

  /// Native's events as the center knows them. Public for tests.
  void emitNative(Map<String, Object?> event) => _emit(event);

  void _emit(Map<String, Object?> e) {
    final item = e['item'] as String? ?? '';
    final path = e['path'] as String? ?? '';
    switch (e['type']) {
      case 'finished':
        _events.add(MediaFileFinished(item, path, (e['bytes'] as num?)?.toInt() ?? 0));
      case 'failed':
        _events.add(MediaFileFailed(item, path, e['message'] as String? ?? '', (e['attempts'] as num?)?.toInt() ?? 1));
      case 'progress':
        _events.add(MediaFileProgress(item, path, (e['written'] as num?)?.toInt() ?? 0, (e['expected'] as num?)?.toInt() ?? 0));
    }
  }

  @override
  void start(MediaDownloadItem item, {required bool wifiOnly}) {
    unawaited(() async {
      await _ready;
      try {
        await _channel.invokeMethod<void>('start', {
          'item': item.id,
          'wifiOnly': wifiOnly,
          'headers': item.headers,
          'resources': [
            for (final r in item.resources)
              if (!item.done.contains(r.path)) {'path': r.path, 'url': r.url},
          ],
        });
      } on PlatformException catch (error) {
        _events.add(MediaFileFailed(item.id, '', error.message ?? '', 99));
      }
    }());
  }

  @override
  void stop(String itemId, {bool keepResumeData = true}) {
    unawaited(() async {
      await _ready;
      try {
        await _channel.invokeMethod<void>('stop', {'item': itemId, 'keepResumeData': keepResumeData});
      } on PlatformException {
        // Nothing running.
      }
    }());
  }

  @override
  Future<void> remove(String itemId) async {
    stop(itemId, keepResumeData: false);
    final directory = folder(itemId);
    try {
      if (await directory.exists()) await directory.delete(recursive: true);
    } on FileSystemException {
      // Still open: removed on the next start.
    }
  }

  @override
  void dispose() {
    _events.close();
  }
}
