/// The rules of chapter downloading apart from files and network, for tests (ports of `AutoDownloads.swift`,
/// `QueueDownloads.swift`, `RollingDownloads.swift`, `DownloadCleanup.swift` and `DownloadedLibrary.match`).
library;

import '../../l10n/l10n.dart';
import '../db/records.dart';

/// "1.2 MB" with the byte units iOS's `formattedSize` shows (1000-based, as `ByteCountFormatter` file style).
String formattedSize(int bytes) {
  if (bytes <= 0) return currentL10n().coreSizeZero;
  const units = ['bytes', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  if (unit == 0) return currentL10n().coreSizeBytes(bytes);
  final digits = value >= 100 || unit == 1 ? 0 : (value >= 10 ? 1 : 2);
  var text = value.toStringAsFixed(digits);
  if (text.contains('.')) text = text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return '$text ${units[unit]}';
}

/// Chapters in reading order (oldest first): J2K's `sourceOrder` runs newest first.
List<ChapterRecord> readingOrder(Iterable<ChapterRecord> chapters) =>
    chapters.toList()..sort((a, b) => b.sourceOrder.compareTo(a.sourceOrder));

/// Download ahead while reading: the next unread chapters after the one being read.
abstract final class DownloadAheadLogic {
  /// The next [count] unread chapters after [current] in reading order, less those already downloaded or queued.
  /// [chaptersOldestFirst] is in reading order; chapters the reader cannot place are ignored.
  static List<ChapterRecord> selection({
    required ChapterRecord current,
    required List<ChapterRecord> chaptersOldestFirst,
    required int count,
    required bool Function(ChapterRecord) isDownloaded,
  }) {
    if (count <= 0) return const [];
    final index = chaptersOldestFirst.indexWhere((c) => c.id == current.id);
    if (index < 0) return const [];
    return [
      for (final c in chaptersOldestFirst.skip(index + 1).where((c) => !c.read).take(count))
        if (!isDownloaded(c)) c,
    ];
  }
}

/// J2K's `shouldDownloadNewChapters`: which library manga get their new chapters downloaded.
abstract final class AutoDownloadNew {
  /// [categories] are the manga's category ids (none means the default category, 0).
  static bool shouldDownload({
    required bool favorite,
    required List<int> categories,
    required Set<String> included,
    required Set<String> excluded,
  }) {
    if (!favorite) return false;
    final ids = (categories.isEmpty ? const [0] : categories).map((c) => '$c').toSet();
    if (ids.intersection(excluded).isNotEmpty) return false;
    return included.isEmpty || ids.intersection(included).isNotEmpty;
  }
}

/// "Download ahead for Up next queue": which chapters of a queued series to download.
abstract final class QueueDownloadLogic {
  /// The first [count] unread chapters from the series' next chapter on, in reading order, less those already
  /// downloaded or queued. Read chapters are never picked, so "delete N days after reading" never deletes something
  /// this would download again. [chapters] may be in any order.
  static List<ChapterRecord> selection(
    List<ChapterRecord> chapters, {
    required int count,
    required bool Function(ChapterRecord) isDownloaded,
  }) {
    if (count <= 0) return const [];
    final reading = readingOrder(chapters);
    final start = reading.indexWhere((c) => !c.read);
    if (start < 0) return const [];
    return [
      for (final c in reading.skip(start).where((c) => !c.read).take(count))
        if (!isDownloaded(c)) c,
    ];
  }

  /// Whether the conditions allow a run now.
  static bool allowed({required bool enabled, required bool onlyWhileCharging, required bool charging}) =>
      enabled && (!onlyWhileCharging || charging);
}

/// "Keep N ahead, delete M behind": download ahead while reading and delete after reading as one setting.
class RollingDownloads {
  const RollingDownloads({required this.ahead, required this.behind});

  /// Unread chapters kept downloaded ahead (1 to 3).
  final int ahead;

  /// Which finished chapter goes: 1 is the chapter just finished, 2 the one before it (1 to 5).
  final int behind;

  static const aheadRange = (min: 1, max: 3);
  static const behindRange = (min: 1, max: 5);
  static const standard = RollingDownloads(ahead: 2, behind: 1);
  static const offDownloadAhead = 0;
  static const offRemoveAfterReadSlots = -1;

  /// The two settings as rolling downloads, or null when either is off.
  static RollingDownloads? current({required int downloadAhead, required int removeAfterReadSlots}) {
    if (downloadAhead <= 0 || removeAfterReadSlots < 0) return null;
    return RollingDownloads(
      ahead: downloadAhead.clamp(aheadRange.min, aheadRange.max),
      behind: (removeAfterReadSlots + 1).clamp(behindRange.min, behindRange.max),
    );
  }

  /// What turning rolling downloads on sets: whichever half is already on keeps its value, the other takes the
  /// standard one.
  static RollingDownloads enabling({required int downloadAhead, required int removeAfterReadSlots}) => RollingDownloads(
    ahead: downloadAhead > 0 ? downloadAhead.clamp(aheadRange.min, aheadRange.max) : standard.ahead,
    behind: removeAfterReadSlots >= 0 ? (removeAfterReadSlots + 1).clamp(behindRange.min, behindRange.max) : standard.behind,
  );

  int get downloadAhead => ahead;
  int get removeAfterReadSlots => behind - 1;
  String get summary => currentL10n().coreRollingSummary(ahead, behind);

  RollingDownloads copyWith({int? ahead, int? behind}) => RollingDownloads(ahead: ahead ?? this.ahead, behind: behind ?? this.behind);

  static String behindText(int behind) => currentL10n().coreRollingBehind(behind);

  @override
  bool operator ==(Object other) => other is RollingDownloads && other.ahead == ahead && other.behind == behind;

  @override
  int get hashCode => Object.hash(ahead, behind);
}

/// "Delete after reading": which downloaded chapter to delete when the reader moves on.
abstract final class DeleteAfterReadLogic {
  /// Android "Excluded categories": whether a title in [titleCategories] (category names, the default category as the
  /// empty name; an empty list means the default one) is in one of the [excluded] ones.
  static bool inExcludedCategory(Set<String> excluded, Iterable<String> titleCategories) {
    if (excluded.isEmpty) return false;
    final mine = titleCategories.isEmpty ? const [''] : titleCategories;
    return mine.any(excluded.contains);
  }

  /// What "Delete after reading" may delete of [chapters]: in an excluded category the read ones stay (native
  /// `DownloadManager.getChaptersToDelete`).
  static List<ChapterRecord> deletable(List<ChapterRecord> chapters, {required bool excludedCategory}) =>
      excludedCategory ? [for (final c in chapters) if (!c.read) c] : chapters;

  /// [slots] is the setting (-1 off, 0 the chapter just read, 1 the one before it, and so on). [chaptersOldestFirst]
  /// is in reading order. Returns the chapter to delete, or null (off, not found, bookmarked).
  static ChapterRecord? target({
    required ChapterRecord finished,
    required List<ChapterRecord> chaptersOldestFirst,
    required int slots,
    bool keepBookmarked = true,
  }) {
    if (slots < 0) return null;
    final index = chaptersOldestFirst.indexWhere((c) => c.id == finished.id);
    final at = index - slots;
    if (index < 0 || at < 0) return null;
    final chapter = chaptersOldestFirst[at];
    if (keepBookmarked && chapter.bookmark) return null;
    return chapter;
  }
}

/// A downloaded chapter the cleanup may delete.
class CleanupCandidate {
  const CleanupCandidate({required this.chapterId, required this.read, required this.bookmarked, this.lastRead});

  final int chapterId;
  final bool read;
  final bool bookmarked;

  /// When it was last read (ms); null when it never was (marked read by hand, say).
  final int? lastRead;
}

/// "Delete downloaded chapters N days after reading".
abstract final class DownloadCleanupLogic {
  static const day = 86400000;

  /// The shortest gap between two runs.
  static const interval = Duration(hours: 6);

  /// Read chapters last read at least [days] ago; bookmarked ones stay when [keepBookmarked]. Chapters without a
  /// read time are kept: there is nothing to count from.
  static Set<int> expired(List<CleanupCandidate> candidates, {required int days, required bool keepBookmarked, required int now}) {
    if (days <= 0) return const {};
    final cutoff = now - days * day;
    return {
      for (final c in candidates)
        if (c.read && c.lastRead != null && c.lastRead! <= cutoff && !(keepBookmarked && c.bookmarked)) c.chapterId,
    };
  }

  static bool due(double lastRunSeconds, DateTime now) => now.millisecondsSinceEpoch / 1000 - lastRunSeconds >= interval.inSeconds;
}
