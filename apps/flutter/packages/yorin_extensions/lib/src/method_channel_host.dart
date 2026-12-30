import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/services.dart';

import 'extension_host.dart';

/// [ExtensionHost] over the platform channels `yorin/extensions` (method `call`, arguments `{method, json}`,
/// answering the host's JSON string) and `yorin/extensions/events` (JSON strings).
class MethodChannelExtensionHost implements ExtensionHost {
  const MethodChannelExtensionHost({
    this.channel = const MethodChannel('yorin/extensions'),
    this.eventChannel = const EventChannel('yorin/extensions/events'),
  });

  final MethodChannel channel;
  final EventChannel eventChannel;

  @override
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args) async {
    final String? answer;
    try {
      answer = await channel.invokeMethod<String>('call', {'method': method, 'json': jsonEncode(args)});
    } on MissingPluginException {
      throw const ExtensionHostException('missingPlugin', 'Mihon extensions are not available on this platform');
    } on PlatformException catch (e) {
      throw ExtensionHostException(e.code, e.message ?? e.code);
    }
    // A page image comes back as base64 inside the JSON: megabytes that took tens of milliseconds to parse on the
    // UI thread, in the middle of a page turn. A big answer is parsed on a background isolate.
    if (answer != null && answer.length > bigAnswer) {
      return Isolate.run(() => decodeAnswer(answer), debugName: 'extension-answer');
    }
    return decodeAnswer(answer);
  }

  /// Answers longer than this (characters) are parsed off the UI thread.
  static const bigAnswer = 64 * 1024;

  /// One native listener per events channel: each `receiveBroadcastStream` would replace the last one's sink.
  static final _shared = <String, Stream<HostEvent>>{};

  @override
  Stream<HostEvent> events() => _shared.putIfAbsent(
        eventChannel.name,
        () => _receive(eventChannel)
            .map((event) {
              final decoded = jsonDecode(event as String);
              return HostEvent.fromJson((decoded as Map).cast<String, Object?>());
            })
            .asBroadcastStream(),
      );

  /// [EventChannel.receiveBroadcastStream], except that a build without the plugin (desktop, tests) ends the stream
  /// quietly: the framework's version reports the `MissingPluginException` from its `listen` call as a Flutter error.
  static Stream<Object?> _receive(EventChannel events) {
    final messenger = events.binaryMessenger;
    final methods = MethodChannel(events.name, events.codec, messenger);
    late final StreamController<Object?> controller;
    controller = StreamController<Object?>.broadcast(
      onListen: () async {
        messenger.setMessageHandler(events.name, (reply) async {
          if (reply == null) {
            await controller.close();
          } else {
            try {
              controller.add(events.codec.decodeEnvelope(reply));
            } on PlatformException catch (e) {
              controller.addError(e);
            }
          }
          return null;
        });
        try {
          await methods.invokeMethod<void>('listen');
        } on MissingPluginException {
          messenger.setMessageHandler(events.name, null);
          await controller.close();
        } catch (e, stack) {
          controller.addError(e, stack);
        }
      },
      onCancel: () async {
        messenger.setMessageHandler(events.name, null);
        try {
          await methods.invokeMethod<void>('cancel');
        } catch (_) {
          // Nothing is listening natively.
        }
      },
    );
    return controller.stream;
  }

  /// Splits a host answer into `{'result': ...}` or the thrown [ExtensionHostException].
  static Map<String, Object?> decodeAnswer(String? answer) {
    final decoded = answer == null ? null : jsonDecode(answer);
    if (decoded is! Map) throw const ExtensionHostException('failed', 'The extension host gave no answer');
    final object = decoded.cast<String, Object?>();
    final error = object['error'];
    if (error is Map) {
      throw ExtensionHostException(
        (error['code'] as String?) ?? 'failed',
        (error['message'] as String?) ?? 'The extension failed',
        details: error['details'] is Map ? (error['details'] as Map).cast<String, Object?>() : null,
      );
    }
    return {'result': object['result']};
  }
}
