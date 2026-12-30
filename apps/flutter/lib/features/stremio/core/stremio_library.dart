/// How Stremio titles become library entries: url `type/id`, kind tv or movie, episodes `type/videoId`. Specials
/// (season 0) are left out (port of `MediaCore/Stremio/StremioLibrary.swift`).
library;

import '../../../domain/novels/text_fold.dart' show foldText;
import '../../../sources/runtime/source_ids.dart';
import 'stremio_json.dart';
import 'stremio_models.dart';
import 'stremio_routes.dart';

/// The library kind a Stremio title becomes.
enum StremioKind { tv, movie }

/// A library episode built from a meta. [url] is `type/videoId`.
class StremioEpisode {
  const StremioEpisode({
    required this.url,
    required this.number,
    this.season,
    this.title,
    this.thumbnail,
    this.overview,
    this.releasedMs,
    this.rating,
  });

  final String url;
  final double number;

  /// Null for a movie.
  final int? season;
  final String? title;
  final String? thumbnail;
  final String? overview;
  final int? releasedMs;
  final double? rating;

  /// The video id to ask stream and subtitle add-ons for.
  StremioRef? get ref => StremioRef.parse(url);
}

abstract final class StremioLibrary {
  /// `md5("stremio/all/1")` is the source id; this is the key it is made from.
  static const sourceKey = 'stremio/all/1';

  /// The `media.source_id` of every Stremio title.
  static final int sourceId = md5SourceId(sourceKey);

  static String entryUrl(String type, String id) => StremioRef(type, id).url;

  static String entryUrlOf(StremioMeta meta) => entryUrl(meta.type, meta.id);

  /// `movie` is a movie; `series` (and anything else) is tv.
  static StremioKind kindFor(String type) => type == 'movie' ? StremioKind.movie : StremioKind.tv;

  /// Series: every non-special video in (season, episode, release) order. Movies: one episode
  /// `movie/<defaultVideoId or id>`, number 1, no season.
  static List<StremioEpisode> episodes(StremioMeta meta) {
    if (meta.isMovie || meta.videos.isEmpty) {
      final videoId = meta.movieVideoId;
      final video = meta.videos.where((v) => v.id == videoId).firstOrNull;
      return [
        StremioEpisode(
          url: StremioRef(meta.type, videoId).url,
          number: 1,
          title: meta.name,
          thumbnail: video?.thumbnail ?? meta.background,
          overview: meta.description,
          releasedMs: video?.releasedMs ?? StremioJson.dateMs(meta.released),
        ),
      ];
    }
    const maxInt = 0x7fffffffffffffff;
    final sorted = meta.videos.where((v) => (v.season ?? 1) > 0).toList()
      ..sort((a, b) {
        final bySeason = (a.season ?? 1).compareTo(b.season ?? 1);
        if (bySeason != 0) return bySeason;
        final byEpisode = (a.episode ?? maxInt).compareTo(b.episode ?? maxInt);
        if (byEpisode != 0) return byEpisode;
        return (a.releasedMs ?? 0).compareTo(b.releasedMs ?? 0);
      });
    return [
      for (final (index, video) in sorted.indexed)
        StremioEpisode(
          url: StremioRef(meta.type, video.id).url,
          number: (video.episode ?? (index + 1)).toDouble(),
          season: video.season ?? 1,
          title: video.title,
          thumbnail: video.thumbnail,
          overview: video.overview,
          releasedMs: video.releasedMs,
          rating: video.rating,
        ),
    ];
  }

  /// The IMDb id in an entry or episode url (`series/tt0944947` gives tt0944947, `series/tt1:1:2` gives tt1).
  static String? imdbIdFromUrl(String url) {
    final ref = StremioRef.parse(url);
    if (ref == null) return null;
    final head = ref.id.split(':').first;
    return StremioParser.isImdbId(head) ? head : null;
  }

  /// Share and "Open on web": the IMDb page when there is an IMDb id, else Stremio Web's page for the title.
  static String webUrl(String entryUrl, {String? imdbId}) {
    final imdb = imdbId ?? imdbIdFromUrl(entryUrl);
    if (imdb != null) return 'https://www.imdb.com/title/$imdb/';
    final ref = StremioRef.parse(entryUrl);
    return 'https://web.stremio.com/#/detail/${ref?.type ?? ''}/${StremioRoutes.encode(ref?.id ?? '')}';
  }

  /// The external ids an entry gets: `imdb`, `tmdb` (Cinemeta's moviedb_id) and `stremio:<type>` to id.
  static List<({String key, String value})> externalIds(StremioMeta meta) => [
    if (meta.imdbId != null) (key: 'imdb', value: meta.imdbId!),
    if (meta.tmdbId != null) (key: 'tmdb', value: '${meta.tmdbId}'),
    (key: 'stremio:${meta.type}', value: meta.id),
  ];

  /// Season and episode of an IMDb series id (`tt...:1:5`), for season packs; null otherwise.
  static ({int season, int number})? episodeOf(StremioRef ref) {
    final parts = ref.id.split(':');
    if (ref.type != 'series' || parts.length < 3 || !parts[0].startsWith('tt')) return null;
    final season = int.tryParse(parts[parts.length - 2]);
    final number = int.tryParse(parts[parts.length - 1]);
    if (season == null || number == null || number < 1) return null;
    return (season: season, number: number);
  }

  /// An IMDb reference for a title whose own id is another provider's (`cs3:…`): the season and episode are the id's
  /// trailing two numbers, else [season] and [number]. Null when the id is already an IMDb or Kitsu one, or there is no
  /// IMDb id.
  static StremioRef? imdbRef(StremioRef ref, {required String? imdb, int? season, required double number}) {
    if (imdb == null || !StremioParser.isImdbId(imdb) || ref.id.startsWith('kitsu:')) return null;
    final head = ref.id.split(':').first;
    if (StremioParser.isImdbId(head)) return null;
    if (ref.type == 'movie') return StremioRef('movie', imdb);
    final parts = ref.id.split(':');
    final tail = [for (final part in parts.skip(parts.length > 2 ? parts.length - 2 : 0)) ?int.tryParse(part)];
    final (s, e) = parts.length >= 3 && tail.length == 2
        ? (tail[0], tail[1])
        : ((season ?? 1) < 1 ? 1 : (season ?? 1), number.toInt() < 1 ? 1 : number.toInt());
    return StremioRef(ref.type, '$imdb:$s:$e');
  }

  /// True for an id only a CloudStream engine knows (`cs3:…`): not an IMDb (`tt…`) or Kitsu id.
  static bool hasEngineOnlyId(StremioRef ref) {
    final head = ref.id.split(':').first;
    return !StremioParser.isImdbId(head) && !ref.id.startsWith('kitsu:');
  }

  /// A title's ids from Cinemeta's search, for a CloudStream engine title whose meta gave neither `imdb_id` nor
  /// `moviedb_id`. Accepted only when the result has the same type, a year within one of [year] (a year is required) and
  /// a name equal after [normalizedTitle]; null otherwise.
  static ({String imdb, int? tmdb})? cinemetaMatch(List<int> searchJson, {required String name, int? year, required bool movie}) {
    final wanted = normalizedTitle(name);
    if (year == null || wanted.isEmpty) return null;
    for (final meta in StremioJson.objects(StremioJson.object(searchJson), 'metas')) {
      final type = meta['type'];
      if (type is String && (type == 'movie') != movie) continue;
      final title = meta['name'];
      if (title is! String || normalizedTitle(title) != wanted) continue;
      final released = (meta['releaseInfo'] as String?) ?? (meta['year'] as String?) ?? '';
      final found = StremioJson.year(released);
      if (found == null || (found - year).abs() > 1) continue;
      final id = (meta['imdb_id'] as String?) ?? (meta['id'] as String?);
      if (id == null || !StremioParser.isImdbId(id)) continue;
      final tmdb = meta['moviedb_id'];
      return (imdb: id, tmdb: tmdb is num ? tmdb.toInt() : null);
    }
    return null;
  }

  /// A title for comparing: case, accents, "&" vs "and", punctuation and a leading "the" ignored.
  static String normalizedTitle(String title) {
    final words = [
      for (final w in foldText(title.replaceAll('&', ' and ')).split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)))
        if (w.isNotEmpty) w,
    ];
    if (words.length > 1 && words.first == 'the') words.removeAt(0);
    return words.join(' ');
  }
}
