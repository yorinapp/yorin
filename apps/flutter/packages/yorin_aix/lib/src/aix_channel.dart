import 'dart:convert';

import 'package:flutter/services.dart';

/// The `yorin/aix` channel: method `call` with `{method, json}`, answered by a JSON string holding `{result}` or
/// `{error: {code, message}}`.
class AixChannel {
  const AixChannel({this.channel = const MethodChannel('yorin/aix')});

  final MethodChannel channel;

  /// The `result` of [method]; an `error` answer throws [AixHostException].
  Future<Object?> result(String method, [Map<String, Object?> args = const {}]) async {
    final String? answer;
    try {
      answer = await channel.invokeMethod<String>('call', {'method': method, 'json': jsonEncode(args)});
    } on MissingPluginException {
      throw const AixHostException('missingPlugin', 'Aidoku sources are not available on this platform');
    } on PlatformException catch (e) {
      throw AixHostException(e.code, e.message ?? e.code);
    }
    return decodeAnswer(answer);
  }

  /// [result] for a call that reports progress (an install's download): the host sends `progress` calls with
  /// `{id, fraction}` for the `progressId` added to [args], and [onProgress] gets each fraction (0 to 1).
  Future<Object?> resultWithProgress(
    String method,
    Map<String, Object?> args,
    void Function(double fraction) onProgress,
  ) async {
    final id = 'p${_nextProgressId++}';
    _listenForProgress(channel);
    _progressListeners[id] = onProgress;
    try {
      return await result(method, {...args, 'progressId': id});
    } finally {
      _progressListeners.remove(id);
    }
  }

  static var _nextProgressId = 0;
  static final _progressListeners = <String, void Function(double)>{};
  static final _listening = <String>{};

  static void _listenForProgress(MethodChannel channel) {
    if (!_listening.add(channel.name)) return;
    channel.setMethodCallHandler((call) async {
      if (call.method != 'progress') return null;
      final args = call.arguments;
      if (args is! Map) return null;
      final fraction = args['fraction'];
      if (fraction is num) _progressListeners[args['id']]?.call(fraction.toDouble().clamp(0.0, 1.0));
      return null;
    });
  }

  /// The `result` of a host answer, or the thrown [AixHostException].
  static Object? decodeAnswer(String? answer) {
    final decoded = answer == null ? null : jsonDecode(answer);
    if (decoded is! Map) throw const AixHostException('failed', 'The Aidoku host gave no answer');
    final error = decoded['error'];
    if (error is Map) {
      throw AixHostException(
        (error['code'] as String?) ?? 'failed',
        (error['message'] as String?) ?? 'The Aidoku source failed',
      );
    }
    return decoded['result'];
  }
}

/// An `error` answer: its code (`network`, `http`, `unknownSource`, `invalid`, `failed`, …) and message.
class AixHostException implements Exception {
  const AixHostException(this.code, this.message);

  final String code;
  final String message;

  bool get isUnsupported => code == 'unsupported' || code == 'missingPlugin';

  @override
  String toString() => message;
}
