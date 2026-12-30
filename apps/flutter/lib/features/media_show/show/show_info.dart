/// What a title page learns about a title beyond its source: AniList, Cinemeta, TMDB (port of `ShowInfo`,
/// `ShowKind`, `ShowFacts` and `ShowDetails`).
library;

import 'dart:ui' show Color;

import '../../../data/db/media_records.dart';
import '../../../domain/media/media_http.dart';
import '../../../domain/media/title_similarity.dart';
import '../../../sources/media/media_models.dart';
import '../media_target.dart';
import 'anilist_show.dart';
import 'episode_extras.dart';
import 'tmdb_client.dart';
import '../../../l10n/l10n.dart';

enum ShowKind {
  anime,
  animeFilm,
  tv,
  movie;

  factory ShowKind.of(MediaKind kind, {String? aniListFormat, int episodeCount = 0}) => switch (kind) {
        MediaKind.movie => ShowKind.movie,
        MediaKind.tv || MediaKind.other => ShowKind.tv,
        MediaKind.anime => aniListFormat == 'MOVIE' && episodeCount <= 1 ? ShowKind.animeFilm : ShowKind.anime,
      };

  bool get usesMovieLayout => this == movie || this == animeFilm;
  bool get isAnime => this == anime || this == animeFilm;

  String get label => labelIn(currentL10n());

  String labelIn(L10n l10n) => switch (this) {
        ShowKind.anime || ShowKind.animeFilm => l10n.mediaKindAnime,
        ShowKind.tv => l10n.mediaKindTvSeries,
        ShowKind.movie => l10n.mediaKindMovie,
      };

  Color get accent => switch (this) {
        ShowKind.anime || ShowKind.animeFilm => const Color(0xFFFF2D55),
        ShowKind.tv => const Color(0xFFAF52DE),
        ShowKind.movie => const Color(0xFFE5B045),
      };

  Color get onAccent => this == movie ? const Color(0xFF1F1606) : const Color(0xFFFFFFFF);
}

class ShowInfo {
  const ShowInfo({this.anilist, this.cinemeta, this.tmdb, this.episodeExtras = const {}});

  final AniListShow? anilist;
  final CinemetaMeta? cinemeta;
  final TmdbDetails? tmdb;

  /// ani.zip's per-episode facts by episode number.
  final Map<int, EpisodeExtra> episodeExtras;

  ({double value, String source})? get rating {
    if (anilist?.rating != null) return (value: anilist!.rating!, source: 'AniList');
    if (cinemeta?.imdbRating != null) return (value: cinemeta!.imdbRating!, source: 'IMDb');
    if (tmdb?.rating != null) return (value: tmdb!.rating!, source: 'TMDB');
    return null;
  }

  List<({double value, String source})> get ratings => [
        if (anilist?.rating != null) (value: anilist!.rating!, source: 'AniList'),
        if (cinemeta?.imdbRating != null) (value: cinemeta!.imdbRating!, source: 'IMDb'),
        if (tmdb?.rating != null) (value: tmdb!.rating!, source: 'TMDB'),
      ];

  List<ShowRelation> get relations => AniListShowClient.watchable(anilist?.relations ?? const []);

  ShowInfo copyWith({CinemetaMeta? cinemeta, TmdbDetails? tmdb}) => ShowInfo(
        anilist: anilist,
        cinemeta: cinemeta ?? this.cinemeta,
        tmdb: tmdb ?? this.tmdb,
        episodeExtras: episodeExtras,
      );
}

/// Loads and remembers [ShowInfo] (`ShowInfoStore`).
class ShowInfoStore {
  ShowInfoStore({required this.http, required this.tmdb});

  final MediaHttp http;
  final TmdbClient tmdb;
  final _cache = <String, ShowInfo>{};

  Future<ShowInfo> anime({int? anilistId, int? malId, String? title}) async {
    final key = 'a:${anilistId ?? 0}:${malId ?? 0}:${title ?? ''}';
    final hit = _cache[key];
    if (hit != null) return hit;
    final show = await AniListShowClient.fetch(http, anilistId: anilistId, malId: malId, title: title);
    final extras = await AniZipClient.episodes(http, anilistId: show?.id ?? anilistId, malId: show?.malId ?? malId);
    final info = ShowInfo(anilist: show, episodeExtras: extras);
    if (show != null) _remember(key, info);
    return info;
  }

  Future<ShowInfo> tv({required String imdbId, required bool movie}) async {
    final key = 'c:$imdbId:$movie';
    final hit = _cache[key];
    if (hit != null) return hit;
    final meta = await CinemetaMeta.fetch(http, imdbId, movie: movie);
    final info = await _withTmdb(ShowInfo(cinemeta: meta), imdbId: imdbId, movie: movie);
    if (meta != null) _remember(key, info);
    return info;
  }

  Future<ShowInfo> _withTmdb(ShowInfo info, {required String imdbId, required bool movie}) async {
    if (!tmdb.isAvailable) return info;
    final id = info.cinemeta?.tmdbId ?? (imdbId.startsWith('tt') ? await tmdb.find(imdbId, isTv: !movie) : null);
    if (id == null) return info;
    final details = await tmdb.details(id, isTv: !movie);
    var result = info.copyWith(tmdb: details);
    final meta = result.cinemeta;
    if (!movie && meta != null) {
      final missing = meta.videos.isEmpty || meta.videos.values.any((v) => v.rating == null);
      if (missing) {
        final seasons = {for (final k in meta.videos.keys) k.$1}.toList()..sort();
        final wanted = seasons.isEmpty ? [for (var i = 1; i <= (details?.seasons ?? 1); i++) i] : seasons;
        final ratings = await tmdb.episodeRatings(id, wanted);
        final videos = {...meta.videos};
        for (final e in ratings.entries) {
          final extra = videos[e.key] ?? const EpisodeExtra();
          if (extra.rating == null) videos[e.key] = extra.copyWith(rating: e.value);
        }
        result = result.copyWith(cinemeta: meta.withVideos(videos));
      }
    }
    return result;
  }

  void _remember(String key, ShowInfo info) {
    if (_cache.length > 40) _cache.clear();
    _cache[key] = info;
  }
}

/// A line of facts under a title: an icon name and the text (the page maps the name to an icon).
class ShowFact {
  const ShowFact(this.icon, this.text);
  final ShowFactIcon icon;
  final String text;
}

enum ShowFactIcon { calendar, hourglass, sparkles, checkmark, info, paintbrush, seasons, antenna, clock, season, person }

abstract final class ShowFacts {
  static List<ShowFact> anime({String? year, String? format, int? episodes, String? status, String? studio, L10n? l10n}) {
    final t = l10n ?? currentL10n();
    final facts = <ShowFact>[];
    final first = _joined([year, format, if (episodes != null && episodes > 0) t.mediaFactEpisodes(episodes)]);
    if (first != null) facts.add(ShowFact(ShowFactIcon.calendar, first));
    final s = status == null ? null : (AniListShowClient.humanize(status) ?? status);
    if (s != null && s.isNotEmpty) facts.add(ShowFact(statusIcon(s), s));
    if (studio != null && studio.isNotEmpty) facts.add(ShowFact(ShowFactIcon.paintbrush, studio));
    return facts;
  }

  static List<ShowFact> tv({
    String? years,
    String? certification,
    int? seasons,
    int? episodes,
    String? status,
    String? network,
    int? runtimeMinutes,
    L10n? l10n,
  }) {
    final t = l10n ?? currentL10n();
    final facts = <ShowFact>[];
    final line = _joined([years, certification]);
    if (line != null) facts.add(ShowFact(ShowFactIcon.calendar, line));
    final counts = _joined([
      if (seasons != null && seasons > 0) t.mediaFactSeasons(seasons),
      if (episodes != null && episodes > 0) t.mediaFactEpisodes(episodes),
    ]);
    if (counts != null) facts.add(ShowFact(ShowFactIcon.seasons, counts));
    if (status != null && status.isNotEmpty) facts.add(ShowFact(statusIcon(status), status));
    if (network != null && network.isNotEmpty) facts.add(ShowFact(ShowFactIcon.antenna, network));
    if (runtimeMinutes != null && runtimeMinutes > 0) facts.add(ShowFact(ShowFactIcon.clock, t.mediaMinutes(runtimeMinutes)));
    return facts;
  }

  /// The page's year (iOS `MediaDetailModel.year`): AniList's, the source's, the stored one, TMDB's, then
  /// Cinemeta's release info's first four characters.
  static String? year({int? anilist, String? source, int? stored, int? tmdb, String? releaseInfo}) {
    if (anilist != null) return '$anilist';
    if (source != null && source.isNotEmpty) return source.length > 4 ? source.substring(0, 4) : source;
    if (stored != null) return '$stored';
    if (tmdb != null) return '$tmdb';
    final info = releaseInfo?.trim();
    if (info == null || info.isEmpty) return null;
    return info.length > 4 ? info.substring(0, 4) : info;
  }

  /// The movie header's facts (iOS `movieFactsList`): `2021 · PG-13`, the runtime `2h 35m`, the director (an anime
  /// film: its studio).
  static List<ShowFact> movieList({
    String? year,
    String? certification,
    int? runtimeMinutes,
    String? maker,
    bool anime = false,
  }) {
    final facts = <ShowFact>[];
    final first = _joined([year, certification]);
    if (first != null) facts.add(ShowFact(ShowFactIcon.calendar, first));
    if (runtimeMinutes != null && runtimeMinutes > 0) {
      facts.add(ShowFact(ShowFactIcon.clock, MediaTimeText.hoursAndMinutes(runtimeMinutes)));
    }
    if (maker != null && maker.isNotEmpty) facts.add(ShowFact(anime ? ShowFactIcon.paintbrush : ShowFactIcon.person, maker));
    return facts;
  }

  static String movie({String? year, int? runtimeMinutes, String? certification}) => _joined([
        year,
        if (runtimeMinutes != null && runtimeMinutes > 0) MediaTimeText.hoursAndMinutes(runtimeMinutes),
        certification,
      ]) ??
      '';

  /// "1h 25m", "45m" out of a runtime text like "85 min" or "1h 25m".
  static int? minutes(String? text) {
    final lower = text?.toLowerCase();
    if (lower == null) return null;
    final numbers = [for (final m in RegExp(r'\d+').allMatches(lower)) int.parse(m.group(0)!)];
    if (lower.contains('h') && numbers.length >= 2) return numbers[0] * 60 + numbers[1];
    if (lower.contains('h') && numbers.isNotEmpty) return numbers[0] * 60;
    return numbers.isNotEmpty && numbers.first > 0 ? numbers.first : null;
  }

  static String? years(String? releaseInfo, {int? first, int? last, bool ended = false}) {
    if (first != null) {
      if (last != null && ended) return last == first ? '$first' : '$first–$last';
      return ended ? '$first' : '$first–';
    }
    final info = releaseInfo?.trim();
    return info == null || info.isEmpty ? null : info.replaceAll('-', '–');
  }

  static ShowFactIcon statusIcon(String status) {
    final l = status.toLowerCase();
    if (l.contains('not yet') || l.contains('upcoming') || l.contains('planned')) return ShowFactIcon.hourglass;
    if (['airing', 'releasing', 'returning', 'ongoing', 'production'].any(l.contains)) return ShowFactIcon.sparkles;
    if (['finished', 'ended', 'completed', 'released'].any(l.contains)) return ShowFactIcon.checkmark;
    return ShowFactIcon.info;
  }

  static String? _joined(List<String?> parts) {
    final kept = [for (final p in parts) if (p != null && p.trim().isNotEmpty) p.trim()];
    return kept.isEmpty ? null : kept.join(' · ');
  }
}

class ShowDetailRow {
  const ShowDetailRow(this.label, this.value);
  final String label;
  final String value;
}

/// The Details tab's content.
class ShowDetails {
  ShowDetails({
    ShowInfo? info,
    String? sourceName,
    String? sourceStatus,
    List<String> sourceStudios = const [],
    String? sourceType,
    List<String> sourceGenres = const [],
    L10n? l10n,
  }) {
    final t = l10n ?? currentL10n();
    final meta = info?.cinemeta;
    final show = info?.anilist;
    if (meta != null && show == null) {
      rows = _movieRows(meta, info?.tmdb, sourceName, t);
      genres = meta.genres.isEmpty ? sourceGenres : meta.genres;
      links = [
        ShowLink(site: 'IMDb', url: 'https://www.imdb.com/title/${meta.imdbId}/'),
        if (info?.tmdb != null) ShowLink(site: 'TMDB', url: info!.tmdb!.webUrl),
      ];
      return;
    }
    if (show == null) {
      rows = _rows([
        (t.mediaDetailWatchingOn, sourceName),
        (t.mediaDetailFormat, sourceType),
        (t.mediaDetailStatus, sourceStatus),
        (t.mediaDetailStudios, sourceStudios.isEmpty ? null : sourceStudios.join(', ')),
      ]);
      genres = sourceGenres;
      return;
    }
    final human = AniListShowClient.humanize;
    final season = human(show.season) == null
        ? null
        : (show.seasonYear == null ? human(show.season) : '${human(show.season)} ${show.seasonYear}');
    final aired = show.startDate == null
        ? null
        : (show.endDate == null || show.endDate == show.startDate
            ? show.startDate!.text
            : '${show.startDate!.text} – ${show.endDate!.text}');
    final studios = show.studios.isEmpty ? sourceStudios : show.studios;
    rows = _rows([
      (t.mediaDetailWatchingOn, sourceName),
      (t.mediaDetailFormat, human(show.format) ?? sourceType),
      (t.mediaDetailEpisodes, show.episodes?.toString()),
      (t.mediaDetailEpisodeLength, show.durationMinutes == null ? null : t.mediaMinutes(show.durationMinutes!)),
      (t.mediaDetailStatus, human(show.status) ?? sourceStatus),
      (t.mediaDetailSeason, season),
      (t.mediaDetailAired, aired),
      (t.mediaDetailStudios, studios.isEmpty ? null : studios.join(', ')),
      (t.mediaDetailSource, human(show.source)),
      (t.mediaDetailAverageScore, show.averageScore == null ? null : '${show.averageScore}%'),
      (t.mediaDetailMeanScore, show.meanScore == null ? null : '${show.meanScore}%'),
      (t.mediaDetailNativeTitle, show.nativeTitle),
    ]);
    genres = show.genres.isEmpty ? sourceGenres : show.genres;
    tags = [for (final t in show.tags.where((t) => !t.spoiler && t.rank >= 50).take(12)) t.name];
    final names = <String>[];
    for (final n in [?show.englishTitle, ...show.synonyms]) {
      if (!names.contains(n) && n != show.title) names.add(n);
    }
    alsoKnownAs = names;
    final all = <ShowLink>[ShowLink(site: 'AniList', url: show.webUrl)];
    if (show.malId != null) all.add(ShowLink(site: 'MyAnimeList', url: 'https://myanimelist.net/anime/${show.malId}'));
    if (meta != null) all.add(ShowLink(site: 'IMDb', url: 'https://www.imdb.com/title/${meta.imdbId}/'));
    for (final l in show.links) {
      if (!all.contains(l)) all.add(l);
    }
    links = all;
  }

  List<ShowDetailRow> rows = const [];
  List<String> genres = const [];
  List<String> tags = const [];
  List<String> alsoKnownAs = const [];
  List<ShowLink> links = const [];

  bool get isEmpty => rows.isEmpty && genres.isEmpty && tags.isEmpty && alsoKnownAs.isEmpty && links.isEmpty;

  static List<ShowDetailRow> _movieRows(CinemetaMeta meta, TmdbDetails? tmdb, String? source, L10n t) => _rows([
        (t.mediaDetailWatchingOn, source),
        (t.mediaDetailReleased, meta.releaseInfo),
        (t.mediaDetailRuntime, meta.runtime ?? (tmdb?.runtimeMinutes == null ? null : MediaTimeText.hoursAndMinutes(tmdb!.runtimeMinutes!, t))),
        (t.mediaDetailCertification, tmdb?.certification),
        (t.mediaDetailNetwork, tmdb == null || tmdb.networks.isEmpty ? null : tmdb.networks.join(', ')),
        (t.mediaDetailDirector, meta.directors.isEmpty ? null : meta.directors.join(', ')),
        (t.mediaDetailWriters, meta.writers.isEmpty ? null : meta.writers.join(', ')),
        (t.mediaDetailCountry, meta.country),
        (t.mediaDetailImdbRating, meta.imdbRating?.toStringAsFixed(1)),
        (t.mediaDetailTmdbRating, tmdb?.rating?.toStringAsFixed(1)),
        (t.mediaDetailAwards, meta.awards),
      ]);

  static List<ShowDetailRow> _rows(List<(String, String?)> pairs) => [
        for (final (label, value) in pairs)
          if (value != null && value.trim().isNotEmpty) ShowDetailRow(label, value),
      ];
}

/// A relation matched on an installed source.
class RelationMatch {
  const RelationMatch({required this.sourceId, required this.item});
  final int sourceId;
  final MediaItem item;
}

abstract final class RelationFinder {
  static const searchTimeout = Duration(seconds: 12);

  /// The best entry of [relation] among [hosts]' search results, or null.
  static Future<RelationMatch?> find(
    ShowRelation relation,
    List<({int id, Future<List<MediaItem>> Function(String) search})> hosts, {
    int? preferredSourceId,
  }) async {
    final lists = await Future.wait([
      for (final h in hosts)
        h.search(relation.title).timeout(searchTimeout, onTimeout: () => const <MediaItem>[]).then(
              (items) => [for (final i in items.take(10)) RelationMatch(sourceId: h.id, item: i)],
              onError: (_) => <RelationMatch>[],
            ),
    ]);
    return best(relation, [for (final l in lists) ...l], preferredSourceId: preferredSourceId);
  }

  static RelationMatch? best(ShowRelation relation, List<RelationMatch> candidates, {int? preferredSourceId}) {
    final ours = [?relation.altTitle];
    RelationMatch? top;
    var topScore = -1;
    for (final c in candidates) {
      final wanted = relation.year;
      final year = int.tryParse((c.item.year ?? '').length >= 4 ? c.item.year!.substring(0, 4) : '');
      if (wanted != null && year != null && (year - wanted).abs() > 1) continue;
      final score = TitleSimilarity.scoreWithAlternatives(
        title: relation.title,
        alternatives: ours,
        remoteTitle: c.item.title,
        remoteAlternatives: [?c.item.englishTitle],
      );
      if (score < TitleSimilarity.strongThreshold) continue;
      final better = score > topScore || (score == topScore && c.sourceId == preferredSourceId && top?.sourceId != preferredSourceId);
      if (better) {
        top = c;
        topScore = score;
      }
    }
    return top;
  }
}
