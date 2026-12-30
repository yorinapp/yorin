/// "Track your library" for manga (port of iOS `LibraryMatching.swift` and `LibraryTrackingStore.swift`): finds each
/// library series on a tracker in the background and links the ones the user confirms. The store lives in a
/// provider, so the search queue keeps going while the page is closed.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../data/settings/settings_backend.dart' show SharedPreferencesSettingsBackend;
import '../../../data/db/providers.dart';
import '../../../data/db/records.dart';
import '../../../data/db/repositories/track_repository.dart';
import '../../../data/tracking/tracker_id.dart';
import '../../../data/tracking/tracker_models.dart';
import '../../../data/tracking/tracking_manager.dart';
import '../../../domain/media/title_similarity.dart';

// MARK: Matching

/// A tracker entry with how well it matches a library series (0–100, from [TitleSimilarity]).
class ScoredMedia {
  const ScoredMedia(this.media, this.score);
  final TrackerMedia media;
  final int score;

  bool get isStrong => score >= TitleSimilarity.strongThreshold;
}

/// What a tracker search found for one library series: its best results, best first.
class LibraryMatch {
  const LibraryMatch(this.results);
  final List<ScoredMedia> results;

  static const limit = 8;

  ScoredMedia? get best => results.isEmpty ? null : results.first;

  /// Ranks entries against the series: by score, ties kept in the tracker's order, the same entry only once.
  static LibraryMatch rank(List<TrackerMedia> media, {required String title, List<String> alternatives = const []}) {
    final seen = <int>{};
    final scored = <(int, ScoredMedia)>[];
    for (var i = 0; i < media.length; i++) {
      final item = media[i];
      if (!seen.add(item.id)) continue;
      final score = TitleSimilarity.scoreWithAlternatives(
        title: title,
        alternatives: alternatives,
        remoteTitle: item.title,
        remoteAlternatives: item.altTitles,
      );
      scored.add((i, ScoredMedia(item, score)));
    }
    scored.sort((a, b) => a.$2.score != b.$2.score ? b.$2.score.compareTo(a.$2.score) : a.$1.compareTo(b.$1));
    return LibraryMatch([for (final s in scored.take(limit)) s.$2]);
  }
}

/// A library series to find on a tracker.
class LibraryMatchItem {
  const LibraryMatchItem({required this.mangaId, required this.title, this.alternatives = const []});
  final int mangaId;
  final String title;
  final List<String> alternatives;

  /// At most this many alternative titles are searched or scored.
  static const alternativeLimit = 5;

  List<String> get scoredAlternatives => alternatives.take(alternativeLimit).toList();

  /// What to search for, in order: the title, the title without its subtitle (searched, never scored), then the
  /// alternative titles. Each name once (by its normalised words).
  List<String> get queries {
    final seen = <String>{};
    return [title, TitleSimilarity.searchableMainTitle(title), ...scoredAlternatives].where((query) {
      final words = TitleSimilarity.tokens(query);
      return words.isNotEmpty && seen.add(words.join('\u0000'));
    }).toList();
  }
}

/// Spaces requests to one tracker and backs off when it says "too many requests" (seconds).
class RequestPacer {
  RequestPacer(this.interval);
  RequestPacer.forTracker(TrackerId tracker) : this(intervalFor(tracker));

  final double interval;
  double _nextStart = 0;
  int _strikes = 0;

  static const baseBackoff = 30.0;
  static const maxBackoff = 300.0;

  /// Linking makes a few requests (find the list entry, add it, send progress).
  static const bindSlots = 3;

  /// AniList allows 90 a minute: ~80 a minute keeps headroom. MyAnimeList publishes no limit, so it gets a
  /// conservative one; the others one every 1.5 s.
  static double intervalFor(TrackerId tracker) => switch (tracker) {
        TrackerId.aniList => 0.75,
        TrackerId.myAnimeList => 2,
        _ => 1.5,
      };

  /// Books the next [slots] slots; returns how long to wait before starting.
  double reserve(double now, {int slots = 1}) {
    final start = math.max(now, _nextStart);
    _nextStart = start + interval * math.max(slots, 1);
    return start - now;
  }

  void rateLimited(double now, double? retryAfter) {
    _strikes += 1;
    final backoff = math.min(baseBackoff * math.pow(2, _strikes - 1), maxBackoff);
    _nextStart = math.max(_nextStart, now + math.max(retryAfter ?? 0, backoff));
  }

  void succeeded() => _strikes = 0;
}

class _Cancelled implements Exception {
  const _Cancelled();
}

/// Finds a library series on one tracker: by title, then by other names while there's no strong hit, paced.
class LibraryMatcher {
  LibraryMatcher(this.tracker, this.search) : _pacer = RequestPacer.forTracker(tracker);

  final TrackerId tracker;
  final Future<List<TrackerMedia>> Function(String query) search;
  final RequestPacer _pacer;
  final _clock = Stopwatch()..start();

  static const maxRetries = 5;
  static const maxQueries = 3;

  double get _now => _clock.elapsedMicroseconds / 1e6;

  Future<LibraryMatch> match(LibraryMatchItem item, {bool Function()? cancelled}) async {
    final found = <TrackerMedia>[];
    var match = const LibraryMatch([]);
    for (final query in item.queries.take(maxQueries)) {
      found.addAll(await paced(() => search(query), cancelled: cancelled));
      match = LibraryMatch.rank(found, title: item.title, alternatives: item.scoredAlternatives);
      if (match.best?.isStrong ?? false) break;
    }
    return match;
  }

  /// Runs one request in its slot, waiting out and retrying 429s.
  Future<T> paced<T>(Future<T> Function() request, {int slots = 1, bool Function()? cancelled}) async {
    var attempt = 0;
    while (true) {
      final wait = _pacer.reserve(_now, slots: slots);
      if (wait > 0) await Future<void>.delayed(Duration(microseconds: (wait * 1e6).round()));
      if (cancelled?.call() ?? false) throw const _Cancelled();
      try {
        final result = await request();
        _pacer.succeeded();
        return result;
      } on TrackerException catch (error) {
        if (error.kind != TrackerErrorKind.rateLimited || attempt >= maxRetries) rethrow;
        attempt += 1;
        _pacer.rateLimited(_now, error.retryAfter);
      }
    }
  }
}

/// Pure rules for the page.
abstract final class LibraryTrackingRules {
  /// The series whose best match is strong, with that match: what "Confirm all strong matches" links.
  static List<(int, TrackerMedia)> strongMatches(Map<int, LibraryMatch> matches, List<int> candidates, Set<int> skipped) => [
        for (final id in candidates)
          if (!skipped.contains(id) && (matches[id]?.best?.isStrong ?? false)) (id, matches[id]!.best!.media),
      ];

  /// How far the series is read here: the highest read chapter number.
  static double localProgress(List<ChapterRecord> chapters) =>
      chapters.where((c) => c.read && c.chapterNumber > 0).map((c) => c.chapterNumber).fold(0.0, math.max);

  /// After linking: the entry with local progress sent, when it's ahead of the tracker's whole chapters. Null when the
  /// tracker is level or further: its progress is never lowered.
  static TrackRecord? progressAfterLinking(TrackRecord track, double localProgress) {
    if (localProgress.floorToDouble() <= track.lastChapterRead) return null;
    return TrackRules.progressed(track, localProgress);
  }
}

// MARK: The store

/// A library series and its tracker entries, as the page lists it.
class LibraryTrackingSeries {
  LibraryTrackingSeries({required this.id, required this.title, this.cover, Map<TrackerId, LibraryTrack>? tracks, this.altTitles = const []})
      : tracks = tracks ?? {};
  final int id;
  final String title;
  final String? cover;
  final Map<TrackerId, LibraryTrack> tracks;
  final List<String> altTitles;
  MangaRecord? manga;

  /// Other names for it: the source's alternative titles, then titles of its entries on other trackers.
  List<String> alternatives(TrackerId excluding) {
    final others = tracks.entries.where((e) => e.key != excluding).toList()..sort((a, b) => a.key.id.compareTo(b.key.id));
    return [...altTitles, ...others.map((e) => e.value.title).where((t) => t.isNotEmpty)];
  }
}

sealed class RowState {
  const RowState();
}

class QueuedRow extends RowState {
  const QueuedRow();
}

class SearchingRow extends RowState {
  const SearchingRow();
}

class MatchedRow extends RowState {
  const MatchedRow(this.match);
  final LibraryMatch match;
}

class FailedRow extends RowState {
  const FailedRow(this.message);
  final String message;
}

String _describe(Object error) => error is TrackerException ? error.message : '$error';

class LibraryTrackingStore extends ChangeNotifier {
  LibraryTrackingStore(this._ref);

  final Ref _ref;
  static const skipsKey = 'library_tracking_skipped';

  TrackerId? tracker;
  List<TrackerId> trackers = const [];
  List<LibraryTrackingSeries> series = const [];
  final Map<int, RowState> states = {};
  Set<int> skipped = {};
  final Set<int> busy = {};
  bool isSearching = false;
  (int, int)? bulkProgress;
  bool _showSkipped = false;
  String? _error;

  final Map<String, LibraryMatch> _cache = {};
  final Map<TrackerId, LibraryMatcher> _matchers = {};
  int _searchRun = 0;
  bool _searchCancelled = false;
  bool _bulkCancelled = false;
  bool _bulkRunning = false;

  bool get showSkipped => _showSkipped;
  set showSkipped(bool value) {
    _showSkipped = value;
    notifyListeners();
  }

  String? get error => _error;
  set error(String? value) {
    _error = value;
    notifyListeners();
  }

  TrackingManager get _manager => _ref.read(trackingManagerProvider.notifier);

  // MARK: Lists

  List<LibraryTrackingSeries> get trackedSeries {
    final t = tracker;
    return t == null ? const [] : series.where((s) => s.tracks[t] != null).toList();
  }

  /// Series without an entry on the tracker; skipped ones only with "Show skipped".
  List<LibraryTrackingSeries> get untrackedSeries {
    final t = tracker;
    return t == null ? const [] : series.where((s) => s.tracks[t] == null && (showSkipped || !skipped.contains(s.id))).toList();
  }

  int get skippedCount {
    final t = tracker;
    return t == null ? 0 : series.where((s) => s.tracks[t] == null && skipped.contains(s.id)).length;
  }

  List<(int, TrackerMedia)> get strongMatches {
    final matches = {
      for (final e in states.entries)
        if (e.value case MatchedRow(:final match)) e.key: match,
    };
    final candidates = [for (final s in untrackedSeries) if (!busy.contains(s.id)) s.id];
    return LibraryTrackingRules.strongMatches(matches, candidates, skipped);
  }

  // MARK: Loading

  /// Opens the page for [requested] (or the current, or the first logged-in tracker), loads the library and resumes.
  Future<void> open({TrackerId? requested}) async {
    final state = _ref.read(trackingManagerProvider);
    final available = [for (final t in TrackerId.mangaTrackers) if (t.isAvailable && state.isLoggedIn(t)) t];
    trackers = available;
    final chosen = (requested != null && available.contains(requested))
        ? requested
        : (tracker != null && available.contains(tracker))
            ? tracker
            : available.firstOrNull;
    await select(chosen);
  }

  /// Switches tracker: stops the current search and starts this one's.
  Future<void> select(TrackerId? next) async {
    if (next != tracker) {
      _stopRun();
      states.clear();
    }
    tracker = next;
    notifyListeners();
    if (next == null) return;
    skipped = await _skipped(next);
    await reload();
    startSearching();
  }

  Future<void> reload() async {
    try {
      final items = _ref.read(libraryProvider).value ?? await _ref.read(libraryProvider.future) ?? const [];
      final tracks = _ref.read(trackRepositoryProvider).libraryTracks();
      series = [
        for (final item in items)
          LibraryTrackingSeries(
            id: item.id,
            title: item.manga.title,
            cover: item.manga.thumbnailUrl,
            tracks: {
              for (final t in tracks[item.id] ?? const <LibraryTrack>[])
                ?TrackerId.fromId(t.syncId): t,
            },
            altTitles: TitleSimilarity.alternativeTitles(item.manga.description),
          )..manga = item.manga,
      ];
    } catch (e) {
      _error = _describe(e);
    }
    final t = tracker;
    if (t != null) {
      for (final item in series) {
        if (item.tracks[t] == null && states[item.id] == null) {
          final cached = _cachedMatch(t, item.id);
          states[item.id] = cached == null ? const QueuedRow() : MatchedRow(cached);
        }
      }
    }
    notifyListeners();
  }

  // MARK: Searching

  void startSearching() {
    final t = tracker;
    if (isSearching || t == null) return;
    final pending = series.where((s) => s.tracks[t] == null && switch (states[s.id]) {
          null || QueuedRow() || FailedRow() => true,
          _ => false,
        });
    if (pending.isEmpty) return;
    // Skipped series last: the user said they're not interested for now.
    final ordered = [...pending.where((s) => !skipped.contains(s.id)), ...pending.where((s) => skipped.contains(s.id))];
    isSearching = true;
    _searchCancelled = false;
    final run = ++_searchRun;
    notifyListeners();
    unawaited(_search(ordered, t, _matcher(t), run));
  }

  /// Stops searching; what was found is kept and the rest is searched next time.
  void stopSearching() => _searchCancelled = true;

  void _stopRun() {
    _searchCancelled = true;
    _searchRun++;
    isSearching = false;
  }

  LibraryMatcher _matcher(TrackerId t) => _matchers[t] ??= LibraryMatcher(t, (query) => _manager.search(query, t));

  Future<void> _search(List<LibraryTrackingSeries> pending, TrackerId t, LibraryMatcher matcher, int run) async {
    bool stale() => run != _searchRun || tracker != t;
    bool cancelled() => _searchCancelled || stale();
    try {
      for (final item in pending) {
        if (cancelled()) {
          break;
        }
        // Linked meanwhile (from the manga page or a bulk confirm).
        if (series.firstWhereOrNull((s) => s.id == item.id)?.tracks[t] != null) continue;
        states[item.id] = const SearchingRow();
        notifyListeners();
        final request = LibraryMatchItem(mangaId: item.id, title: item.title, alternatives: item.alternatives(t));
        try {
          final match = await matcher.match(request, cancelled: cancelled);
          if (stale()) return;
          states[item.id] = MatchedRow(match);
          _cache[_cacheKey(t, item.id)] = match;
          notifyListeners();
        } on _Cancelled {
          if (!stale()) states[item.id] = const QueuedRow();
          break;
        } catch (e) {
          if (stale()) return;
          states[item.id] = FailedRow(_describe(e));
          notifyListeners();
          if (e is TrackerException && e.kind == TrackerErrorKind.loginExpired) {
            _error = e.message;
            break;
          }
          if (e is TrackerException && e.kind == TrackerErrorKind.notLoggedIn) break;
        }
      }
    } finally {
      if (!stale()) {
        isSearching = false;
        notifyListeners();
      }
    }
  }

  /// Searches the tracker by hand, for the "Other results" sheet; ranked against the series.
  Future<LibraryMatch> manualSearch(String query, LibraryTrackingSeries item) async {
    final t = tracker;
    if (t == null) return const LibraryMatch([]);
    final results = await _matcher(t).paced(() => _manager.search(query, t));
    return LibraryMatch.rank(results, title: item.title, alternatives: item.alternatives(t).take(LibraryMatchItem.alternativeLimit).toList());
  }

  LibraryMatch? match(int mangaId) {
    if (states[mangaId] case MatchedRow(:final match)) return match;
    final t = tracker;
    return t == null ? null : _cachedMatch(t, mangaId);
  }

  // MARK: Actions

  Future<void> setSkipped(bool isSkipped, int mangaId) async {
    final t = tracker;
    if (t == null) return;
    isSkipped ? skipped.add(mangaId) : skipped.remove(mangaId);
    notifyListeners();
    await _saveSkip(isSkipped, mangaId, t);
  }

  /// Links the series to the entry, as adding tracking by hand does, and sends local progress. A series linked to
  /// another entry is unlinked here first.
  Future<void> confirm(TrackerMedia media, int mangaId) async {
    final t = tracker;
    if (t == null || busy.contains(mangaId)) return;
    busy.add(mangaId);
    notifyListeners();
    try {
      if (series.firstWhereOrNull((s) => s.id == mangaId)?.tracks[t] != null) await _unlinkStored(mangaId, t);
      final track = await _matcher(t).paced(() => _link(media, mangaId), slots: RequestPacer.bindSlots);
      final index = series.indexWhere((s) => s.id == mangaId);
      if (index >= 0) {
        series[index].tracks[t] = LibraryTrack(syncId: track.syncId, status: track.status, title: track.title);
      }
      states.remove(mangaId);
      skipped.remove(mangaId);
      await _saveSkip(false, mangaId, t);
    } catch (e) {
      _error = _describe(e);
    } finally {
      busy.remove(mangaId);
      notifyListeners();
    }
  }

  Future<TrackRecord> _link(TrackerMedia media, int mangaId) async {
    final track = await _manager.bind(media, mangaId);
    final progress = LibraryTrackingRules.localProgress(_ref.read(chapterRepositoryProvider).chaptersOf(mangaId));
    final updated = LibraryTrackingRules.progressAfterLinking(track, progress);
    return updated == null ? track : _manager.update(updated);
  }

  Future<void> _unlinkStored(int mangaId, TrackerId t) async {
    final track = _ref.read(trackRepositoryProvider).tracksOf(mangaId).firstWhereOrNull((r) => r.syncId == t.id);
    if (track != null) await _manager.remove(track, fromTracker: false);
  }

  Future<void> unlink(int mangaId) async {
    final t = tracker;
    if (t == null || busy.contains(mangaId)) return;
    busy.add(mangaId);
    notifyListeners();
    try {
      await _unlinkStored(mangaId, t);
      series.firstWhereOrNull((s) => s.id == mangaId)?.tracks.remove(t);
      final cached = _cachedMatch(t, mangaId);
      states[mangaId] = cached == null ? const QueuedRow() : MatchedRow(cached);
      busy.remove(mangaId);
      startSearching();
    } catch (e) {
      _error = _describe(e);
    } finally {
      busy.remove(mangaId);
      notifyListeners();
    }
  }

  /// Links every strong match, one after another at the tracker's pace.
  Future<void> confirmAllStrong() async {
    if (_bulkRunning) return;
    final matches = strongMatches;
    if (matches.isEmpty) return;
    _bulkRunning = true;
    _bulkCancelled = false;
    bulkProgress = (0, matches.length);
    notifyListeners();
    for (var i = 0; i < matches.length; i++) {
      if (_bulkCancelled) break;
      await confirm(matches[i].$2, matches[i].$1);
      bulkProgress = (i + 1, matches.length);
      notifyListeners();
    }
    bulkProgress = null;
    _bulkRunning = false;
    notifyListeners();
  }

  void cancelBulk() => _bulkCancelled = true;

  // MARK: Cache and skips

  /// Keyed by title too, so a restored backup's new ids never pick up another series' results.
  String _cacheKey(TrackerId t, int mangaId) =>
      '${t.id}:$mangaId:${series.firstWhereOrNull((s) => s.id == mangaId)?.title ?? ''}';

  /// A cached match, scored again: the series' other names or the scoring may have changed since.
  LibraryMatch? _cachedMatch(TrackerId t, int mangaId) {
    final cached = _cache[_cacheKey(t, mangaId)];
    final item = series.firstWhereOrNull((s) => s.id == mangaId);
    if (cached == null || item == null) return null;
    return LibraryMatch.rank(
      [for (final r in cached.results) r.media],
      title: item.title,
      alternatives: item.alternatives(t).take(LibraryMatchItem.alternativeLimit).toList(),
    );
  }

  /// The saved skips; until one is saved here, those the Android update brought from the old app.
  static List<String> _skips(SharedPreferences prefs) =>
      prefs.getStringList(skipsKey) ?? prefs.getStringList('${SharedPreferencesSettingsBackend.prefix}$skipsKey') ?? const [];

  static Future<Set<int>> _skipped(TrackerId t) async {
    final prefs = await SharedPreferences.getInstance();
    final prefix = '${t.id}:';
    return {
      for (final entry in _skips(prefs))
        if (entry.startsWith(prefix)) ?int.tryParse(entry.substring(prefix.length)),
    };
  }

  static Future<void> _saveSkip(bool isSkipped, int mangaId, TrackerId t) async {
    final prefs = await SharedPreferences.getInstance();
    final entries = {..._skips(prefs)};
    final entry = '${t.id}:$mangaId';
    isSkipped ? entries.add(entry) : entries.remove(entry);
    await prefs.setStringList(skipsKey, entries.toList()..sort());
  }
}

extension<T> on Iterable<T> {
  T? firstWhereOrNull(bool Function(T) test) {
    for (final e in this) {
      if (test(e)) return e;
    }
    return null;
  }
}

/// The one store, kept for the app's life (iOS `AppModel.libraryTracking`).
final libraryTrackingStoreProvider = Provider<LibraryTrackingStore>((ref) {
  final store = LibraryTrackingStore(ref);
  ref.onDispose(store.dispose);
  return store;
});
