/// "Track your library" for anime: imports an AniList or MyAnimeList anime list into the media library's Watching /
/// Plan to watch / Completed / On hold / Dropped, matching each entry to an installed source by title (port of
/// `AnimeListImport.swift` and `AnimeListImport+App.swift`).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/media_records.dart';
import '../../data/db/providers.dart';
import '../../data/db/repositories/media_repository.dart';
import '../../domain/media/title_similarity.dart';
import '../../sources/media/media_models.dart';
import '../../sources/media/media_providers.dart';
import '../../sources/media/media_source_manager.dart';
import 'media_tracking_manager.dart';
import 'media_tracking_providers.dart';
import 'tracker_models.dart';
import '../../l10n/l10n.dart';

/// A source's search result for an entry.
class ImportCandidate {
  const ImportCandidate({required this.sourceId, required this.item});
  final int sourceId;
  final MediaItem item;
}

/// Matching an imported tracker entry to a source's search results. Pure, for tests.
abstract final class AnimeImportLogic {
  /// Below this, an entry is listed as unmatched rather than guessed.
  static const threshold = 85;

  /// Results that could be the entry, best first: title score at least [threshold] (the entry's titles against each
  /// item's title and English title) and, when both years are known, a start year within one. Earlier sources win
  /// ties. The MyAnimeList id check comes after, from the source's detail.
  static List<(ImportCandidate, int)> ranked(RemoteEntry entry, List<ImportCandidate> candidates) {
    final scored = <(ImportCandidate, int)>[];
    for (final candidate in candidates) {
      final itemYear = int.tryParse((candidate.item.year ?? '').padRight(4).substring(0, 4).trim());
      final year = entry.year;
      if (year != null && itemYear != null && (year - itemYear).abs() > 1) continue;
      final score = TitleSimilarity.scoreWithAlternatives(
        title: entry.title,
        alternatives: entry.altTitles,
        remoteTitle: candidate.item.title,
        remoteAlternatives: [?candidate.item.englishTitle],
      );
      if (score >= threshold) scored.add((candidate, score));
    }
    // A stable sort, so earlier sources keep winning ties.
    final indexed = [for (var i = 0; i < scored.length; i++) (i, scored[i])];
    indexed.sort((a, b) {
      final byScore = b.$2.$2.compareTo(a.$2.$2);
      return byScore != 0 ? byScore : a.$1.compareTo(b.$1);
    });
    return [for (final e in indexed) e.$2];
  }

  /// Whether the source's MyAnimeList id agrees with the entry's; unknown on either side passes.
  static bool malAgrees(RemoteEntry entry, int? sourceMalId) {
    if (sourceMalId == null || entry.malId == null) return true;
    return sourceMalId == entry.malId;
  }

  /// The external ids an entry carries.
  static Map<String, String> externalIds(RemoteEntry entry) => switch (entry.tracker) {
        MediaTracker.aniList => {'anilist': '${entry.remoteId}', if (entry.malId != null) 'mal': '${entry.malId}'},
        MediaTracker.myAnimeList => {'mal': '${entry.remoteId}'},
        _ => const {},
      };
}

/// What the import needs from the app; the live one searches the installed anime sources and writes the media
/// tables.
abstract class AnimeImportService {
  Future<List<RemoteEntry>> list(MediaTracker tracker);

  /// A media entry already carrying one of the entry's ids.
  Future<int?> existing(RemoteEntry entry);

  /// The installed anime sources, in order.
  Future<List<int>> sources();

  Future<List<MediaItem>> search(int sourceId, String query);

  /// The source detail's MyAnimeList id for a result, null when it gives none.
  Future<int?> malId(int sourceId, String url);

  /// Creates the media entry for a match; returns its id.
  Future<int> create(RemoteEntry entry, ImportCandidate match);

  /// Puts the entry in its library category and saves its tracker row.
  Future<void> link(RemoteEntry entry, int mediaId);
}

sealed class ImportPhase {
  const ImportPhase();
}

class ImportIdle extends ImportPhase {
  const ImportIdle();
}

class ImportLoading extends ImportPhase {
  const ImportLoading();
}

class ImportRunning extends ImportPhase {
  const ImportRunning(this.done, this.total);
  final int done;
  final int total;
}

class ImportFinished extends ImportPhase {
  const ImportFinished();
}

/// Imports an anime list; owned by the app so it keeps going while the page is closed.
class AnimeListImporter extends ChangeNotifier {
  ImportPhase phase = const ImportIdle();
  List<String> added = [];
  int alreadyThere = 0;

  /// Dropped entries, which aren't imported.
  int skippedDropped = 0;
  List<RemoteEntry> unmatched = [];
  String? error;
  bool _cancelled = false;

  bool get isRunning => phase is ImportRunning || phase is ImportLoading;

  void start(MediaTracker tracker, AnimeImportService service) {
    _cancelled = false;
    unawaited(run(tracker, service));
  }

  void cancel() {
    _cancelled = true;
    phase = const ImportFinished();
    notifyListeners();
  }

  Future<void> run(MediaTracker tracker, AnimeImportService service) async {
    phase = const ImportLoading();
    added = [];
    unmatched = [];
    alreadyThere = 0;
    skippedDropped = 0;
    error = null;
    notifyListeners();
    final List<RemoteEntry> entries;
    try {
      entries = await service.list(tracker);
    } on Object catch (e) {
      error = e.toString();
      phase = const ImportIdle();
      notifyListeners();
      return;
    }
    final sources = await service.sources();
    for (var index = 0; index < entries.length; index++) {
      if (_cancelled) break;
      final entry = entries[index];
      phase = ImportRunning(index, entries.length);
      notifyListeners();
      if (entry.status == AnimeStatus.dropped) {
        skippedDropped += 1;
        continue;
      }
      try {
        final existing = await service.existing(entry);
        if (existing != null) {
          await service.link(entry, existing);
          alreadyThere += 1;
          continue;
        }
        final candidates = <ImportCandidate>[];
        for (final sourceId in sources) {
          try {
            final items = await service.search(sourceId, entry.title);
            candidates.addAll(items.take(10).map((item) => ImportCandidate(sourceId: sourceId, item: item)));
          } on Object {
            // A source that fails leaves the others.
          }
        }
        final match = await _verifiedMatch(entry, candidates, service);
        if (match == null) {
          unmatched.add(entry);
          continue;
        }
        final mediaId = await service.create(entry, match);
        await service.link(entry, mediaId);
        added.add(entry.title);
      } on Object {
        unmatched.add(entry);
      }
    }
    phase = const ImportFinished();
    notifyListeners();
  }

  /// The best of the top three results whose MyAnimeList id agrees with the entry's (when both are known).
  Future<ImportCandidate?> _verifiedMatch(
    RemoteEntry entry,
    List<ImportCandidate> candidates,
    AnimeImportService service,
  ) async {
    for (final (candidate, _) in AnimeImportLogic.ranked(entry, candidates).take(3)) {
      final sourceMal = entry.malId == null ? null : await service.malId(candidate.sourceId, candidate.item.url);
      if (AnimeImportLogic.malAgrees(entry, sourceMal)) return candidate;
    }
    return null;
  }
}

/// The live import service over the media tables and the installed anime sources.
class LiveAnimeImportService implements AnimeImportService {
  LiveAnimeImportService({required this.media, required this.tracking, required this.sourceManager});

  final MediaRepository media;
  final MediaTrackingManager tracking;
  final Future<List<InstalledMediaSource>> Function() sourceManager;

  @override
  Future<List<RemoteEntry>> list(MediaTracker tracker) => tracking.service.list(tracker);

  @override
  Future<int?> existing(RemoteEntry entry) async {
    for (final e in AnimeImportLogic.externalIds(entry).entries) {
      final found = media.byExternalId(e.key, e.value);
      if (found.isNotEmpty && found.first.id != null) return found.first.id;
    }
    return null;
  }

  @override
  Future<List<int>> sources() async =>
      [for (final s in await sourceManager()) if (s.description.info.type == 'anime') s.id];

  InstalledMediaSource? _installed(List<InstalledMediaSource> all, int id) => all.where((s) => s.id == id).firstOrNull;

  @override
  Future<List<MediaItem>> search(int sourceId, String query) async {
    final source = _installed(await sourceManager(), sourceId);
    return source == null ? const [] : source.host.search(query);
  }

  @override
  Future<int?> malId(int sourceId, String url) async {
    final source = _installed(await sourceManager(), sourceId);
    if (source == null) return null;
    try {
      return (await source.host.getDetail(url)).malId;
    } on Object {
      return null;
    }
  }

  @override
  Future<int> create(RemoteEntry entry, ImportCandidate match) async {
    final saved = media.networkToLocal(
      MediaRecord(
        kind: MediaKind.anime,
        sourceId: match.sourceId,
        url: match.item.url,
        title: match.item.title,
        thumbnailUrl: match.item.cover ?? entry.cover,
      ),
    );
    final id = saved.id;
    if (id == null) throw TrackerApiError(currentL10n().mediaCouldNotSave(entry.title));
    media.setExternalIds(id, AnimeImportLogic.externalIds(entry));
    return id;
  }

  @override
  Future<void> link(RemoteEntry entry, int mediaId) async {
    final category = categoryId(media, entry.status.libraryCategory);
    final row = media.byId(mediaId);
    if (row?.favorite == true) {
      media.setCategories(mediaId, [category]);
    } else {
      media.setFavorite(mediaId, true, categories: [category]);
    }
    media.saveTrack(entry.record(mediaId));
    tracking.store.update(mediaId, entry.tracker.id, (m) {
      m.remoteUpdatedAt = entry.updatedAt;
      m.lastSyncedAt = DateTime.now().millisecondsSinceEpoch;
      m.airing = entry.airing;
    });
    tracking.bump();
  }

  /// The default status category's id, creating all five defaults when it is missing so the library's first-visit
  /// defaults stay complete and in order.
  static int categoryId(MediaRepository media, String name) {
    const defaults = ['Watching', 'Plan to watch', 'Completed', 'On hold', 'Dropped'];
    var categories = media.categories();
    if (!categories.any((c) => c.name == name)) {
      for (final missing in defaults) {
        if (!categories.any((c) => c.name == missing)) media.createCategory(missing);
      }
      categories = media.categories();
    }
    final found = categories.where((c) => c.name == name).firstOrNull;
    if (found?.id == null) throw TrackerApiError(currentL10n().mediaCouldNotCreateCategory(name));
    return found!.id!;
  }
}

/// The anime import service, once the manager is ready. Override in tests.
final animeImportServiceProvider = FutureProvider<AnimeImportService>((ref) async {
  final manager = await ref.watch(mediaTrackingProvider.future);
  return LiveAnimeImportService(
    media: ref.watch(mediaRepositoryProvider),
    tracking: manager,
    sourceManager: () async {
      final sources = await ref.read(mediaSourceManagerProvider.future);
      return sources.installedSources();
    },
  );
});

/// The importer, kept alive so it goes on while the page is closed.
final animeListImporterProvider = Provider<AnimeListImporter>((ref) {
  final importer = AnimeListImporter();
  ref.onDispose(importer.dispose);
  return importer;
});
