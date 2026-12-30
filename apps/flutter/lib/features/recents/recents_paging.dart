/// J2K's endless Recents (`RecentsPresenter`'s paging), ported from iOS `RecentsPaging.swift`: history and updates
/// load a page at a time as the list's end appears. Raw rows accumulate and `RecentsLogic` groups them again, so a
/// manga's day (or week, or series) split across two pages becomes one row.
library;

import '../../data/db/records.dart';
import '../../data/db/repositories/history_repository.dart';
import 'recents_logic.dart';

abstract final class RecentsPaging {
  /// Rows per extra page.
  static const pageSize = 100;

  /// Rows of the first load: enough for the grouped view's blocks without paging.
  static const firstPage = 300;

  /// Which lists the view type pages: history and updates show their own; the all view (and a search in the grouped
  /// one, which shows the same list) needs both. The grouped view's blocks are fixed-size and come from the first
  /// page.
  static ({bool history, bool updates}) pagedStreams(RecentsViewType type, String query) => switch (type) {
        RecentsViewType.history => (history: true, updates: false),
        RecentsViewType.updates => (history: false, updates: true),
        RecentsViewType.all => (history: true, updates: true),
        RecentsViewType.grouped => query.isEmpty ? (history: false, updates: false) : (history: true, updates: true),
      };

  /// The oldest time down to which every paged list is fully loaded, for views mixing them (all): a row older than
  /// this might still be outranked by one on a page not loaded yet, so it waits. 0 when nothing is left to load.
  static Millis completeAfter(PagedRows<HistoryEntry> history, PagedRows<UpdateEntry> updates) {
    final frontiers = [
      if (history.hasMore && history.entries.isNotEmpty) history.entries.last.history.lastRead,
      if (updates.hasMore && updates.entries.isNotEmpty) updates.entries.last.chapter.dateFetch,
    ];
    return frontiers.isEmpty ? 0 : frontiers.reduce((a, b) => a > b ? a : b);
  }

  /// Which list to extend next for a mixed view: the one whose frontier is newest, as it is what holds the others
  /// back.
  static ({bool history, bool updates}) nextStream(
    PagedRows<HistoryEntry> history,
    PagedRows<UpdateEntry> updates,
    RecentsViewType type,
    String query,
  ) {
    final paged = pagedStreams(type, query);
    final wantsHistory = paged.history && history.hasMore;
    final wantsUpdates = paged.updates && updates.hasMore;
    if (!wantsHistory || !wantsUpdates) return (history: wantsHistory, updates: wantsUpdates);
    const max = 0x7FFFFFFFFFFFFFFF;
    final historyFrontier = history.entries.isEmpty ? max : history.entries.last.history.lastRead;
    final updatesFrontier = updates.entries.isEmpty ? max : updates.entries.last.chapter.dateFetch;
    return historyFrontier >= updatesFrontier ? (history: true, updates: false) : (history: false, updates: true);
  }
}

/// One paged list (history or updates): the rows loaded so far, and whether more exist.
class PagedRows<T> {
  const PagedRows({this.entries = const [], this.hasMore = false});

  final List<T> entries;
  final bool hasMore;

  /// Takes a full reload of [limit] rows from the start.
  PagedRows<T> replacedWith(List<T> page, int limit) => PagedRows(entries: page, hasMore: page.length >= limit);

  /// Adds the page after the loaded rows. Rows already there (offsets shift when rows are added at the top
  /// meanwhile) are not added twice; [idOf] says which are the same.
  PagedRows<T> appended(List<T> page, int limit, int Function(T) idOf) {
    final known = {for (final e in entries) idOf(e)};
    return PagedRows(
      entries: [...entries, for (final e in page) if (!known.contains(idOf(e))) e],
      hasMore: page.length >= limit,
    );
  }

  PagedRows<T> withNoMore() => PagedRows(entries: entries, hasMore: false);

  /// How many rows a reload asks for: everything loaded so far, so pulling to refresh or marking a chapter read
  /// keeps the list as deep as it was.
  int get reloadLimit => entries.length > RecentsPaging.firstPage ? entries.length : RecentsPaging.firstPage;
}
