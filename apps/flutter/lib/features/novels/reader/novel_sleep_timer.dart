/// The read-aloud sleep timer (iOS `NovelSleepTimer`): stops the voice after some minutes, or when the chapter ends.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import '../../../l10n/l10n.dart';

/// A choice of the timer: some minutes, or the end of the chapter.
@immutable
class NovelSleepOption {
  const NovelSleepOption.minutes(int this.minutes);
  const NovelSleepOption.endOfChapter() : minutes = null;

  /// null for "End of chapter".
  final int? minutes;

  bool get endOfChapter => minutes == null;

  /// "10 minutes", "End of chapter".
  String get title => titleIn(currentL10n());

  String titleIn(L10n l10n) => minutes == null ? l10n.novelsSleepEndOfChapter : l10n.novelsSleepMinutes(minutes!);

  @override
  bool operator ==(Object other) => other is NovelSleepOption && other.minutes == minutes;

  @override
  int get hashCode => minutes.hashCode;
}

class NovelSleepTimer extends ChangeNotifier {
  static const choices = [
    NovelSleepOption.minutes(10),
    NovelSleepOption.minutes(20),
    NovelSleepOption.minutes(30),
    NovelSleepOption.minutes(60),
    NovelSleepOption.endOfChapter(),
  ];

  NovelSleepOption? _option;
  NovelSleepOption? get option => _option;

  /// Stops the voice: set by the reader.
  VoidCallback? onFire;
  Timer? _timer;
  bool _disposed = false;

  void set(NovelSleepOption? option) {
    _timer?.cancel();
    _timer = null;
    _option = option;
    final minutes = option?.minutes;
    if (minutes != null) _timer = Timer(Duration(minutes: minutes), _fire);
    _notify();
  }

  /// The chapter's last sentence was read: true when the timer says stop here.
  bool chapterFinished() {
    if (_option?.endOfChapter != true) return false;
    _fire();
    return true;
  }

  void _fire() {
    _timer?.cancel();
    _timer = null;
    _option = null;
    _notify();
    onFire?.call();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
