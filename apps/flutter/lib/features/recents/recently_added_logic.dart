/// "Recently added": titles added to the library in the last 30 days, newest first, at most 20, hidden when none
/// (iOS `MangaCore.RecentlyAdded`; the rule every app shares, docs/PARITY.md).
library;

import '../../data/db/records.dart' show Millis;

abstract final class RecentlyAdded {
  static const windowDays = 30;
  static const limit = 20;

  static const _day = 86400000;

  /// The oldest `date_added` (ms) still inside the window.
  static Millis since(Millis now) => now - windowDays * _day;

  /// The titles added inside the window, newest first, at most [limit]. A title with no add time (0) is never
  /// recent; equal times keep their given order.
  static List<T> select<T>(Iterable<T> items, {required Millis now, required Millis Function(T) dateAdded}) {
    final floor = since(now);
    final recent = [
      for (final (i, item) in items.indexed)
        if (dateAdded(item) > 0 && dateAdded(item) >= floor) (i, item),
    ]..sort((a, b) {
        final left = dateAdded(a.$2), right = dateAdded(b.$2);
        return left != right ? right.compareTo(left) : a.$1.compareTo(b.$1);
      });
    return [for (final e in recent.take(limit)) e.$2];
  }

  /// Whole calendar days between the day it was added and today: 0 = today.
  static int daysAgo({required Millis addedAt, required DateTime now}) {
    final added = DateTime.fromMillisecondsSinceEpoch(addedAt);
    final from = DateTime.utc(added.year, added.month, added.day);
    final to = DateTime.utc(now.year, now.month, now.day);
    final days = to.difference(from).inDays;
    return days < 0 ? 0 : days;
  }
}

/// The source of a row's cover.
enum RecentlyAddedKind { manga, media, novel }

/// One title in the row, whatever library it is from.
class RecentlyAddedEntry {
  const RecentlyAddedEntry({
    required this.id,
    required this.kind,
    required this.title,
    required this.addedAt,
    required this.coverUrl,
    required this.target,
  });

  /// `manga-3`, `media-7`, `novel-2`: unique across the libraries.
  final String id;
  final RecentlyAddedKind kind;
  final String title;
  final Millis addedAt;
  final String? coverUrl;

  /// The record behind it (a `MangaRecord`, `MediaRecord` or `NovelRecord`), for opening and for the cover.
  final Object target;

  int daysAgo(DateTime now) => RecentlyAdded.daysAgo(addedAt: addedAt, now: now);
}
