/// The book and PDF readers' "Turn pages with volume keys" (Android `NovelReaderActivity.onKeyDown`/`onKeyUp`): volume
/// down turns forward, volume up back, only while the setting is on and no bar is open, and the key is consumed so the
/// system volume does not change (key up too). The page-turn itself is the screen's.
library;

import 'package:flutter/services.dart';

abstract final class NovelVolumeKeys {
  /// Whether [key] is one of the two volume keys.
  static bool isVolume(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.audioVolumeUp || key == LogicalKeyboardKey.audioVolumeDown;

  /// Handles [event] for a `HardwareKeyboard` handler: true when it is a volume key and [enabled] (it is consumed),
  /// calling [turn] on a press or repeat.
  static bool handle(KeyEvent event, {required bool enabled, required void Function({required bool forward}) turn}) {
    if (!enabled || !isVolume(event.logicalKey)) return false;
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      turn(forward: event.logicalKey == LogicalKeyboardKey.audioVolumeDown);
    }
    return true;
  }
}
