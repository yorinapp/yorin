/// Providers of the AniList catalog, the anime sources, the matcher and the library links.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/media_records.dart';
import '../../../data/db/providers.dart';
import '../../../sources/media/media_providers.dart';
import 'anilist_client.dart';
import 'catalog_matcher.dart';
import 'catalog_models.dart';
import 'media_store.dart';
import '../../../l10n/l10n.dart';

/// The AniList client. Tests override it with a stub transport and a memory cache.
final aniListClientProvider = Provider<AniListCatalogClient>(
  (ref) => AniListCatalogClient(
    cache: FileCatalogCache(Directory('${Directory.systemTemp.path}/anilist-catalog')),
  ),
);

/// The installed media sources of one type (`anime`, `movie`, `tv`), loaded and ready to search.
final installedSourcesOfTypeProvider = Provider.family<List<MatchableSource>, String>((ref, type) {
  final installed = ref.watch(installedMediaSourcesProvider).value ?? const [];
  return [
    for (final s in installed)
      if (s.description.info.type == type || s.entry.types.contains(type))
        MatchableSource(
          id: s.id,
          name: s.entry.name,
          host: s.host,
          iconUrl: s.entry.iconUrl?.toString(),
          isAniyomi: s.description.format == 'aniyomi',
        ),
  ];
});

final animeSourcesProvider = Provider<List<MatchableSource>>((ref) => ref.watch(installedSourcesOfTypeProvider('anime')));

final catalogMatcherProvider = Provider<CatalogMatcher>(
  (ref) => CatalogMatcher(repository: ref.watch(mediaRepositoryProvider), sources: ref.watch(animeSourcesProvider)),
);

/// The AniList titles that are in the Anime library and the ones tracked.
class LibraryLinks {
  const LibraryLinks({this.inLibrary = const {}, this.tracked = const {}});

  /// AniList id -> media id.
  final Map<int, int> inLibrary;

  /// AniList ids with a tracker entry.
  final Set<int> tracked;
}

/// What Discover picks "Because you watched" from.
class DiscoverSeed {
  const DiscoverSeed({required this.anilistId, required this.title});
  final int anilistId;
  final String title;

  @override
  bool operator ==(Object other) => other is DiscoverSeed && other.anilistId == anilistId;

  @override
  int get hashCode => anilistId.hashCode;
}

abstract final class DiscoverSeeds {
  static const highScore = 8.0;

  /// Finished titles and ones scored 8 or more, newest activity first.
  static List<DiscoverSeed> pick(
    List<({int mediaId, String title, int seen, int total, int lastSeen, int dateAdded})> entries, {
    required Map<int, int> anilistIds,
    required Map<int, double> scores,
    int limit = 3,
  }) {
    final kept = [
      for (final e in entries)
        if (anilistIds[e.mediaId] != null &&
            ((e.total > 0 && e.seen >= e.total) || (scores[e.mediaId] ?? 0) >= highScore))
          e,
    ]..sort((a, b) => (b.lastSeen > b.dateAdded ? b.lastSeen : b.dateAdded)
        .compareTo(a.lastSeen > a.dateAdded ? a.lastSeen : a.dateAdded));
    return [for (final e in kept.take(limit)) DiscoverSeed(anilistId: anilistIds[e.mediaId]!, title: e.title)];
  }
}

/// AniList ids of the Anime library, linked to catalog entries.
final catalogLibraryProvider = Provider<({LibraryLinks links, List<DiscoverSeed> seeds})>((ref) {
  final library = ref.watch(mediaLibraryProvider).value ?? const [];
  final repo = ref.watch(mediaRepositoryProvider);
  final anime = [for (final l in library) if (l.media.kind == MediaKind.anime) l];
  final byMedia = repo.externalIdsFor(MediaExternalProvider.anilist);
  final ids = <int, int>{};
  for (final l in anime) {
    final anilist = int.tryParse(byMedia[l.id] ?? '');
    if (anilist != null) ids[l.id] = anilist;
  }
  final links = LibraryLinks(
    inLibrary: {for (final e in ids.entries) e.value: e.key},
    tracked: {
      for (final tracker in const [1, 2])
        for (final t in repo.tracksOn(tracker))
          if (ids.containsKey(t.mediaId)) ids[t.mediaId]!,
    },
  );
  final scores = <int, double>{};
  for (final tracker in const [1, 2, 3]) {
    for (final t in repo.tracksOn(tracker)) {
      final score = t.score > 10 ? t.score / 10 : t.score;
      if (score > (scores[t.mediaId] ?? 0)) scores[t.mediaId] = score.toDouble();
    }
  }
  final seeds = DiscoverSeeds.pick(
    [
      for (final l in anime)
        (
          mediaId: l.id,
          title: l.media.title,
          seen: l.seen,
          total: l.totalEpisodes,
          lastSeen: l.lastSeen,
          dateAdded: l.media.dateAdded,
        ),
    ],
    anilistIds: ids,
    scores: scores,
  );
  return (links: links, seeds: seeds);
});

enum PlanResult {
  added,
  addedOnAniList,
  already,
  notFound;

  String message(String title, [L10n? l10n]) => switch (this) {
        PlanResult.added => (l10n ?? currentL10n()).mediaPlanAdded(title),
        PlanResult.addedOnAniList => (l10n ?? currentL10n()).mediaPlanAddedOnAniList(title),
        PlanResult.already => (l10n ?? currentL10n()).mediaPlanAlready(title),
        PlanResult.notFound => (l10n ?? currentL10n()).mediaPlanNotFound(title),
      };
}

/// Plans a catalog title on AniList when no source has it (needs the logged-in tracker; the tracking feature
/// overrides this). Returns false when it can't.
typedef AniListPlanner = Future<bool> Function(CatalogMedia media);

final aniListPlannerProvider = Provider<AniListPlanner>((ref) => (media) async => false);

/// Adds a catalog title to the Anime library as Plan to watch: the matched source's title, with the AniList ids.
Future<PlanResult> addToPlanToWatch(WidgetRef ref, CatalogMedia catalog) async {
  final links = ref.read(catalogLibraryProvider).links;
  if (links.inLibrary[catalog.id] != null) return PlanResult.already;
  final matcher = ref.read(catalogMatcherProvider);
  final match = await matcher.match(catalog);
  final repo = ref.read(mediaRepositoryProvider);
  if (match != null) {
    final source = ref.read(animeSourcesProvider).where((s) => s.id == match.sourceId).firstOrNull;
    if (source == null) return PlanResult.notFound;
    try {
      final (fresh, episodes) = await MediaStore.fetch(source.host, match.url);
      final stored = MediaStore.store(repo, fresh, episodes, match.target);
      final id = stored.media.id;
      if (id == null) return PlanResult.notFound;
      repo.setExternalIds(id, {
        MediaExternalProvider.anilist: '${catalog.id}',
        if (catalog.idMal != null) MediaExternalProvider.mal: '${catalog.idMal}',
      });
      repo.setFavorite(id, true);
      return PlanResult.added;
    } on Object {
      return PlanResult.notFound;
    }
  }
  return await ref.read(aniListPlannerProvider)(catalog) ? PlanResult.addedOnAniList : PlanResult.notFound;
}
