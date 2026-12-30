/// The app's haptics as iOS `Haptics` (Common/Haptics.swift): a small vocabulary of events, and the Haptics setting
/// (Settings › General, `haptics_enabled`) that silences the whole app.
///
/// The setting reaches every haptic, including the direct `HapticFeedback` calls: [YorinBinding]'s messenger drops
/// the engine's `HapticFeedback.vibrate` messages while [Haptics.enabled] is false.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// `HapticEvent`: the same kind of action always feels the same.
enum HapticEvent {
  /// A value stepped: slider ticks, picking a page, collapsing a category.
  selection,

  /// A small state change on one item: read, unread, bookmark.
  toggle,

  /// A gesture took hold: pull to refresh starting, a long press.
  press,

  /// Something finished well: added to the library, a chapter finished, a download done.
  success,

  /// Something worth a second look, but not a failure.
  warning,

  /// Something failed: a tracker could not be updated.
  failure,
}

abstract final class Haptics {
  /// The Haptics setting; kept in step with the settings store by bootstrap.
  static bool enabled = true;

  /// Plays [event] when the setting allows (`Haptics.play`), with UIKit's generators: selection, light and medium
  /// impact, and the success, warning and error notifications.
  static void play(HapticEvent event) {
    if (!enabled) return;
    unawaited(switch (event) {
      HapticEvent.selection => HapticFeedback.selectionClick(),
      HapticEvent.toggle => HapticFeedback.lightImpact(),
      HapticEvent.press => HapticFeedback.mediumImpact(),
      HapticEvent.success => HapticFeedback.successNotification(),
      HapticEvent.warning => HapticFeedback.warningNotification(),
      HapticEvent.failure => HapticFeedback.errorNotification(),
    });
  }

  /// `Haptics.event(forSyncFailures:)`: success, or failure if any tracker could not be updated.
  static HapticEvent eventForSyncFailures(int failures) => failures > 0 ? HapticEvent.failure : HapticEvent.success;

  /// Whether a platform message on [channel] is a haptic the setting silences.
  @visibleForTesting
  static bool silences(String channel, ByteData? message) {
    if (enabled || channel != SystemChannels.platform.name || message == null) return false;
    try {
      return const JSONMethodCodec().decodeMethodCall(message).method == 'HapticFeedback.vibrate';
    } catch (_) {
      return false;
    }
  }
}

/// The app's binding: Flutter's, with a messenger that applies the Haptics setting to every haptic.
class YorinBinding extends WidgetsFlutterBinding {
  static bool _created = false;

  /// Call first in `main`, before anything else creates Flutter's own binding.
  static WidgetsBinding ensureInitialized() {
    if (!_created) {
      _created = true;
      YorinBinding();
    }
    return WidgetsBinding.instance;
  }

  @override
  BinaryMessenger createBinaryMessenger() => HapticsGateMessenger(super.createBinaryMessenger());
}

/// Passes every message on, less the haptics while the setting is off (answered as done, so callers see no error).
class HapticsGateMessenger extends BinaryMessenger {
  const HapticsGateMessenger(this._inner);

  final BinaryMessenger _inner;

  @override
  Future<void> handlePlatformMessage(String channel, ByteData? data, PlatformMessageResponseCallback? callback) =>
      // Only for the deprecated path some plugins still use.
      // ignore: deprecated_member_use
      _inner.handlePlatformMessage(channel, data, callback);

  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    if (Haptics.silences(channel, message)) return Future.value(const JSONMethodCodec().encodeSuccessEnvelope(null));
    return _inner.send(channel, message);
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) => _inner.setMessageHandler(channel, handler);
}
