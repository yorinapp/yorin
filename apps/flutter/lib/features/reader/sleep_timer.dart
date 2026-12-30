/// The reader's sleep timer (iOS `SleepTimerState`): stops auto-scroll and asks "Still reading?" after a time, or
/// at the end of the chapter.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';

class SleepTimerState {
  const SleepTimerState({this.minutes = 0, this.deadline, this.fired = false});

  static const choices = [0, 15, 30, 45, 60];

  /// "After this chapter".
  static const chapterEnd = -1;

  final int minutes;
  final DateTime? deadline;
  final bool fired;

  bool get isOn => minutes != 0;
  bool get untilChapterEnd => minutes == chapterEnd;

  SleepTimerState setMinutes(int minutes, DateTime now) {
    final clean = minutes == chapterEnd ? minutes : (minutes < 0 ? 0 : minutes);
    return SleepTimerState(
      minutes: clean,
      deadline: clean > 0 ? now.add(Duration(minutes: clean)) : null,
    );
  }

  Duration? remaining(DateTime now) {
    final d = deadline;
    if (d == null) return null;
    final left = d.difference(now);
    return left.isNegative ? Duration.zero : left;
  }

  bool isDue(DateTime now) => !fired && deadline != null && !now.isBefore(deadline!);

  /// The state after the deadline passed, or null when it is not due.
  SleepTimerState? fire(DateTime now) => isDue(now) ? SleepTimerState(minutes: minutes, fired: true) : null;

  SleepTimerState? fireAtChapterEnd() => untilChapterEnd && !fired ? SleepTimerState(minutes: minutes, fired: true) : null;

  /// "Keep reading": the same time again from now (nothing for "after this chapter").
  SleepTimerState resume(DateTime now) => setMinutes(untilChapterEnd ? 0 : minutes, now);

  static String title(L10n l10n, int minutes) => minutes == chapterEnd
      ? l10n.readerSleepAfterChapter
      : minutes > 0
          ? l10n.readerSleepMinutes(minutes)
          : l10n.commonOff;

  String status(DateTime now, {L10n? l10n}) {
    final s = l10n ?? currentL10n();
    if (untilChapterEnd && !fired) return s.readerSleepStopsAfterChapter;
    final left = remaining(now);
    if (left == null) return title(s, minutes);
    if (left < const Duration(minutes: 1)) return s.readerSleepLessThanMinute;
    return s.readerSleepMinutesLeft((left.inSeconds / 60).ceil());
  }
}

class SleepTimerNotifier extends Notifier<SleepTimerState> {
  DateTime Function() clock = DateTime.now;

  @override
  SleepTimerState build() => const SleepTimerState();

  void set(int minutes) => state = state.setMinutes(minutes, clock());

  /// True when the timer just fired.
  bool fireIfDue() {
    final next = state.fire(clock());
    if (next == null) return false;
    state = next;
    return true;
  }

  bool fireAtChapterEnd() {
    final next = state.fireAtChapterEnd();
    if (next == null) return false;
    state = next;
    return true;
  }

  void resume() => state = state.resume(clock());
  void turnOff() => state = const SleepTimerState();
}

final sleepTimerProvider = NotifierProvider.autoDispose<SleepTimerNotifier, SleepTimerState>(SleepTimerNotifier.new);
