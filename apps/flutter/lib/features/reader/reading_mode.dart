/// J2K's reading modes as iOS has them (`App/Reader/ReadingMode.swift`); raw values are its preference values, as
/// stored in a manga's viewer flags (low three bits).
library;

import '../../l10n/l10n.dart';

enum ReadingMode {
  leftToRight(1),
  rightToLeft(2),
  vertical(3),
  webtoon(4),

  /// The long strip with a fixed gap between pages ([continuousGap]).
  continuousVertical(5);

  const ReadingMode(this.code);
  final int code;

  /// The name shown in pickers, menus and the reader's controls.
  String label(L10n l10n) => switch (this) {
        leftToRight => l10n.readerModeLeftToRight,
        rightToLeft => l10n.readerModeRightToLeft,
        vertical => l10n.readerModeVertical,
        webtoon => l10n.readerModeLongStrip,
        continuousVertical => l10n.readerModeContinuousVertical,
      };

  /// The viewer flags' reading mode bits.
  static const mask = 7;

  /// The long strip family: pages one under the other.
  bool get isWebtoon => this == ReadingMode.webtoon || this == ReadingMode.continuousVertical;
  bool get isPaged => !isWebtoon;
  bool get isHorizontal => this == ReadingMode.leftToRight || this == ReadingMode.rightToLeft;

  /// The gap [continuousVertical] always uses, in logical pixels (iOS `ReaderViewControls`).
  static const continuousGap = 12.0;

  /// iOS's default when neither the manga nor the app chose one.
  static const fallback = ReadingMode.rightToLeft;

  static ReadingMode fromCode(int? code) =>
      ReadingMode.values.firstWhere((m) => m.code == code, orElse: () => fallback);

  /// A manga's own mode from its viewer flags, or null for "default" (0, or J2K's -1 for never set).
  static ReadingMode? fromViewerFlags(int viewerFlags) {
    if (viewerFlags <= 0) return null;
    final own = viewerFlags & mask;
    for (final mode in values) {
      if (mode.code == own) return mode;
    }
    return null;
  }

  /// iOS `ReadingMode.effective`: the manga's own mode, else the app default (`pref_default_reading_mode_key`).
  static ReadingMode effective({required int viewerFlags, required int defaultCode}) =>
      fromViewerFlags(viewerFlags) ?? fromCode(defaultCode == 0 ? fallback.code : defaultCode);
}
