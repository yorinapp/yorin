/// The system text menu over the book reader's page (iOS `NovelReaderWKWebView.buildMenu`): "Highlight" and "Read
/// aloud from here" above Copy, Look Up, Translate, Share and Select All. The iOS runner adds the two items to the web
/// view's menu while the page is the reader (`NovelSelectionMenu` in `ios/Runner/AppDelegate.swift`) and calls back on
/// `app.yorin/novel_selection`; the reader then sends `hostSelection` so its own selection bar stays away. Elsewhere
/// the reader keeps its own bar (colours, note, copy, read aloud).
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract final class NovelSelectionMenu {
  static const channel = MethodChannel('app.yorin/novel_selection');

  /// The system menu carries the reader's items (the iOS runner adds them).
  static bool get available => !kIsWeb && Platform.isIOS;

  static VoidCallback? _highlight;
  static VoidCallback? _readAloud;

  /// The open reader's actions; [detach] with the same callbacks when it closes.
  static void attach({required VoidCallback highlight, required VoidCallback readAloud}) {
    _highlight = highlight;
    _readAloud = readAloud;
    if (!available) return;
    channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'highlight':
          _highlight?.call();
        case 'readAloud':
          _readAloud?.call();
      }
      return null;
    });
  }

  static void detach(VoidCallback highlight) {
    if (_highlight != highlight) return;
    _highlight = null;
    _readAloud = null;
  }
}
