/// The reader's state (iOS `ReaderModel`): the items in reading order (the pages of every chapter loaded so far, each
/// followed by its transition), the item shown, the chapter it belongs to with its page, the reading mode and the
/// series' own flags, and the menu. The next chapter is fetched a few pages before the end (or when the transition
/// shows) and appended, so reading carries straight on into it. Reading progress is saved to the chapter as pages
/// turn (throttled), the chapter is marked read at its last page, and the history row is written when a chapter is
/// left, the app goes to the background or the reader closes.
library;

import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/account/continue_on.dart' show NowPlayingRecord;
import '../../data/db/records.dart';
import '../../data/downloads/download_network.dart' show downloadNetworkProvider;
import '../../data/db/repositories/manga_repository.dart';
import '../../data/db/repositories/track_repository.dart';
import '../../sources/mihon/incognito.dart' show sourceIncognitoProvider;
import '../../data/tracking/tracker_id.dart';
import '../../domain/manga.dart';
import '../../app/shell.dart' show downloadedOnlyActiveProvider;
import '../../app/social_features.dart';
import '../../sources/manga_source.dart';
import '../account/continue_on/now_playing_publisher.dart';
import '../account/sync/continuity.dart';
import '../details/details_database.dart';
import '../details/details_hooks.dart' show DownloadState, chapterDownloadsProvider, downloadsGatewayProvider;
import '../search/global_search_screen.dart' show nsfwSourceIdsProvider;
import '../settings/discord/discord_presence.dart';
import '../sources/source_health.dart';
import 'page_loader.dart';
import 'progress_throttle.dart';
import 'reader_android_options.dart';
import 'reader_args.dart';
import 'reader_hooks.dart';
import 'reader_items.dart';
import 'reader_persistence.dart';
import 'reader_settings.dart';
import 'reader_transitions.dart' show missingChapters;
import 'reading_mode.dart';

class ReaderState {
  const ReaderState({
    required this.chapterIndex,
    this.pages,
    this.error,
    this.page = 0,
    this.mode = ReadingMode.fallback,
    this.menuVisible = false,
    this.series = const SeriesReaderFlags(),
    this.mangaId,
    this.chapterEnds = 0,
    this.toast,
    this.finishedChapter,
    this.lastPageReached,
    this.bookmarked = false,
    this.items = const [],
    this.position = 0,
    this.session = 0,
    this.loadingChapters = const {},
    this.chapterErrors = const {},
    this.downloadedChapters = const {},
  });

  /// The chapter of the item shown (or the one being opened), as its index in `ReaderArgs.chapters`.
  final int chapterIndex;

  /// The pages of [chapterIndex]; null while the chapter's page list loads.
  final List<ReaderPage>? pages;

  /// Why the reader could not open: only when no item could be shown at all.
  final Object? error;

  /// The page shown, counted in its chapter.
  final int page;
  final ReadingMode mode;
  final bool menuVisible;

  /// The series' own reader flags (mode, rotation, scale, zoom start, crop), from its viewer flags.
  final SeriesReaderFlags series;

  /// The manga's row id once the database is known.
  final int? mangaId;

  /// How many times a chapter's end (its transition) was reached (a sleep timer "after this chapter" watches it).
  final int chapterEnds;

  /// A one-line message for the screen to show once ("Page bookmarked").
  final String? toast;

  /// The index of the chapter just read to its last page, for trackers and goals.
  final int? finishedChapter;

  /// The chapter whose last page just showed, with a count that changes each time (iOS `saveProgress` at the last
  /// page: sync, delete after reading and the trackers).
  final ({int chapter, int count})? lastPageReached;

  /// The chapter shown carries the bookmark.
  final bool bookmarked;

  /// Every item loaded, in reading order.
  final List<ReaderItem> items;

  /// The item shown, as its index in [items].
  final int position;

  /// Bumped each time a chapter opens from scratch (the chapter list, the chapter buttons): the viewers start over.
  final int session;

  /// Chapters whose pages are being fetched, for the transition's spinner.
  final Set<int> loadingChapters;

  /// Why a chapter's pages could not be fetched, for the transition's Retry.
  final Map<int, Object> chapterErrors;

  /// Chapters known to be downloaded, for the transition's "Downloaded".
  final Set<int> downloadedChapters;

  int get pageCount => pages?.length ?? 0;

  /// The item shown, or null before the first chapter is there.
  ReaderItem? get item => position >= 0 && position < items.length ? items[position] : null;

  /// Whether [chapter]'s pages are in the reader.
  bool isLoaded(int chapter) =>
      !loadingChapters.contains(chapter) && items.any((i) => i is PageItem && i.chapter == chapter);

  /// How many pages [chapter] has in the reader, or null when it is not loaded.
  int? pageCountOf(int chapter) {
    final count = items.where((i) => i is PageItem && i.chapter == chapter).length;
    return count == 0 ? null : count;
  }

  ReaderState copyWith({
    int? chapterIndex,
    List<ReaderPage>? pages,
    bool clearPages = false,
    Object? error,
    bool clearError = false,
    int? page,
    ReadingMode? mode,
    bool? menuVisible,
    SeriesReaderFlags? series,
    int? mangaId,
    int? chapterEnds,
    String? toast,
    bool clearToast = false,
    int? finishedChapter,
    ({int chapter, int count})? lastPageReached,
    bool? bookmarked,
    List<ReaderItem>? items,
    int? position,
    int? session,
    Set<int>? loadingChapters,
    Map<int, Object>? chapterErrors,
    Set<int>? downloadedChapters,
  }) =>
      ReaderState(
        chapterIndex: chapterIndex ?? this.chapterIndex,
        pages: clearPages ? null : pages ?? this.pages,
        error: clearError ? null : error ?? this.error,
        page: page ?? this.page,
        mode: mode ?? this.mode,
        menuVisible: menuVisible ?? this.menuVisible,
        series: series ?? this.series,
        mangaId: mangaId ?? this.mangaId,
        chapterEnds: chapterEnds ?? this.chapterEnds,
        toast: clearToast ? null : toast ?? this.toast,
        finishedChapter: finishedChapter ?? this.finishedChapter,
        lastPageReached: lastPageReached ?? this.lastPageReached,
        bookmarked: bookmarked ?? this.bookmarked,
        items: items ?? this.items,
        position: position ?? this.position,
        session: session ?? this.session,
        loadingChapters: loadingChapters ?? this.loadingChapters,
        chapterErrors: chapterErrors ?? this.chapterErrors,
        downloadedChapters: downloadedChapters ?? this.downloadedChapters,
      );
}

class ReaderNotifier extends Notifier<ReaderState> {
  ReaderNotifier(this.args);

  final ReaderArgs args;

  PageLoader? _loader;
  int _generation = 0;
  ReaderPersistence? _persistence;
  bool _persistenceTried = false;
  final _throttle = ProgressWriteThrottle();
  Timer? _flushTimer;
  ({SourceChapter chapter, int page, int count})? _pendingProgress;

  /// Writes due now, waiting for a moment without animation (see [_writeSoon]), oldest first.
  final _idleWrites = <({SourceChapter chapter, int page, int count})>[];
  bool _idleScheduled = false;
  Timer? _idleDeadline;

  /// How long a write waits for the page's animation to end, at most.
  static const idleWriteWait = Duration(seconds: 2);
  DateTime _readingSince = DateTime.now();
  int? _startPage;

  /// Whether the series' own flags were read from its row (once per reader).
  bool _seriesRead = false;

  /// Discord presence (iOS `presenceOpenedAtMs`, `presenceAniListID`, `presenceClosed`): when the reader opened, the
  /// series' AniList id (0 when it has none) and whether the reader has closed.
  int? _presenceOpenedAtMs;
  int? _presenceAniListId;
  bool _presenceClosed = false;
  DiscordPresenceSink? _presenceSink;

  /// Chapters whose pages are in [ReaderState.items] or being fetched.
  final _loaded = <int>{};

  /// The chapter whose pages are showing, for the progress and history written when it is left.
  SourceChapter? _openChapter;

  /// The chapter last shared with the account's other devices (Continue on).
  int? _sharedChapter;

  /// The publisher and the record last shared, kept so closing the reader can send it at once (iOS `finishAndUpload`
  /// → `shareNowPlaying(immediately: true)`): providers cannot be read while this one is disposed.
  NowPlayingPublisher? _publisher;
  NowPlayingRecord? _lastShared;

  /// The Friends League hooks (iOS `Social.features`), read when the reader opens; null in the plain build.
  SocialFeatures? _social;

  /// Chapters whose end was already celebrated, so the transition cheers once.
  final _celebrated = <int>{};

  /// How many pages past the one shown are fetched ahead (the "Preload n pages" setting).
  int get prefetchCount => ref.read(readerSettingsProvider).preloadSize.clamp(1, 20);

  @override
  ReaderState build() {
    // Listened to, not watched: a rebuild would reopen the chapter the reader started on, losing the chapter and
    // page reached whenever the source list changes (an extension installed while reading).
    ref.listen(pageLoaderProvider(args.sourceId), (_, loader) => _loader = loader, fireImmediately: true);
    // iOS `defaultReadingModeChanged`: a series without its own mode follows the app default at once.
    ref.listen(readerSettingsProvider.select((s) => s.defaultReadingMode), (_, code) {
      if (state.series.readingMode == null) {
        state = state.copyWith(mode: ReadingMode.effective(viewerFlags: 0, defaultCode: code));
      }
    });
    // Android's Downloaded only: the reader moves between the chapters on the device.
    if (args.mangaId case final id? when ref.read(downloadedOnlyActiveProvider) && ref.read(downloadsGatewayProvider).available) {
      ref.listen(chapterDownloadsProvider(id), (_, next) {
        if (next.value case final all?) {
          _onDevice = {for (final e in all.entries) if (e.value.state == DownloadState.downloaded) e.key};
        }
      }, fireImmediately: true);
    }
    ref.onDispose(_leave);
    try {
      _social = ref.read(socialFeaturesProvider);
    } catch (_) {
      // No social features here (tests).
    }
    _startPage = args.startPage;
    Future.microtask(() => _open(args.chapterIndex, start: true));
    return ReaderState(chapterIndex: args.chapterIndex, mangaId: args.mangaId);
  }

  SourceChapter get chapter => args.chapters[state.chapterIndex];

  /// The manga's row, once the database is known.
  MangaRecord? get mangaRecord => _persistence?.manga;

  /// The newer chapter (the one before in the source's newest-first list).
  bool get hasNextChapter => _adjacent(state.chapterIndex, -1) != null;

  /// Incognito: no history, no trackers (iOS `ReaderModel.incognito`).
  bool get incognito => _persistence?.incognito ?? ref.read(sourceIncognitoProvider(args.sourceId));
  bool get hasPreviousChapter => _adjacent(state.chapterIndex, 1) != null;

  /// The ids of the downloaded chapters while Downloaded only is on and they are known; null shows every chapter.
  Set<int>? _onDevice;

  /// The chapter next to [from] in [direction] (-1 newer, 1 older) that the Android options let the reader land on:
  /// read ones and ones numbered like [from] are passed over (`skip_read`, `skip_dupe`). Null when none is left.
  int? _adjacent(int from, int direction) {
    final options = ref.read(readerAndroidOptionsProvider);
    for (var i = from + direction; i >= 0 && i < args.chapters.length; i += direction) {
      final candidate = args.chapters[i];
      final read = options.skipRead && (_persistence?.chapterFor(candidate)?.read ?? false);
      final id = _onDevice == null ? null : _persistence?.chapterFor(candidate)?.id;
      if (id != null && !_onDevice!.contains(id)) continue;
      if (!options.skips(read: read, chapter: candidate, from: args.chapters[from])) return i;
    }
    return null;
  }

  /// True the first time [chapter]'s transition shows this session (the finished mark pops once).
  bool celebrateFinishing(int chapter) => _celebrated.add(chapter);

  /// The database side, resolved once; null when the database cannot be had (reading still works, unsaved).
  Future<ReaderPersistence?> _persist() async {
    if (_persistenceTried) return _persistence;
    _persistenceTried = true;
    try {
      final db = await ref.read(appDatabaseProvider.future);
      final manga = args.mangaId != null
          ? MangaRepository(db).byId(args.mangaId!)
          : MangaRepository(db).networkToLocal(args.manga, args.sourceId);
      if (manga?.id == null) return null;
      // Native `getIncognitoState.await(manga.source)`: global incognito, or this source's extension is incognito.
      final incognito = ref.read(sourceIncognitoProvider(args.sourceId));
      return _persistence = ReaderPersistence(db: db, manga: manga!, incognito: incognito);
    } catch (_) {
      return null;
    }
  }

  /// Opens [index] from scratch (iOS `open`): the items start over with that chapter. Pages already fetched for it
  /// (read ahead near the end) are kept instead of fetched again.
  Future<void> _open(int index, {bool start = false}) async {
    final generation = ++_generation;
    final fetched = [
      for (final item in state.items)
        if (item is PageItem && item.chapter == index) item,
    ];
    _leaveChapter();
    _loaded.clear();
    state = state.copyWith(
      chapterIndex: index,
      clearPages: true,
      clearError: true,
      page: 0,
      items: const [],
      position: 0,
      session: state.session + 1,
      loadingChapters: const {},
      chapterErrors: const {},
    );
    final persistence = await _persist();
    if (!ref.mounted || generation != _generation) return;
    // iOS `ReaderModel.start` reads `manga.viewerFlags` whenever the reader opens: the series' own mode, rotation,
    // scale, zoom start, crop and panel by panel apply at once, whether or not the caller already knew the manga id.
    if (persistence != null && !_seriesRead) {
      _seriesRead = true;
      final flags = SeriesReaderFlags.fromViewerFlags(persistence.manga.viewerFlags);
      final settings = ref.read(readerSettingsProvider);
      state = state.copyWith(
        mangaId: persistence.mangaId,
        series: flags,
        mode: ReadingMode.effective(viewerFlags: persistence.manga.viewerFlags, defaultCode: settings.defaultReadingMode),
      );
    } else if (start && state.series.readingMode == null) {
      state = state.copyWith(mode: ReadingMode.effective(viewerFlags: 0, defaultCode: ref.read(readerSettingsProvider).defaultReadingMode));
    }
    if (fetched.isNotEmpty) {
      _loaded.add(index);
      state = state.copyWith(items: [...fetched, _transitionAfter(index)]);
      unawaited(_checkDownloaded(index));
    } else if (!await _load(index) || !ref.mounted || generation != _generation) {
      return;
    }
    final pages = ReaderItems.pagesOf(state.items, index);
    var page = 0;
    if (_startPage != null) {
      page = _startPage!;
    } else if (start && persistence != null) {
      page = persistence.resumeFor(args.chapters[index]).page;
    }
    _startPage = null;
    page = page.clamp(0, pages.length - 1);
    _show(ReaderItems.positionOf(state.items, index, page) ?? 0);
  }

  /// Whether the connection is not an expensive one (cellular, hotspot): Android's `isWifi` for "Load ahead only on Wi-Fi".
  bool _onWifi() {
    final network = ref.read(downloadNetworkProvider).current;
    return network.online && !network.expensive;
  }

  TransitionItem _transitionAfter(int index) => TransitionItem(from: index, to: _adjacent(index, -1));

  /// The pages of a chapter: from disk when downloaded (offline too), else from the source (iOS `load`).
  Future<List<ReaderPage>> _fetch(int index) async {
    final persistence = await _persist();
    final hooks = ref.read(readerHooksProvider);
    final stored = persistence?.chapterFor(args.chapters[index]);
    if (stored != null && hooks.localPages != null) {
      try {
        final local = await hooks.localPages!(stored, persistence!.manga);
        if (local != null) return local;
      } catch (_) {}
    }
    final source = ref.read(sourceByIdProvider(args.sourceId));
    if (source == null) throw StateError('This chapter is not downloaded and its extension is not installed.');
    // iOS `ReaderModel.load`: the outcome feeds Source health.
    final health = ref.read(sourceHealthProvider.notifier);
    try {
      final pages = await source.pages(args.chapters[index]);
      if (pages.isEmpty) throw StateError('No pages found');
      health.record(source.id, SourceOperation.pages);
      return pages;
    } catch (error) {
      health.record(source.id, SourceOperation.pages, error: error);
      rethrow;
    }
  }

  /// Fetches a chapter's pages and appends them, with the chapter's transition, to the items. True when they are
  /// there; a failure is kept for the transition's Retry (or, with nothing to show yet, as the reader's error).
  Future<bool> _load(int index) async {
    if (_loaded.contains(index)) return true;
    final generation = _generation;
    _loaded.add(index);
    state = state.copyWith(
      loadingChapters: {...state.loadingChapters, index},
      chapterErrors: {...state.chapterErrors}..remove(index),
    );
    try {
      final pages = await _fetch(index);
      if (!ref.mounted || generation != _generation) return false;
      var items = [
        ...state.items,
        for (var i = 0; i < pages.length; i++) PageItem(chapter: index, index: i, page: pages[i]),
        _transitionAfter(index),
      ];
      // Android "Always show chapter transition" off: no card between two loaded, adjacent chapters.
      if (readerOnAndroid && !ref.read(readerAndroidOptionsProvider).alwaysShowChapterTransition) {
        items = ReaderItems.withoutSeamlessTransition(
          items,
          index,
          hasGap: (from, to) => missingChapters(from: args.chapters[from], to: args.chapters[to]) > 0,
          position: state.position,
        );
      }
      state = state.copyWith(
        items: items,
        loadingChapters: {...state.loadingChapters}..remove(index),
        clearError: true,
      );
      unawaited(_checkDownloaded(index));
      return true;
    } catch (error) {
      if (!ref.mounted || generation != _generation) return false;
      _loaded.remove(index);
      state = state.copyWith(
        loadingChapters: {...state.loadingChapters}..remove(index),
        chapterErrors: {...state.chapterErrors, index: error},
        error: state.items.isEmpty ? error : null,
      );
      return false;
    }
  }

  /// Opening failed with nothing to show: try the chapter again.
  Future<void> retry() => _open(state.chapterIndex);

  /// The transition's Retry: fetch a chapter that failed again.
  void retryChapter(int index) => unawaited(_load(index));

  /// The viewer moved to item [position] (a swipe, a scroll, a tap that turned the page).
  void didShow(int position) {
    if (position == state.position && state.pages != null) return;
    _show(position);
  }

  /// iOS `didShow`: a page becomes the one being read (its chapter takes over when it is another one: the one left
  /// gets its history row), or a transition shows (a chapter end; the next chapter is fetched).
  void _show(int position) {
    final items = state.items;
    if (position < 0 || position >= items.length) return;
    switch (items[position]) {
      case PageItem(:final chapter, :final index):
        if (chapter != state.chapterIndex || state.pages == null || _openChapter == null) {
          if (_openChapter != null) _leaveChapter();
          _openChapter = args.chapters[chapter];
          _readingSince = DateTime.now();
          state = state.copyWith(
            chapterIndex: chapter,
            pages: ReaderItems.pagesOf(items, chapter),
            bookmarked: _persistence?.isBookmarked(args.chapters[chapter]) ?? false,
          );
        }
        state = state.copyWith(position: position, page: index);
        final count = state.pageCount;
        // Android "Load ahead only on Wi-Fi": off Wi-Fi only the pages near the one read load, and the next chapter waits.
        final android = readerOnAndroid ? ref.read(readerAndroidOptionsProvider) : const ReaderAndroidOptions();
        final onWifi = !readerOnAndroid || _onWifi();
        final ahead = android.pagesAhead(prefetchCount, onWifi: onWifi);
        _loader?.prefetch(ReaderItems.ahead(items, position, ahead), 0, count: ahead);
        // The next chapter is fetched a few pages before the end, as J2K, so reading on is seamless.
        if (index >= count - 5 && chapter > 0 && android.mayLoadChapterAhead(onWifi: onWifi)) unawaited(_load(chapter - 1));
        _saveProgress(index, count);
        _pageShown(chapter);
        _shareNowPlaying(immediately: chapter != _sharedChapter);
        _advertiseHandoff();
      case TransitionItem(:final to):
        state = state.copyWith(position: position, chapterEnds: state.chapterEnds + 1);
        if (to != null) unawaited(_load(to));
    }
  }

  /// Download ahead looks at every page shown (iOS `DownloadAhead.pageShown`).
  void _pageShown(int chapter) {
    final persistence = _persistence;
    final hook = ref.read(readerHooksProvider).chapterOpened;
    if (persistence == null || hook == null) return;
    final stored = persistence.chapterFor(args.chapters[chapter]);
    if (stored != null) hook(stored, persistence.manga);
  }

  /// Continue on: the chapter and page being read, for the account's other devices. Not in incognito.
  void _shareNowPlaying({required bool immediately}) {
    final persistence = _persistence;
    if (persistence == null || persistence.incognito || state.pageCount == 0) return;
    _sharePresence(persistence, immediately: immediately);
    try {
      final publisher = ref.read(nowPlayingPublisherProvider.notifier);
      _publisher = publisher;
      final current = chapter;
      _sharedChapter = state.chapterIndex;
      final finished = !hasNextChapter && state.page >= state.pageCount - 1;
      final record = _lastShared = publisher.readingRecord(
          sourceId: args.sourceId,
          mangaUrl: args.manga.url,
          title: args.manga.title,
          cover: args.manga.thumbnailUrl,
          chapterUrl: current.url,
          chapterName: current.name,
          chapterNumber: current.chapterNumber,
          page: state.page,
          pageCount: state.pageCount,
          sourceName: ref.read(sourceByIdProvider(args.sourceId))?.name ?? '',
          finished: finished,
        );
      publisher.shareReading(record, immediately: immediately || finished);
    } catch (_) {
      // No account here (tests, a build without it).
    }
  }

  /// Discord Rich Presence: the chapter and page being read (iOS `sharePresence`). Not in incognito (the caller
  /// checks), and marked adult for an adult genre or an NSFW source.
  void _sharePresence(ReaderPersistence persistence, {required bool immediately}) {
    final DiscordPresenceSink? sink;
    try {
      sink = ref.read(discordPresenceSinkProvider);
    } catch (_) {
      return;
    }
    if (sink == null || !sink.enabled) return;
    _presenceSink = sink;
    final manga = persistence.manga;
    final current = chapter;
    final openedAt = _presenceOpenedAtMs ??= DateTime.now().millisecondsSinceEpoch;
    var adult = DiscordPresenceEvent.looksAdult(manga.genre);
    if (!adult) {
      try {
        adult = ref.read(nsfwSourceIdsProvider).contains(args.sourceId);
      } catch (_) {}
    }
    final event = DiscordPresenceEvent(
      kind: DiscordPresenceKind.manga,
      title: manga.title,
      episode: current.chapterNumber >= 0 ? current.chapterNumber : null,
      unitTitle: current.name,
      page: state.page + 1,
      pageCount: state.pageCount,
      openedAtMs: openedAt,
      cover: manga.thumbnailUrl,
      adult: adult,
    );
    if (_presenceAniListId == null) {
      try {
        final tracks = TrackRepository(persistence.db).tracksOf(persistence.mangaId);
        _presenceAniListId = tracks.where((t) => t.syncId == TrackerId.aniList.id).firstOrNull?.mediaId ?? 0;
      } catch (_) {
        _presenceAniListId = 0;
      }
    }
    if (_presenceClosed) return;
    final id = _presenceAniListId!;
    sink.update(event.withAniList(id > 0 ? id : null), debounced: !immediately);
  }

  /// A page of the chapter shown (the slider, a jump).
  void setPage(int page) {
    final pages = state.pages;
    if (pages == null || pages.isEmpty) return;
    final target = ReaderItems.positionOf(state.items, state.chapterIndex, page.clamp(0, pages.length - 1));
    if (target != null && target != state.position) _show(target);
  }

  /// The chapter buttons and keys: the next chapter, opened from scratch.
  void nextChapter() {
    final next = _adjacent(state.chapterIndex, -1);
    if (next != null) _open(next);
  }

  /// The previous chapter, opened from scratch on its first page.
  void previousChapter() {
    final previous = _adjacent(state.chapterIndex, 1);
    if (previous != null) _open(previous);
  }

  void openChapter(int index) {
    if (index >= 0 && index < args.chapters.length) _open(index);
  }

  /// The mode for now; [setSeries] keeps it for the series.
  void setMode(ReadingMode mode) => state = state.copyWith(mode: mode);

  /// Keeps [flags] as the series' own (its viewer flags) and applies them now. A null reading mode in [flags]
  /// returns the series to the app default.
  Future<void> setSeries(SeriesReaderFlags flags) async {
    final persistence = await _persist();
    if (!ref.mounted) return;
    final mode = flags.readingMode ??
        ReadingMode.effective(viewerFlags: 0, defaultCode: ref.read(readerSettingsProvider).defaultReadingMode);
    state = state.copyWith(series: flags, mode: mode);
    persistence?.setViewerFlags(flags.applyTo(persistence.manga.viewerFlags));
  }

  /// Bookmarks or un-bookmarks the open chapter (the star of the chapter list).
  Future<void> toggleChapterBookmark() async {
    final persistence = await _persist();
    if (persistence == null || !ref.mounted) return;
    final next = !state.bookmarked;
    if (persistence.setBookmarked(chapter, next)) state = state.copyWith(bookmarked: next);
  }

  /// The read and bookmark marks of the chapters, for the chapter list; empty without a database.
  Future<Map<String, ({bool read, bool bookmark})>> chapterMarks() async {
    final persistence = await _persist();
    if (persistence == null) return const {};
    return {
      for (final c in args.chapters)
        if (persistence.chapterFor(c) case final row?) c.url: (read: row.read, bookmark: row.bookmark),
    };
  }

  /// Bookmarks or un-bookmarks any chapter of the list (iOS `toggleBookmark`); the new state, or null when the
  /// chapter is not stored.
  Future<bool?> toggleBookmarkOf(SourceChapter target) async {
    final persistence = await _persist();
    if (persistence == null || !ref.mounted) return null;
    final next = !persistence.isBookmarked(target);
    if (!persistence.setBookmarked(target, next)) return null;
    if (target.url == chapter.url) state = state.copyWith(bookmarked: next);
    return next;
  }

  /// Looks up whether the chapter after [index] is downloaded, for its transition's "Downloaded".
  Future<void> _checkDownloaded(int index) async {
    final persistence = _persistence;
    final check = ref.read(readerHooksProvider).isDownloaded;
    final next = _adjacent(index, -1);
    if (next == null || persistence == null || check == null) return;
    final stored = persistence.chapterFor(args.chapters[next]);
    if (stored == null) return;
    try {
      if (await check(stored, persistence.manga) && ref.mounted) {
        state = state.copyWith(downloadedChapters: {...state.downloadedChapters, next});
      }
    } catch (_) {}
  }

  void toggleMenu() => setMenu(!state.menuVisible);

  void setMenu(bool visible) {
    if (visible != state.menuVisible) state = state.copyWith(menuVisible: visible);
  }

  void showToast(String message) => state = state.copyWith(toast: message);
  void clearToast() => state = state.copyWith(clearToast: true);

  // App lifecycle -------------------------------------------------------------------------------------------------

  /// The app went away (iOS `ReaderSession`, `finishReading`): the page reached and the history row are written
  /// now, so nothing is lost if the app is killed in the background. The chapter stays open.
  void background() {
    flush();
    final persistence = _persistence;
    final open = _openChapter;
    if (persistence == null || open == null) return;
    try {
      persistence.recordRead(open, spent: DateTime.now().difference(_readingSince));
    } catch (_) {}
    _readingSince = DateTime.now();
  }

  /// Back in the foreground: time away is not counted (iOS `resumeReadingClock`).
  void foreground() => _readingSince = DateTime.now();

  // Progress ------------------------------------------------------------------------------------------------------

  void _saveProgress(int page, int count) {
    final pending = (chapter: chapter, page: page, count: count);
    if (page >= count - 1) {
      state = state.copyWith(
        lastPageReached: (chapter: state.chapterIndex, count: (state.lastPageReached?.count ?? 0) + 1),
      );
    }
    final decision = _throttle.decide(DateTime.now(), force: page >= count - 1);
    switch (decision) {
      case WriteNow():
        _flushTimer?.cancel();
        _flushTimer = null;
        _pendingProgress = null;
        _writeSoon(pending);
      case WriteLater(:final delay):
        _pendingProgress = pending;
        _flushTimer ??= Timer(delay, () {
          _flushTimer = null;
          final later = _pendingProgress;
          _pendingProgress = null;
          if (later == null) return;
          _throttle.wrote(DateTime.now());
          _writeSoon(later);
        });
    }
  }

  /// Writes [p] once no animation runs (the page turn or the scroll that showed the page has ended), or after
  /// [idleWriteWait]. A write makes every query watching the chapters run again on the UI thread (the library,
  /// Recents, the title page under the reader): inside a page turn's frame that took 20 to 50 ms on a real library.
  /// A newer page of the same chapter replaces a waiting one, unless that one finished the chapter.
  void _writeSoon(({SourceChapter chapter, int page, int count}) p) {
    final last = _idleWrites.lastOrNull;
    if (last != null && last.chapter.url == p.chapter.url && last.page < last.count - 1) _idleWrites.removeLast();
    _idleWrites.add(p);
    if (_idleScheduled) return;
    _idleScheduled = true;
    final SchedulerBinding scheduler;
    try {
      scheduler = SchedulerBinding.instance;
    } catch (_) {
      // No binding (a plain unit test): written right after, as before.
      scheduleMicrotask(_writeIdle);
      return;
    }
    _idleDeadline = Timer(idleWriteWait, _writeIdle);
    _afterAnimations(scheduler);
  }

  /// Writes after the first frame that ends with no animation running (checked at the end of each frame, so no frame
  /// is asked for). The scheduler's own idle tasks spin the event loop until animations end.
  void _afterAnimations(SchedulerBinding scheduler) {
    scheduler.addPostFrameCallback((_) {
      if (!_idleScheduled) return;
      if (scheduler.transientCallbackCount == 0) {
        scheduleMicrotask(_writeIdle);
      } else {
        _afterAnimations(scheduler);
      }
    }, debugLabel: 'reader progress');
  }

  void _writeIdle() {
    _idleDeadline?.cancel();
    _idleDeadline = null;
    _idleScheduled = false;
    if (_idleWrites.isEmpty) return;
    final writes = [..._idleWrites];
    _idleWrites.clear();
    for (final w in writes) {
      unawaited(_write(w));
    }
  }

  Future<void> _write(({SourceChapter chapter, int page, int count}) p) async {
    final persistence = await _persist();
    if (persistence == null) return;
    try {
      final finished = persistence.writeProgress(p.chapter, page: p.page, pageCount: p.count);
      if (finished && ref.mounted) state = state.copyWith(finishedChapter: args.chapters.indexOf(p.chapter));
    } catch (_) {
      // A failed write (a locked database) only loses this step of progress; the next page writes again.
    }
  }

  /// Writes the pending progress now.
  void flush() {
    _flushTimer?.cancel();
    _flushTimer = null;
    _writeIdle();
    final pending = _pendingProgress;
    _pendingProgress = null;
    if (pending == null) return;
    _throttle.wrote(DateTime.now());
    unawaited(_write(pending));
  }

  /// Leaving a chapter (another opens, or the reader closes): its last progress and its history row.
  void _leaveChapter() {
    flush();
    final persistence = _persistence;
    final open = _openChapter;
    _openChapter = null;
    if (persistence == null || open == null) return;
    try {
      persistence.recordRead(open, spent: DateTime.now().difference(_readingSince));
    } catch (_) {
      // History is best effort.
    }
  }

  /// Handoff: the chapter and page being read (iOS `.readerHandoff(manga:chapter:page:)`).
  HandoffPublisher? _handoff;

  void _advertiseHandoff() {
    try {
      final current = chapter;
      _handoff ??= ref.read(handoffPublisherProvider.notifier);
      _handoff!.advertise(
        this,
        Handoff.chapter(
          sourceId: args.sourceId,
          url: args.manga.url,
          title: args.manga.title,
          thumbnail: args.manga.thumbnailUrl,
          chapterUrl: current.url,
          chapterName: current.name,
          page: state.page,
          webUrl: Handoff.webUrl(current.url, ref.read(sourceByIdProvider(args.sourceId))),
        ),
      );
    } catch (_) {
      // Best effort.
    }
  }

  void _leave() {
    _handoff?.withdraw(this);
    // iOS `closePresence`: the reader closed, so Discord presence clears.
    // The sink is kept from the last share: providers cannot be read while this one is disposed.
    _presenceClosed = true;
    _presenceSink?.stop();
    _flushTimer?.cancel();
    _idleDeadline?.cancel();
    final pending = _pendingProgress;
    _pendingProgress = null;
    final waiting = [..._idleWrites];
    _idleWrites.clear();
    final persistence = _persistence;
    if (persistence == null) return;
    try {
      for (final w in waiting) {
        persistence.writeProgress(w.chapter, page: w.page, pageCount: w.count);
      }
      if (pending != null) persistence.writeProgress(pending.chapter, page: pending.page, pageCount: pending.count);
      final open = _openChapter;
      if (open != null) persistence.recordRead(open, spent: DateTime.now().difference(_readingSince));
    } catch (_) {
      // Closing must not fail on a locked database.
    }
    // iOS `finishAndUpload`: with the history saved, the page reached goes to the account's other devices at once
    // and the reads go to the Friends League now rather than at the next foreground.
    final record = _lastShared;
    if (record != null && !persistence.incognito) {
      try {
        _publisher?.shareReading(record, immediately: true);
      } catch (_) {
        // Best effort.
      }
    }
    final social = _social;
    if (social != null) unawaited(social.appBecameActive().catchError((Object _) {}));
  }
}

final readerProvider =
    NotifierProvider.autoDispose.family<ReaderNotifier, ReaderState, ReaderArgs>(ReaderNotifier.new);
