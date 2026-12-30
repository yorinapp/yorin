/// Where to watch an anime beyond its own source (ports of `App/Media/AnimeSourceMatch.swift`,
/// `MediaPlaybackBuilder.animeIDs` in `App/MediaDownloads/MediaPlaybackOffline.swift` and `StreamJobs.anime` in
/// `App/Media/Stremio/StreamJobs.swift`, `docs/anime-match.md`, `docs/stremio-anime.md`):
///
/// - the ids an anime episode is asked by (Kitsu, MAL, IMDb for the add-ons; TMDB for the plugins), identifying a title
///   with no ids through AniList by its name first;
/// - the "Add-ons & plugins" row's live jobs: each add-on that answers anime ids, then each plugin;
/// - another installed source's entry for the title: AniList identifies it and the source's entry is matched
///   automatically, or the user picks from the source's own search when AniList can't help.
library;

import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../data/db/media_records.dart';
import '../../data/db/providers.dart' show mediaRepositoryProvider;
import '../../domain/media/media.dart' hide StreamProvider;
import '../../sources/media/hayase_offers.dart';
import '../../sources/media/media_models.dart';
import '../../sources/media/media_providers.dart' show mediaSourceManagerProvider;
import '../../sources/media/media_source_manager.dart' show InstalledMediaSource;
import '../../sources/media/media_source_host.dart';
import '../media_providers/core/nuvio_manifest.dart';
import '../media_providers/core/skystream.dart';
import '../media_providers/core/stremio_streams.dart';
import '../media_providers/nuvio_plugins.dart';
import '../media_providers/providers.dart';
import '../media_show/catalog/catalog_matcher.dart';
import '../media_show/catalog/catalog_models.dart';
import '../media_show/catalog/catalog_providers.dart';
import '../media_show/catalog/media_store.dart';
import '../media_show/detail/anilist_title.dart' show AniListTitle;
import '../media_show/detail/media_detail_parts.dart' show rankAniListMatches;
import '../media_tracking/media_tracking_providers.dart';
import '../stremio/core/anime_stremio.dart';
import '../stremio/core/stremio_addons.dart' show StremioAddonRef;
import '../stremio/core/stremio_models.dart' show StremioRef;
import '../stremio/data/kitsu_mapping_client.dart';
import '../stremio/data/stremio_hub.dart';
import 'stream_jobs.dart';
import 'stream_lookup.dart';
import '../../l10n/l10n.dart';

/// `ref.read` of a `Ref` or a `WidgetRef`.
typedef ProviderReader = T Function<T>(ProviderListenable<T> provider);

/// The anime ids an add-on is asked by, in order (`docs/streaming-reliability.md`, "Timeouts"): every ref it answers,
/// most specific first, so a ref with no streams moves on to the next.
abstract final class AnimeRefOrder {
  static List<StremioRef> answered(StremioAddonRef addon, List<StremioRef> refs) => [
    for (final ref in refs)
      if (AnimeStremioBridge.firstAnswered(addon, [ref]) != null) ref,
  ];
}

/// What an anime episode is asked by (iOS `AnimeLookupIDs`).
class AnimeLookupIds {
  const AnimeLookupIds({required this.refs, this.pluginRequest, this.imdb});

  /// The Stremio video ids the add-ons take, most specific first.
  final List<StremioRef> refs;

  /// The plugins' request when ani.zip maps the entry to TMDB.
  final NuvioStreamRequest? pluginRequest;
  final String? imdb;
}

/// What AniList said about a title, and its entry when it knew it (iOS `AnimeSourceMatch.Basis`).
class AnimeSourceBasis {
  const AnimeSourceBasis({required this.basis, this.catalog});

  final AnimeMatchBasis basis;
  final CatalogMedia? catalog;
}

abstract final class AnimeSourceMatch {
  /// AniList's entries this launch, by id; a failed lookup is not remembered.
  static final _entries = <int, CatalogMedia>{};
  static const lookupTimeout = Duration(seconds: 10);

  /// The entry for [anilistId], else AniList's confident search result for [title].
  static Future<AnimeSourceBasis> basis(ProviderReader read, {int? anilistId, required String title}) async {
    CatalogMedia? catalog;
    try {
      catalog = await _entry(read, anilistId, title).timeout(lookupTimeout);
    } on Object {
      return const AnimeSourceBasis(basis: AnimeMatchUnavailable());
    }
    if (catalog == null) return const AnimeSourceBasis(basis: AnimeMatchUnknown());
    _entries[catalog.id] = catalog;
    return AnimeSourceBasis(basis: AnimeMatchFromAniList(CatalogMatchScoring.identity(catalog)), catalog: catalog);
  }

  static Future<CatalogMedia?> _entry(ProviderReader read, int? anilistId, String title) async {
    final client = read(aniListClientProvider);
    if (anilistId != null) return _entries[anilistId] ?? await client.media(anilistId);
    final text = TitleSimilarity.searchableMainTitle(title);
    if (text.isEmpty) return null;
    final found = await client.search(text);
    final best = rankAniListMatches(found, [title]).firstOrNull;
    return best != null && best.score >= AnimeMatch.accept ? best.media : null;
  }

  /// The source's entry for the title: the one remembered for it (picked by hand or matched before), else a fresh
  /// automatic match, which is remembered. Null when the source has no confident match.
  static Future<CatalogMatch?> match(ProviderReader read, CatalogMedia catalog, int sourceId, {required String sourceName}) async {
    final repository = read(mediaRepositoryProvider);
    final saved = repository.mappings(CatalogMatcher.provider, '${catalog.id}').where((r) => r.sourceId == sourceId).firstOrNull;
    if (saved != null) {
      return CatalogMatch(sourceId: sourceId, sourceName: sourceName, url: saved.url, title: catalog.title, cover: catalog.cover);
    }
    final found = await read(catalogMatcherProvider).matchOn(catalog, sourceId);
    if (found == null) return null;
    repository.saveMapping(MediaMappingRecord(
      catalogProvider: CatalogMatcher.provider,
      catalogId: '${catalog.id}',
      sourceId: sourceId,
      url: found.url,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    ));
    return found;
  }

  /// "Not right? Choose another": the user's pick wins over every automatic match from now on.
  static void choose(ProviderReader read, CatalogMedia catalog, int sourceId, String url) =>
      read(catalogMatcherProvider).choose(catalog, sourceId, url);

  /// The source's own search results for [query], best score first when AniList knew the title.
  static Future<List<MediaItem>> search(MediaSourceHost host, String query, CatalogMedia? catalog) async {
    final found = await host.search(query);
    if (catalog == null) return found;
    final ranked = AnimeMatch.rank(CatalogMatchScoring.identity(catalog), [for (final i in found) CatalogMatchScoring.candidate(i)]);
    return [
      for (final r in ranked) ?found.where((i) => i.url == r.candidate.url).firstOrNull,
    ];
  }
}

/// What an anime episode is asked by (iOS `MediaPlaybackBuilder.animeIDs`): the Stremio video ids the add-ons take
/// (Kitsu, MAL, IMDb) and, when ani.zip maps the entry to TMDB, the plugins' request. [anilistId], the AniList id of the
/// season the page is on, wins over the stored one (Kitsu ids are per season). A title with no anime id at all (opened
/// from a source's search) is identified by AniList from its [title] first, and the ids found are saved on it; when
/// AniList is unavailable or unsure, nothing is asked. Null with no id at all.
Future<AnimeLookupIds?> animeLookupIds(
  ProviderReader read, {
  required int? mediaId,
  required double number,
  required bool movie,
  int? anilistId,
  int? seasonEpisode,
  String? title,
}) async {
  final tracking = await read(mediaTrackingProvider.future);
  final repository = read(mediaRepositoryProvider);
  var ids = <String, String>{};
  if (mediaId != null) ids = {...await tracking.externalIds(mediaId)};
  var anilist = anilistId ?? int.tryParse(ids['anilist'] ?? '');
  CatalogMedia? identified;
  if (anilist == null && ids['mal'] == null && ids['kitsu'] == null && ids['imdb'] == null && (title ?? '').isNotEmpty) {
    final catalog = (await AnimeSourceMatch.basis(read, title: title!)).catalog;
    if (catalog != null) {
      identified = catalog;
      anilist = catalog.id;
      final found = {'anilist': '${catalog.id}', if (catalog.idMal != null) 'mal': '${catalog.idMal}'};
      ids = {...found, ...ids};
      if (mediaId != null) repository.setExternalIds(mediaId, found);
    }
  }
  if (anilist == null && ids['mal'] == null && ids['kitsu'] == null && ids['imdb'] == null) return null;
  final mal = int.tryParse(ids['mal'] ?? '');
  // ani.zip by the season's own AniList id when the page knows it (its TMDB id and TVDB numbering are that season's),
  // or by the one AniList just identified.
  final byId = anilistId ?? (identified == null ? null : anilist);
  final mappings = byId != null
      ? await tracking.service.mappings({'anilist': '$byId'})
      : (mediaId != null ? await tracking.mappings(mediaId, ids: ids) : null);
  final all = {...?mappings?.ids, ...ids};
  final kitsu = await read(kitsuMappingClientProvider).entry(anilist: anilist, mal: mal);
  // Last resort when AniList identified it but neither Kitsu nor ani.zip map it: Cinemeta's search, accepted only on
  // the exact title and year.
  if (identified != null && kitsu == null && all['kitsu'] == null && all['imdb'] == null) {
    final imdb = await _cinemetaImdb(read, identified, movie: movie);
    if (imdb != null) {
      all['imdb'] = imdb;
      if (mediaId != null) repository.setExternalIds(mediaId, {'imdb': imdb});
    }
  }
  final bridge = AnimeStremio.ids(
    known: AnimeKnownIds(anilist: anilist, mal: mal, imdb: all['imdb'], movie: movie),
    kitsu: kitsu,
    aniZip: AnimeStremioIds(kitsu: int.tryParse(all['kitsu'] ?? '')),
  );
  final mapper = mappings?.mapper;
  // Sources that number episodes absolutely get the entry's own number: the season row's renumbering when the page
  // knows it, else ani.zip's.
  final whole = number < 1 ? 1 : number.toInt();
  final entryEpisode = seasonEpisode ?? mapper?.resolveSourceNumber(whole) ?? whole;
  final refs = bridge.ids.isEmpty
      ? const <StremioRef>[]
      : AnimeStremioBridge.videoRefsMapped(bridge.ids, entryEpisode: entryEpisode, mapper: mapper, movie: bridge.movie);
  NuvioStreamRequest? request;
  final tmdb = int.tryParse(all['tmdb'] ?? '');
  if (tmdb != null) {
    if (bridge.movie) {
      request = NuvioStreamRequest.movie('$tmdb');
    } else {
      final mapping = mapper?.forEntry(entryEpisode);
      final season = (mapping?.tvdbSeason ?? 0) > 0 ? mapping!.tvdbSeason! : 1;
      request = NuvioStreamRequest.episode('$tmdb', season: season, episode: mapping?.tvdbEpisode ?? entryEpisode);
    }
  }
  return AnimeLookupIds(refs: refs, pluginRequest: request, imdb: all['imdb']);
}

/// Cinemeta's IMDb id for an AniList entry, searched by its English then romaji title.
Future<String?> _cinemetaImdb(ProviderReader read, CatalogMedia entry, {required bool movie}) async {
  final titles = [entry.english, entry.romaji].whereType<String>().where((t) => t.isNotEmpty).toList();
  final year = entry.seasonYear ?? entry.year;
  final http = read(stremioHttpProvider);
  for (final title in titles) {
    final url = AnimeStremio.cinemetaSearchUrl(title, movie: movie);
    if (url == null) continue;
    try {
      final response = await http.get(url.toString());
      if (response.status != 200) continue;
      final imdb = AnimeStremio.cinemetaImdb(response.body, titles: titles, year: year);
      if (imdb != null) return imdb;
    } on Object {
      continue;
    }
  }
  return null;
}

/// The plugin providers asked for anime (movies and TV, each once).
List<({String key, String name})> _animePluginProviders(NuvioPlugins? plugins) {
  if (plugins == null) return const [];
  final seen = <String>{};
  return [
    for (final p in [...plugins.providers(NuvioMediaType.movie), ...plugins.providers(NuvioMediaType.tv)])
      if (seen.add(p.key)) p,
  ];
}

Future<NuvioPlugins?> _plugins(ProviderReader read) async {
  try {
    return await read(nuvioPluginsProvider.future);
  } on Object {
    return null;
  }
}

/// Whether any add-on answers anime ids or any plugin is on (iOS `hasAnimeProviders`).
Future<bool> hasAnimeProviders(ProviderReader read) async {
  final hub = read(stremioHubProvider.notifier);
  await hub.start();
  if (hub.animeRefs.isNotEmpty) return true;
  final plugins = await _plugins(read);
  return plugins != null && (plugins.anyEnabled(NuvioMediaType.tv) || plugins.anyEnabled(NuvioMediaType.movie));
}

/// "Torrentio · Plugin +2": the add-ons and plugins asked for anime (iOS `animeProviderNames`).
Future<String> animeProviderNames(ProviderReader read) async {
  final hub = read(stremioHubProvider.notifier);
  await hub.start();
  final names = [for (final a in hub.animeRefs) a.name, for (final p in _animePluginProviders(await _plugins(read))) p.name];
  return names.length > 3 ? '${names.take(3).join(' · ')} +${names.length - 3}' : names.join(' · ');
}

/// The "Add-ons & plugins" row's live jobs for an anime episode (iOS `StreamJobs.anime`): every add-on that answers
/// anime ids (each asked for the Kitsu, MAL or IMDb id it takes) and every plugin (by the TMDB id ani.zip maps the entry
/// to). The ids are looked up once, as soon as the list opens. Add-on streams get Sub/Dub from their release text
/// ([asked] decides dual-audio ones).
Future<List<StreamProviderJob>> animeStreamJobs(
  ProviderReader read, {
  required int? mediaId,
  required double number,
  required bool movie,
  String? title,
  StreamKind? asked,
  int? anilistId,
  int? seasonEpisode,
}) async {
  final hub = read(stremioHubProvider.notifier);
  await hub.start();
  final addons = hub.animeRefs;
  final plugins = await _plugins(read);
  final providers = _animePluginProviders(plugins);
  // Installed Hayase torrent and web-seed sources (shim `hayase`): asked by the AniList id and the episode.
  var offers = const <InstalledMediaSource>[];
  try {
    offers = [
      for (final source in (await read(mediaSourceManagerProvider.future)).offerSources())
        if (const {'torrent', 'webseed'}.contains(source.entry.offerKind)) source,
    ];
  } on Object {
    offers = const [];
  }
  if (addons.isEmpty && providers.isEmpty && offers.isEmpty) return const [];
  final lookup = animeLookupIds(
    read,
    mediaId: mediaId,
    number: number,
    movie: movie,
    anilistId: anilistId,
    seasonEpisode: seasonEpisode,
    title: title,
  ).timeout(StreamLookup.beforeTimeout, onTimeout: () => null).catchError((Object _) => null);
  return [
    for (final source in offers)
      StreamJobs.hayase(
        id: '${source.id}',
        name: source.entry.name,
        movie: movie,
        host: () => source.host,
        query: () => anilistId == null
            ? null
            : HayaseQuery(
                anilistId: anilistId,
                titles: [?title],
                episode: movie ? null : number.toInt(),
              ),
      ),
    for (final addon in addons)
      StreamProviderJob(
        id: addon.manifestUrl,
        name: addon.name,
        // The ids have their own 8 s before this add-on's timer starts.
        before: () => lookup,
        run: (_) async {
          final ids = await lookup;
          if (ids == null) return StremioStreamResult();
          // The most specific id the add-on answers first; with no streams for it, the next one it answers.
          final refs = AnimeRefOrder.answered(addon, ids.refs);
          var answer = StremioStreamResult();
          for (final ref in refs) {
            final result = await hub.streamsFrom(addon, type: ref.type, videoId: ref.id);
            answer = StreamJobs.adapt(AnimeStremio.classified(result, title: title, asked: asked));
            if (answer.streams.isNotEmpty || answer.torrents.isNotEmpty) break;
          }
          return answer;
        },
      ),
    for (final provider in providers)
      StreamProviderJob(
        id: provider.key,
        name: provider.name,
        isPlugin: true,
        timeout: StreamLookup.pluginTimeout,
        before: () => lookup,
        run: (cancelled) async {
          final ids = await lookup;
          final request = ids?.pluginRequest;
          if (request == null) throw NuvioDownloadError(currentL10n().mediaAnimeNoTmdbId);
          if (!plugins!.providers(request.mediaType).any((p) => p.key == provider.key)) return StremioStreamResult();
          final hint = title == null ? null : SkyStreamTitle(title: title, tmdbId: request.tmdbId, imdbId: ids?.imdb);
          try {
            return await plugins.streams(provider.key, request, title: hint, cancel: cancelled);
          } on NuvioCancelled {
            throw const StreamLookupCancelled();
          }
        },
      ),
  ];
}

/// An anime's episode on another installed source (iOS `MediaServerList.animeEpisodeURL` and `pickEntry`): AniList
/// identifies the title and the source's entry is matched automatically; when it can't, the source's own search is
/// offered, labelled.
class AnimeServerEntry {
  AnimeServerEntry(this.read, {required this.sourceId, required this.sourceName, required this.title, this.anilistId});

  final ProviderReader read;
  final int sourceId;
  final String sourceName;
  final String title;
  final int? anilistId;

  /// The AniList entry once looked up (kept for a manual pick).
  CatalogMedia? catalog;

  /// The matched entry, or why there is none ([AnimeEntryNotFound], [AnimeEntrySearch]).
  Future<AnimeEntryOutcome> find(MediaSourceHost host) async {
    final found = await AnimeSourceMatch.basis(read, anilistId: anilistId, title: title);
    final entry = found.catalog;
    catalog = entry;
    if (entry == null) {
      final label = found.basis.fallbackLabel(sourceName) ?? '';
      return AnimeEntrySearch(label: label, results: await AnimeSourceMatch.search(host, title, null));
    }
    final match = await AnimeSourceMatch.match(read, entry, sourceId, sourceName: sourceName);
    if (match == null) return AnimeEntryNotFound(entry);
    return AnimeEntryMatched(match);
  }

  /// The user's pick from the source's results: remembered when AniList knew the title.
  CatalogMatch pick(MediaItem item) {
    final entry = catalog;
    if (entry != null) AnimeSourceMatch.choose(read, entry, sourceId, item.url);
    return CatalogMatch(sourceId: sourceId, sourceName: sourceName, url: item.url, title: item.title, cover: item.cover);
  }

  /// The matched entry's episode with this [number] within the AniList entry.
  static Future<String> episodeUrl(MediaSourceHost host, CatalogMatch match, {required double number, required String numberLabel}) async {
    final list = (await MediaStore.fetch(host, match.url)).$2;
    final whole = number < 1 ? 1 : number.toInt();
    final found = AniListTitle.sourceEpisode(list, whole);
    if (found == null) throw StateError(currentL10n().mediaEntryHasNoEpisode(match.title, numberLabel));
    return found.url;
  }
}

sealed class AnimeEntryOutcome {
  const AnimeEntryOutcome();
}

class AnimeEntryMatched extends AnimeEntryOutcome {
  const AnimeEntryMatched(this.match);
  final CatalogMatch match;
}

class AnimeEntryNotFound extends AnimeEntryOutcome {
  const AnimeEntryNotFound(this.catalog);
  final CatalogMedia catalog;
}

class AnimeEntrySearch extends AnimeEntryOutcome {
  const AnimeEntrySearch({required this.label, required this.results});
  final String label;
  final List<MediaItem> results;
}
