import 'dart:async';

import 'package:flutter/foundation.dart';

/// Whether the controls show, with iOS's auto-hide (`PlayerModel.scheduleHide`): hidden 4 s after the last touch,
/// but not while paused or scrubbing.
class PlayerChrome extends ChangeNotifier {
  PlayerChrome({this.hideAfter = const Duration(seconds: 4), required this.isPlaying});

  final Duration hideAfter;

  /// Read when the countdown ends.
  final bool Function() isPlaying;

  bool _visible = true;
  bool _scrubbing = false;
  bool _disposed = false;
  Timer? _hideTimer;

  bool get visible => _visible;
  bool get scrubbing => _scrubbing;

  void toggle() => _visible ? hide() : show();

  void show() {
    _set(true);
    scheduleHide();
  }

  void hide() {
    _hideTimer?.cancel();
    _set(false);
  }

  set scrubbing(bool value) {
    if (_scrubbing == value) return;
    _scrubbing = value;
    if (value) {
      _hideTimer?.cancel();
    } else {
      scheduleHide();
    }
  }

  /// Restarts the countdown; it hides only if playback is running and no scrub is under way when it ends.
  void scheduleHide() {
    _hideTimer?.cancel();
    // The stream can finish opening after the screen closed; a timer then would notify a disposed notifier.
    if (_disposed) return;
    _hideTimer = Timer(hideAfter, () {
      if (isPlaying() && !_scrubbing) _set(false);
    });
  }

  void _set(bool value) {
    if (_disposed || _visible == value) return;
    _visible = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _hideTimer?.cancel();
    super.dispose();
  }
}
