import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Android's `CrashActivity` log: uncaught Flutter and platform errors are appended to `crash.log` in the app's
/// support folder, and Settings > Advanced > Debug info shows and shares it.
abstract final class CrashLog {
  static File? _file;

  static Future<File> _open() async =>
      _file ??= File('${(await getApplicationSupportDirectory()).path}/crash.log');

  /// Hooks the global error handlers; the previous handlers still run.
  static void install() {
    final previousFlutter = FlutterError.onError;
    FlutterError.onError = (details) {
      unawaited(record('${details.exceptionAsString()}\n${details.stack ?? ''}'));
      previousFlutter?.call(details);
    };
    final previousPlatform = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(record('$error\n$stack'));
      return previousPlatform?.call(error, stack) ?? false;
    };
  }

  static Future<void> record(String text) async {
    try {
      final file = await _open();
      final stamp = DateTime.now().toIso8601String();
      // Keep the file small: the newest 200 kB.
      if (await file.exists() && await file.length() > 200 * 1024) {
        final old = await file.readAsString();
        await file.writeAsString(old.substring(old.length ~/ 2));
      }
      await file.writeAsString('[$stamp]\n$text\n\n', mode: FileMode.append);
    } catch (_) {}
  }

  static Future<String> read() async {
    try {
      final file = await _open();
      return await file.exists() ? await file.readAsString() : '';
    } catch (_) {
      return '';
    }
  }

  static Future<void> clear() async {
    try {
      final file = await _open();
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
