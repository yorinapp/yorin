/// The rows behind the Recents tab (iOS `RecentsModel`). History and updates page in as the list's end appears
/// (J2K's endless Recents); a search runs in the database, so it finds rows not loaded yet.
library;

export '../../data/db/off_main_read.dart' show databaseFilePath, readOffMainIsolate;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/off_main_read.dart';
import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../data/db/repositories/chapter_repository.dart';
import '../../data/db/repositories/history_repository.dart';
import '../../data/db/yorin_database.dart';
import '../../data/tracking/tracking_manager.dart' show trackingManagerProvider;
import '../../design/haptics.dart';
import '../../sources/manga_source.dart';
import '../library/title_aliases.dart' show TitleAliases, TitleKind;
import 'reading_activity.dart';
import 'recents_hooks.dart';
import 'recents_logic.dart';
import 'recents_paging.dart';

/// The reading log behind the stats card: one row per history entry (iOS `readingLog`).
List<ReadingLogEntry> readingLog(YorinDatabase db, {Millis since = 1}) => db.read(
  (raw) => [
    for (final r in raw.select(
      '''
        SELECT history_last_read, COALESCE(history_time_read, 0) AS time_read FROM history
        WHERE history_last_read >= ? ORDER BY history_last_read DESC
      ''',
      [since],
    ))
      ReadingLogEntry(lastRead: (r['history_last_read'] as num).toInt(), timeRead: (r['time_read'] as num).toInt()),
  ],
);

/// One full load of Recents: the rows, their manga's chapters and the reading card, read together.
class RecentsFirstPage {
  const RecentsFirstPage({
    required this.history,
    required this.updates,
    required this.added,
    required this.chapters,
    required this.tracked,
    required this.activity,
  });

  final List<HistoryEntry> history;
  final List<UpdateEntry> updates;
  final List<MangaRecord> added;
  final Map<int, List<ChapterRecord>> chapters;
  final Set<int> tracked;
  final ReadingActivity activity;
}

/// The queries behind [RecentsNotifier.load] (top-level, so they can run on a background isolate).
RecentsFirstPage readRecentsFirstPage(YorinDatabase db, ({int historyLimit, int updatesLimit, String query}) a) {
  final history = HistoryRepository(db);
  final newHistory = history.historyUngrouped(limit: a.historyLimit, query: a.query);
  final newUpdates = history.recentUpdates(limit: a.updatesLimit, query: a.query);
  final newAdded = history.recentlyAdded(limit: 20, query: a.query);
  final mangaIds = {for (final e in newHistory) ?e.manga.id}.toList();
  return RecentsFirstPage(
    history: newHistory,
    updates: newUpdates,
    added: newAdded,
    chapters: ChapterRepository(db).chaptersOfMany(mangaIds),
    tracked: history.trackedMangaIds(),
    activity: ReadingActivity.from(readingLog(db)),
  );
}

/// The next page of history, with the chapters of manga not loaded yet.
(List<HistoryEntry>, Map<int, List<ChapterRecord>>) _readHistoryPage(
  YorinDatabase db,
  ({int limit, int offset, String query, Set<int> known}) a,
) {
  final page = HistoryRepository(db).historyUngrouped(limit: a.limit, offset: a.offset, query: a.query);
  final newIds = {for (final e in page) ?e.manga.id}.difference(a.known).toList();
  return (page, ChapterRepository(db).chaptersOfMany(newIds));
}

List<UpdateEntry> _readUpdatesPage(YorinDatabase db, ({int limit, int offset, String query}) a) =>
    HistoryRepository(db).recentUpdates(limit: a.limit, offset: a.offset, query: a.query);

class RecentsState {
  const RecentsState({
    this.history = const PagedRows(),
    this.updates = const PagedRows(),
    this.added = const [],
    this.chapters = const {},
    this.trackedIds = const {},
    this.sourceNames = const {},
    this.loaded = false,
    this.activity = const ReadingActivity(),
    this.query = '',
    this.isLoadingMore = false,
  });

  final PagedRows<HistoryEntry> history;
  final PagedRows<UpdateEntry> updates;
  final List<MangaRecord> added;
  final Map<int, List<ChapterRecord>> chapters;
  final Set<int> trackedIds;
  final Map<int, String> sourceNames;
  final bool loaded;

  /// The reading card's streak and weekly totals.
  final ReadingActivity activity;

  /// The search the loaded rows match.
  final String query;
  final bool isLoadingMore;

  RecentsInput get input => RecentsInput(
    history: history.entries,
    updates: updates.entries,
    added: added,
    chapters: chapters,
    completeAfter: RecentsPaging.completeAfter(history, updates),
  );

  /// [input] with the cached English titles of its series, so "Search recents" finds either name (iOS
  /// `RecentsModel.input` filling `englishTitles` from `TitleAliases`).
  RecentsInput inputWith(TitleAliases aliases) {
    if (aliases.english.isEmpty) return input;
    final english = <String, String>{};
    for (final title in [
      for (final e in history.entries) e.manga.title,
      for (final e in updates.entries) e.manga.title,
      for (final m in added) m.title,
    ]) {
      if (aliases.englishTitle(title, TitleKind.manga) case final name?) english[title] = name;
    }
    return RecentsInput(
      history: history.entries,
      updates: updates.entries,
      added: added,
      chapters: chapters,
      completeAfter: RecentsPaging.completeAfter(history, updates),
      englishTitles: english,
    );
  }

  /// Whether the view type has more rows to page in.
  bool hasMore(RecentsViewType type, String query) {
    final paged = RecentsPaging.pagedStreams(type, query);
    return (paged.history && history.hasMore) || (paged.updates && updates.hasMore);
  }

  /// Changes in this tell the end-of-list row to ask for the next page.
  String get depth => '${history.entries.length}-${updates.entries.length}';

  RecentsState copyWith({
    PagedRows<HistoryEntry>? history,
    PagedRows<UpdateEntry>? updates,
    List<MangaRecord>? added,
    Map<int, List<ChapterRecord>>? chapters,
    Set<int>? trackedIds,
    Map<int, String>? sourceNames,
    bool? loaded,
    ReadingActivity? activity,
    String? query,
    bool? isLoadingMore,
  }) => RecentsState(
    history: history ?? this.history,
    updates: updates ?? this.updates,
    added: added ?? this.added,
    chapters: chapters ?? this.chapters,
    trackedIds: trackedIds ?? this.trackedIds,
    sourceNames: sourceNames ?? this.sourceNames,
    loaded: loaded ?? this.loaded,
    activity: activity ?? this.activity,
    query: query ?? this.query,
    isLoadingMore: isLoadingMore ?? this.isLoadingMore,
  );
}

class RecentsNotifier extends Notifier<RecentsState> {
  /// Bumped by every reload, so a page that was loading for the old rows is dropped.
  int _generation = 0;
  Timer? _reloadTimer;
  String? _path;

  /// Whether the Recents tab is on screen. Off screen (another tab, the reader over it) changes only mark the rows
  /// stale, and they reload when the tab shows again: reading used to reload all of Recents after every page.
  bool _visible = true;
  bool _stale = false;

  /// Called by the screen when it shows or hides.
  void setVisible(bool visible) {
    if (_visible == visible) return;
    _visible = visible;
    if (!visible) {
      if (_reloadTimer?.isActive ?? false) _stale = true;
      _reloadTimer?.cancel();
      return;
    }
    if (_stale && state.loaded) {
      _stale = false;
      load();
    }
  }

  @override
  RecentsState build() {
    _path = databaseFilePath(ref.read(databaseProvider));
    // Reading, marking chapters and library updates change what Recents shows: reload once they settle.
    final sub = ref.read(databaseProvider).changes.listen((changed) {
      if (!changed.any(const {'history', 'chapters', 'mangas', 'manga_sync'}.contains)) return;
      if (!_visible) {
        _stale = true;
        return;
      }
      _reloadTimer?.cancel();
      _reloadTimer = Timer(const Duration(milliseconds: 400), () {
        if (ref.mounted && state.loaded) _reloadAfterChanges();
      });
    });
    ref.onDispose(() {
      sub.cancel();
      _reloadTimer?.cancel();
    });
    return const RecentsState();
  }

  /// Loads in flight; a write that lands meanwhile reloads once after them instead of starting another read beside
  /// them (a library update writes in bursts, and each read is a whole first page).
  int _loading = 0;
  bool _reloadPending = false;

  void _reloadAfterChanges() {
    if (_loading > 0) {
      _reloadPending = true;
      return;
    }
    load();
  }

  /// Loads, or reloads, as deep as already loaded. A new [query] starts from the top.
  Future<void> load({String? query}) async {
    var current = state;
    if (query != null && query != current.query) {
      current = current.copyWith(query: query, history: const PagedRows(), updates: const PagedRows());
      state = current;
    }
    final generation = ++_generation;
    _stale = false;
    _reloadTimer?.cancel();
    final search = current.query;
    final historyLimit = current.history.reloadLimit;
    final updatesLimit = current.updates.reloadLimit;
    _reloadPending = false;
    _loading++;
    final RecentsFirstPage page;
    try {
      page = await readOffMainIsolate(ref.read(databaseProvider), _path, (
        historyLimit: historyLimit,
        updatesLimit: updatesLimit,
        query: search,
      ), readRecentsFirstPage);
    } finally {
      _loading--;
      if (_reloadPending && _loading == 0 && ref.mounted) {
        _reloadPending = false;
        if (_visible) {
          // After this load lands, so the rows show the writes that came in while it read.
          scheduleMicrotask(load);
        } else {
          _stale = true;
        }
      }
    }
    if (!ref.mounted || generation != _generation) return;
    final newHistory = page.history;
    final newUpdates = page.updates;
    state = state.copyWith(
      activity: page.activity,
      history: state.history.replacedWith(newHistory, historyLimit),
      updates: state.updates.replacedWith(newUpdates, updatesLimit),
      added: page.added,
      chapters: page.chapters,
      trackedIds: page.tracked,
      sourceNames: _withSources([...newHistory.map((e) => e.manga), ...newUpdates.map((e) => e.manga)]),
      loaded: true,
    );
    _scanDownloads(newHistory, newUpdates);
  }

  /// Marks which shown chapters are on disk, one folder read per manga (iOS `scanDownloads`).
  void _scanDownloads(List<HistoryEntry> history, List<UpdateEntry> updates) {
    final downloads = ref.read(recentsDownloadsProvider);
    final byManga = <int, (MangaRecord, List<ChapterRecord>)>{};
    for (final e in updates) {
      final id = e.manga.id ?? 0;
      (byManga[id] ??= (e.manga, <ChapterRecord>[])).$2.add(e.chapter);
    }
    for (final e in history) {
      final id = e.manga.id ?? 0;
      byManga[id] = (e.manga, state.chapters[id] ?? [e.chapter]);
    }
    for (final (manga, chapters) in byManga.values) {
      downloads.scan(manga, chapters);
    }
  }

  Map<int, String> _withSources(List<MangaRecord> manga) {
    final names = {...state.sourceNames};
    for (final id in {for (final m in manga) m.source}) {
      names[id] ??= ref.read(sourceByIdProvider(id))?.name ?? '';
    }
    return names;
  }

  /// Loads the next page of what the view type shows; for the all view, of the list that holds the others back.
  Future<void> loadMore(RecentsViewType type) async {
    final current = state;
    // Off screen nothing pages in: a hidden tab's rows still build, and paging there went on until the whole
    // history was loaded, regrouping and rebuilding all of it after every page while other tabs were in use.
    if (!current.loaded || current.isLoadingMore || !_visible) return;
    final next = RecentsPaging.nextStream(current.history, current.updates, type, current.query);
    if (!next.history && !next.updates) return;
    state = current.copyWith(isLoadingMore: true);
    final generation = _generation;
    const limit = RecentsPaging.pageSize;
    final db = ref.read(databaseProvider);
    try {
      if (next.history) {
        final (page, newChapters) = await readOffMainIsolate(db, _path, (
          limit: limit,
          offset: current.history.entries.length,
          query: current.query,
          known: current.chapters.keys.toSet(),
        ), _readHistoryPage);
        if (!ref.mounted || generation != _generation) return;
        state = state.copyWith(
          chapters: {...state.chapters, ...newChapters},
          history: state.history.appended(page, limit, (e) => e.id),
          sourceNames: _withSources([for (final e in page) e.manga]),
        );
      } else {
        final page = await readOffMainIsolate(db, _path, (
          limit: limit,
          offset: current.updates.entries.length,
          query: current.query,
        ), _readUpdatesPage);
        if (!ref.mounted || generation != _generation) return;
        state = state.copyWith(
          updates: state.updates.appended(page, limit, (e) => e.id),
          sourceNames: _withSources([for (final e in page) e.manga]),
        );
      }
    } catch (_) {
      // Stop paging rather than retry in a loop.
      if (ref.mounted) {
        state = state.copyWith(
          history: next.history ? state.history.withNoMore() : null,
          updates: next.updates ? state.updates.withNoMore() : null,
        );
      }
    } finally {
      if (ref.mounted) state = state.copyWith(isLoadingMore: false);
    }
  }

  Future<void> removeFromHistory(ChapterRecord chapter) async {
    final id = chapter.id;
    if (id == null) return;
    ref.read(historyRepositoryProvider).deleteForChapter(id);
    await load();
  }

  Future<void> removeAllHistory(MangaRecord manga) async {
    final id = manga.id;
    if (id == null) return;
    ref.read(historyRepositoryProvider).deleteForManga(id);
    await load();
  }

  /// J2K's "Clear history".
  Future<void> clearHistory() async {
    ref.read(historyRepositoryProvider).deleteAll();
    await load();
  }

  /// iOS `RecentsModel.setRead`: a light tap, the read marks (one chapter at a time counts as finished now, bulk marks
  /// do not, `HabitStore.finishTime(markingRead:)`), and when marking read the trackers hear of it. The habit and
  /// streak figures follow the database on their own.
  Future<void> setRead(List<ChapterRecord> chapters, bool read) async {
    Haptics.play(HapticEvent.toggle);
    ref
        .read(chapterRepositoryProvider)
        .setRead(
          [for (final c in chapters) ?c.id],
          read,
          finishedAt: read ? finishTime(markingRead: chapters.length) : null,
        );
    if (read) {
      try {
        ref.read(trackingManagerProvider.notifier).chaptersMarkedRead(chapters);
      } catch (_) {
        // No trackers set up (tests, a first launch): nothing to tell.
      }
    }
    await load();
  }

  /// When chapters marked read by hand count as finished (iOS `HabitStore.finishTime(markingRead:)`): one at a time
  /// is a chapter just finished; a bulk mark is catching up, not reading.
  static Millis? finishTime({required int markingRead}) => markingRead == 1 ? nowMillis() : null;
}

final recentsProvider = NotifierProvider<RecentsNotifier, RecentsState>(RecentsNotifier.new);
