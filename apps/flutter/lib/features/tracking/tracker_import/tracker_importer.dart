/// Settings › Library › "Import from trackers" (iOS `Tracking/TrackerImporter.swift`): loads every signed-in tracker's
/// lists (AniList and MyAnimeList manga and anime, Trakt and Simkl movies and shows), shows a preview, then adds what's
/// missing to the library: manga from the first source (pinned first) with a good title match, anime as AniList-backed
/// titles, movies and shows as Stremio items, each in its status category and linked to the tracker. Nothing already
/// there is removed or moved. It keeps going while the page is closed.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/media_records.dart';
import '../../../data/db/providers.dart';
import '../../../data/db/records.dart';
import '../../../data/tracking/clients/anilist.dart';
import '../../../data/tracking/clients/myanimelist.dart';
import '../../../data/tracking/tracker_id.dart';
import '../../../data/tracking/tracking_manager.dart';
import '../../../domain/manga.dart';
import '../../../domain/media/title_similarity.dart';
import '../../../l10n/l10n.dart';
import '../../../sources/manga_source.dart';
import '../../media_show/catalog/catalog_providers.dart';
import '../../media_show/detail/anilist_title.dart';
import '../../media_tracking/anime_list_import.dart' show AnimeImportLogic, LiveAnimeImportService;
import '../../media_tracking/media_tracking_manager.dart';
import '../../media_tracking/media_tracking_providers.dart';
import '../../media_tracking/tracker_models.dart';
import '../../media_tracking/tv_list_import.dart';
import '../../search/global_search_model.dart' show searchableSources;
import '../../search/search_preferences.dart';
import 'tracker_import_logic.dart';

sealed class TrackerImportPhase {
  const TrackerImportPhase();
}

class TrackerImportIdle extends TrackerImportPhase {
  const TrackerImportIdle();
}

class TrackerImportLoading extends TrackerImportPhase {
  const TrackerImportLoading();
}

class TrackerImportPreview extends TrackerImportPhase {
  const TrackerImportPreview();
}

class TrackerImportImporting extends TrackerImportPhase {
  const TrackerImportImporting(this.done, this.total);
  final int done;
  final int total;
}

class TrackerImportFinished extends TrackerImportPhase {
  const TrackerImportFinished();
}

/// What an item imports.
sealed class TrackerImportPayload {
  const TrackerImportPayload();
}

class MangaImportPayload extends TrackerImportPayload {
  const MangaImportPayload(this.track);
  final TrackRecord track;
}

class AnimeImportPayload extends TrackerImportPayload {
  const AnimeImportPayload(this.remote);
  final RemoteEntry remote;
}

class TvImportPayload extends TrackerImportPayload {
  const TvImportPayload(this.item);
  final TvImportItem item;
}

class TrackerImportItem {
  const TrackerImportItem(this.entry, this.payload);
  final TrackerImportEntry entry;
  final TrackerImportPayload payload;
  String get id => entry.id;
}

class TrackerImportOutcome {
  const TrackerImportOutcome(this.title, this.kind);
  final String title;
  final TrackerImportKind kind;
}

enum _Result { added, linked, alreadyThere, notFound }

/// The trackers that have lists to import, in this order (AniList first wins duplicates).
enum TrackerImportSource {
  aniList('AniList'),
  myAnimeList('MyAnimeList'),
  trakt('Trakt'),
  simkl('Simkl');

  const TrackerImportSource(this.title);
  final String title;
}

class TrackerImporter extends ChangeNotifier {
  TrackerImporter(this._ref);

  final Ref _ref;

  /// At most this many sources are searched for one manga.
  static const sourceLimit = 10;

  TrackerImportPhase phase = const TrackerImportIdle();
  List<TrackerImportItem> items = [];

  /// The status lists chosen per kind.
  Map<TrackerImportKind, Set<TrackerImportStatus>> chosen = {};
  String current = '';
  List<TrackerImportOutcome> added = [];
  List<TrackerImportOutcome> linked = [];
  List<TrackerImportOutcome> notFound = [];
  int alreadyThere = 0;
  List<String> errors = [];
  int _run = 0;

  bool get isRunning => phase is TrackerImportImporting || phase is TrackerImportLoading;

  Map<TrackerImportKind, Map<TrackerImportStatus, int>> get counts =>
      TrackerImport.counts(TrackerImport.deduplicated([for (final i in items) i.entry]));

  /// The entries the current choice imports, one per title.
  List<TrackerImportItem> get selection {
    final byId = <String, TrackerImportItem>{};
    for (final i in items) {
      byId.putIfAbsent(i.id, () => i);
    }
    final picked = [for (final i in items) if (chosen[i.entry.kind]?.contains(i.entry.status) == true) i.entry];
    return [for (final e in TrackerImport.deduplicated(picked)) ?byId[e.id]];
  }

  void setChosen(TrackerImportKind kind, TrackerImportStatus status, bool on) {
    final set = chosen.putIfAbsent(kind, () => {});
    on ? set.add(status) : set.remove(status);
    notifyListeners();
  }

  void reset() {
    _run++;
    phase = const TrackerImportIdle();
    items = [];
    errors = [];
    notifyListeners();
  }

  void cancel() {
    _run++;
    phase = items.isEmpty ? const TrackerImportIdle() : const TrackerImportFinished();
    notifyListeners();
  }

  // Logins.

  MediaTrackingManager? get _media => _ref.read(mediaTrackingManagerProvider);

  bool _mangaLoggedIn(TrackerId id) => _ref.read(trackingManagerProvider.notifier).isLoggedIn(id);

  bool _mediaLoggedIn(MediaTracker tracker) => _media?.service.isLoggedIn(tracker) ?? false;

  bool isLoggedIn(TrackerImportSource source) => switch (source) {
    TrackerImportSource.aniList => _mangaLoggedIn(TrackerId.aniList) || _mediaLoggedIn(MediaTracker.aniList),
    TrackerImportSource.myAnimeList => _mangaLoggedIn(TrackerId.myAnimeList) || _mediaLoggedIn(MediaTracker.myAnimeList),
    TrackerImportSource.trakt => _mediaLoggedIn(MediaTracker.trakt),
    TrackerImportSource.simkl => _mediaLoggedIn(MediaTracker.simkl),
  };

  List<TrackerImportSource> get trackers => [for (final t in TrackerImportSource.values) if (isLoggedIn(t)) t];

  // Loading.

  Future<void> load() async {
    final run = ++_run;
    phase = const TrackerImportLoading();
    items = [];
    errors = [];
    notifyListeners();
    final loaded = <TrackerImportItem>[];
    for (final tracker in trackers) {
      if (run != _run) return;
      current = tracker.title;
      notifyListeners();
      loaded.addAll(await _lists(tracker));
    }
    if (run != _run) return;
    items = loaded;
    chosen = {
      for (final kind in TrackerImportKind.values)
        kind: {for (final s in TrackerImportStatus.values) if (s != TrackerImportStatus.dropped) s},
    };
    phase = loaded.isEmpty ? const TrackerImportIdle() : const TrackerImportPreview();
    if (loaded.isEmpty && errors.isEmpty) errors.add(currentL10n().trackingImportListsEmpty);
    notifyListeners();
  }

  Future<List<TrackerImportItem>> _lists(TrackerImportSource tracker) async {
    final result = <TrackerImportItem>[];
    Future<void> attempt(String what, Future<List<TrackerImportItem>> Function() load) async {
      try {
        result.addAll(await load());
      } catch (error) {
        final l10n = currentL10n();
        errors.add(switch (what) {
          'manga' => l10n.trackingImportErrorManga(tracker.title, '$error'),
          'anime' => l10n.trackingImportErrorAnime(tracker.title, '$error'),
          _ => l10n.trackingImportErrorList(tracker.title, '$error'),
        });
      }
    }

    switch (tracker) {
      case TrackerImportSource.aniList || TrackerImportSource.myAnimeList:
        final aniList = tracker == TrackerImportSource.aniList;
        final mangaId = aniList ? TrackerId.aniList : TrackerId.myAnimeList;
        if (_mangaLoggedIn(mangaId)) {
          await attempt('manga', () async {
            final client = _ref.read(trackingManagerProvider.notifier).client(mangaId);
            final list = aniList
                ? await (client as AniListClient).mangaList()
                : await (client as MyAnimeListClient).mangaList();
            return [
              for (final row in list)
                if ((aniList
                        ? TrackerImportStatus.fromAniList(row.status)
                        : TrackerImportStatus.fromMyAnimeList(row.status))
                    case final status?)
                  TrackerImportItem(
                    TrackerImportEntry(
                      tracker: mangaId.id,
                      kind: TrackerImportKind.manga,
                      remoteId: row.media.id,
                      title: row.media.title,
                      altTitles: row.media.altTitles,
                      status: status,
                      progress: row.track.lastChapterRead.toInt(),
                      year: row.media.year,
                    ),
                    MangaImportPayload(row.track),
                  ),
            ];
          });
        }
        final media = aniList ? MediaTracker.aniList : MediaTracker.myAnimeList;
        if (_mediaLoggedIn(media)) {
          await attempt('anime', () async {
            final remote = await _media!.service.list(media);
            return [
              for (final r in remote)
                TrackerImportItem(
                  TrackerImportEntry(
                    tracker: media.id,
                    kind: TrackerImportKind.anime,
                    remoteId: r.remoteId,
                    title: r.title,
                    altTitles: r.altTitles,
                    status: TrackerImportStatus.fromAnime(r.status),
                    progress: r.progress,
                    year: r.year,
                  ),
                  AnimeImportPayload(r),
                ),
            ];
          });
        }
      case TrackerImportSource.trakt || TrackerImportSource.simkl:
        await attempt('list', () async {
          final media = tracker == TrackerImportSource.trakt ? MediaTracker.trakt : MediaTracker.simkl;
          final (found, _) = await TvListImporter.items(
            media,
            trakt: await _ref.read(traktClientProvider.future),
            simkl: await _ref.read(simklClientProvider.future),
          );
          return [
            for (final item in found)
              TrackerImportItem(
                TrackerImportEntry(
                  tracker: media.id,
                  kind: item.kind == MediaKind.movie ? TrackerImportKind.movie : TrackerImportKind.show,
                  remoteId: item.remoteId,
                  title: item.title,
                  status: TrackerImportStatus.fromAnime(item.status),
                ),
                TvImportPayload(item),
              ),
          ];
        });
    }
    return result;
  }

  // Importing.

  void start() {
    final picked = selection;
    if (picked.isEmpty) return;
    final run = ++_run;
    added = [];
    linked = [];
    notFound = [];
    alreadyThere = 0;
    errors = [];
    phase = TrackerImportImporting(0, picked.length);
    notifyListeners();
    unawaited(_runImport(picked, run));
  }

  Future<void> _runImport(List<TrackerImportItem> picked, int run) async {
    final context = _MangaContext.load(_ref);
    final pull = <int>[];
    for (var index = 0; index < picked.length; index++) {
      if (run != _run) break;
      final item = picked[index];
      phase = TrackerImportImporting(index, picked.length);
      current = item.entry.title;
      notifyListeners();
      final outcome = TrackerImportOutcome(item.entry.title, item.entry.kind);
      _Result result;
      try {
        result = switch (item.payload) {
          MangaImportPayload(:final track) => await _importManga(item.entry, track, context, run),
          AnimeImportPayload(:final remote) => await _importAnime(remote),
          TvImportPayload(item: final tv) => _importTv(tv, pull),
        };
      } catch (_) {
        result = _Result.notFound;
      }
      switch (result) {
        case _Result.added:
          added.add(outcome);
        case _Result.linked:
          linked.add(outcome);
        case _Result.alreadyThere:
          alreadyThere++;
        case _Result.notFound:
          notFound.add(outcome);
      }
    }
    if (run == _run) phase = const TrackerImportFinished();
    notifyListeners();
    _media?.bump();
    for (final mediaId in pull) {
      await _media?.pull(mediaId, interactive: false, force: true);
    }
  }

  // Manga.

  Future<_Result> _importManga(TrackerImportEntry entry, TrackRecord track, _MangaContext context, int run) async {
    if (context.tracked.containsKey('${track.syncId}-${track.mediaId}')) return _Result.alreadyThere;
    for (final item in context.library) {
      final id = item.manga.id!;
      if (TrackerImport.matchesLibraryTitle(entry, item.manga.title, context.altTitles[id] ?? const [])) {
        if (context.trackers[id]?.contains(track.syncId) == true) return _Result.alreadyThere;
        return _link(track, id, entry.progress) ? _Result.linked : _Result.notFound;
      }
    }
    final found = await _findManga(entry, context.sources, run);
    if (found == null) return _Result.notFound;
    final (source, sourceManga) = found;
    final mangas = _ref.read(mangaRepositoryProvider);
    var record = mangas.networkToLocal(sourceManga, source.id);
    final mangaId = record.id;
    if (mangaId == null) return _Result.notFound;
    if (record.favorite) {
      if (_ref.read(trackRepositoryProvider).tracksOf(mangaId).any((t) => t.syncId == track.syncId)) {
        return _Result.alreadyThere;
      }
      return _link(track, mangaId, entry.progress) ? _Result.linked : _Result.notFound;
    }
    final category = _mangaCategory(entry.status.category(TrackerImportKind.manga));
    mangas.setFavorite(mangaId, true, categories: [category]);
    _ref.read(trackRepositoryProvider).save(track.copyWith(mangaId: mangaId));
    try {
      if (!record.initialized) {
        final details = await source.details(record.sourceManga);
        record = mangas.updateDetails(mangaId, details) ?? record;
      }
      final chapters = await source.chapters(record.sourceManga);
      if (chapters.isNotEmpty) _ref.read(chapterRepositoryProvider).syncChapters(chapters, record);
    } catch (_) {
      // The details page fetches them later.
    }
    _markProgress(mangaId, entry.progress);
    return _Result.added;
  }

  /// Links a library series to its tracker entry and marks read what the tracker has read.
  bool _link(TrackRecord track, int mangaId, int progress) {
    try {
      _ref.read(trackRepositoryProvider).save(track.copyWith(mangaId: mangaId));
    } catch (_) {
      return false;
    }
    _markProgress(mangaId, progress);
    return true;
  }

  void _markProgress(int mangaId, int progress) {
    final chapters = _ref.read(chapterRepositoryProvider).chaptersOf(mangaId);
    final ids = TrackerImport.chaptersToMarkRead(
      [for (final c in chapters) if (c.id != null) (id: c.id!, number: c.chapterNumber, read: c.read)],
      progress,
    );
    if (ids.isNotEmpty) _ref.read(chapterRepositoryProvider).setRead(ids, true);
  }

  /// The first source, in order, whose search has a good match: its best result.
  Future<(MangaSource, SourceManga)?> _findManga(TrackerImportEntry entry, List<MangaSource> sources, int run) async {
    for (final (index, source) in sources.take(sourceLimit).indexed) {
      if (run != _run) return null;
      final MangasPage page;
      try {
        page = await source.search(entry.title, 1);
      } catch (_) {
        continue;
      }
      final mangas = page.mangas.take(20).toList();
      final candidates = [
        for (final (offset, manga) in mangas.indexed)
          TrackerImportCandidate(
            sourceIndex: index,
            title: manga.title,
            altTitles: TitleSimilarity.alternativeTitles(manga.description),
            key: '$offset',
          ),
      ];
      final best = TrackerImport.bestMatch(entry, candidates);
      if (best != null) return (source, mangas[int.parse(best.key)]);
    }
    return null;
  }

  int _mangaCategory(String name) {
    final categories = _ref.read(categoryRepositoryProvider);
    for (final c in categories.all()) {
      if (c.name == name && c.id != null) return c.id!;
    }
    final created = categories.create(name);
    return created.id ?? (throw StateError("Couldn't create the $name category."));
  }

  // Anime.

  Future<_Result> _importAnime(RemoteEntry remote) async {
    final media = _ref.read(mediaRepositoryProvider);
    for (final e in AnimeImportLogic.externalIds(remote).entries) {
      final found = media.byExternalId(e.key, e.value);
      if (found.isNotEmpty && found.first.id != null) return _linkAnime(remote, found.first.id!);
    }
    int? anilistId = remote.tracker == MediaTracker.aniList ? remote.remoteId : null;
    if (anilistId == null) {
      final mal = remote.malId ?? remote.remoteId;
      final found = await _ref.read(aniListClientProvider).search(remote.title, adult: true);
      anilistId = found.where((m) => m.idMal == mal).firstOrNull?.id;
    }
    if (anilistId == null) return _Result.notFound;
    final stored = media.networkToLocal(
      MediaRecord(
        kind: MediaKind.anime,
        sourceId: AniListTitle.sourceId,
        url: AniListTitle.url(anilistId),
        title: remote.title,
        thumbnailUrl: remote.cover,
      ),
    );
    final mediaId = stored.id;
    if (mediaId == null) return _Result.notFound;
    media.setExternalIds(mediaId, {...AnimeImportLogic.externalIds(remote), 'anilist': '$anilistId'});
    if (stored.favorite) return _linkAnime(remote, mediaId);
    final category = LiveAnimeImportService.categoryId(media, remote.status.libraryCategory);
    media.setFavorite(mediaId, true, categories: [category]);
    _saveAnimeTrack(remote, mediaId);
    return _Result.added;
  }

  /// Links an anime already in the library, leaving its category alone.
  _Result _linkAnime(RemoteEntry remote, int mediaId) {
    final media = _ref.read(mediaRepositoryProvider);
    if (media.tracksOf(mediaId).any((t) => t.trackerId == remote.tracker.id)) return _Result.alreadyThere;
    if (media.byId(mediaId)?.favorite != true) {
      final category = LiveAnimeImportService.categoryId(media, remote.status.libraryCategory);
      media.setFavorite(mediaId, true, categories: [category]);
    }
    _saveAnimeTrack(remote, mediaId);
    return _Result.linked;
  }

  void _saveAnimeTrack(RemoteEntry remote, int mediaId) {
    _ref.read(mediaRepositoryProvider).saveTrack(remote.record(mediaId));
    _media?.store.update(mediaId, remote.tracker.id, (m) {
      m.remoteUpdatedAt = remote.updatedAt;
      m.lastSyncedAt = DateTime.now().millisecondsSinceEpoch;
      m.airing = remote.airing;
    });
  }

  // Movies and shows.

  _Result _importTv(TvImportItem item, List<int> pull) {
    final media = _ref.read(mediaRepositoryProvider);
    var wasTracked = false;
    for (final prior in media.byExternalId('imdb', item.imdbId)) {
      if (prior.favorite && prior.id != null) {
        wasTracked = media.tracksOf(prior.id!).any((t) => t.trackerId == item.tracker.id);
        break;
      }
    }
    final result = TvListImporter.add(item, media, (id, tracker) => _media?.markSynced(id, tracker.id));
    if (result == null) return _Result.notFound;
    final (mediaId, existed) = result;
    if (existed) {
      if (!wasTracked) pull.add(mediaId);
      return wasTracked ? _Result.alreadyThere : _Result.linked;
    }
    try {
      media.setCategories(mediaId, [LiveAnimeImportService.categoryId(media, item.status.libraryCategory)]);
    } catch (_) {}
    pull.add(mediaId);
    return _Result.added;
  }
}

/// The library and sources, read once per run.
class _MangaContext {
  _MangaContext({
    required this.library,
    required this.altTitles,
    required this.tracked,
    required this.trackers,
    required this.sources,
  });

  final List<({MangaRecord manga})> library;
  final Map<int, List<String>> altTitles;

  /// "tracker-remoteID" → manga id.
  final Map<String, int> tracked;
  final Map<int, Set<int>> trackers;
  final List<MangaSource> sources;

  static _MangaContext load(Ref ref) {
    final library = [for (final l in ref.read(mangaRepositoryProvider).library()) if (l.manga.id != null) (manga: l.manga)];
    final tracks = ref.read(trackRepositoryProvider);
    final tracked = <String, int>{};
    final trackers = <int, Set<int>>{};
    for (final item in library) {
      final id = item.manga.id!;
      for (final t in tracks.tracksOf(id)) {
        tracked['${t.syncId}-${t.mediaId}'] = id;
        (trackers[id] ??= {}).add(t.syncId);
      }
    }
    final preferences = ref.read(searchPreferencesProvider);
    final sources = searchableSources(
      ref.read(sourcesProvider),
      pinned: preferences.pinned,
      hidden: preferences.hidden,
      languages: preferences.languages,
      onlyPinned: preferences.onlyPinned,
    );
    return _MangaContext(
      library: library,
      altTitles: {for (final l in library) l.manga.id!: TitleSimilarity.alternativeTitles(l.manga.description)},
      tracked: tracked,
      trackers: trackers,
      sources: sources,
    );
  }
}

/// The importer, kept alive so it goes on while the page is closed.
final trackerImporterProvider = Provider<TrackerImporter>((ref) {
  final importer = TrackerImporter(ref);
  ref.onDispose(importer.dispose);
  return importer;
});
