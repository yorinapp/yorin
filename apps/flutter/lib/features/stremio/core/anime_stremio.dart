/// Stremio add-ons for anime (`docs/stremio-anime.md`, port of `MediaCore/Stremio/AnimeStremioMapping.swift` and
/// `AnimeStremioBridge.swift`): the Kitsu id from Kitsu's own mappings API, which add-ons take anime ids, the video
/// refs for an episode, and Sub/Dub read from a stream's release text.
library;

import '../../../domain/media/episode_mapper.dart';
import '../../../domain/media/media_models.dart';
import 'stremio_addons.dart';
import 'stremio_json.dart';
import 'stremio_manifest.dart';
import 'stremio_models.dart';
import 'stremio_streams.dart';

/// The ids ani.zip's `mappings` give.
class AnimeStremioIds {
  const AnimeStremioIds({this.kitsu, this.mal, this.imdb});
  final int? kitsu;
  final int? mal;
  final String? imdb;

  bool get isEmpty => kitsu == null && mal == null && imdb == null;
}

/// The Kitsu anime a mapping points at.
class KitsuEntry {
  const KitsuEntry({required this.id, this.subtype, this.episodeCount});
  final int id;

  /// `TV`, `movie`, `OVA`, `ONA`, `special`, `music`.
  final String? subtype;
  final int? episodeCount;

  bool get isMovie => subtype?.toLowerCase() == 'movie';
}

/// What the library knows about an anime entry.
class AnimeKnownIds {
  const AnimeKnownIds({this.anilist, this.mal, this.kitsu, this.imdb, this.movie = false});
  final int? anilist;
  final int? mal;
  final int? kitsu;
  final String? imdb;
  final bool movie;

  bool get canLookUp => anilist != null || mal != null;
}

enum AnimeStremioSupport { kitsu, imdbOnly, none }

enum AnimeSite { anilist, mal }

/// How an anime release carries its audio.
enum AnimeAudio {
  sub,
  dub,
  both;

  /// The stream kind: `both` is what the title asks for (Sub or Dub), a dub when it asks for nothing.
  StreamKind kind(StreamKind? asked) => switch (this) {
    AnimeAudio.sub => StreamKind.sub,
    AnimeAudio.dub => StreamKind.dub,
    AnimeAudio.both => asked == StreamKind.sub ? StreamKind.sub : StreamKind.dub,
  };
}

abstract final class AnimeStremio {
  static const kitsuMappings = 'https://kitsu.io/api/edge/mappings';

  /// Kitsu's JSON:API answers 406 to `application/json`.
  static const kitsuAccept = 'application/vnd.api+json';
  static const mappingMaxAge = Duration(days: 30);
  static const missMaxAge = Duration(days: 1);
  static const kitsuPause = Duration(minutes: 10);

  /// Kitsu's lookup for an AniList or MAL anime id, with only the fields used.
  static String kitsuMappingUrl(AnimeSite site, int id) {
    final name = site == AnimeSite.anilist ? 'anilist%2Fanime' : 'myanimelist%2Fanime';
    return '$kitsuMappings?filter%5BexternalSite%5D=$name&filter%5BexternalId%5D=$id&include=item'
        '&fields%5Bmappings%5D=externalSite,externalId,item&fields%5Banime%5D=subtype,episodeCount';
  }

  static int? _int(Object? value) => switch (value) {
    final num n => n.toInt(),
    final String s => int.tryParse(s.trim()),
    _ => null,
  };

  /// The anime in a Kitsu mappings body; null for "no mapping" or anything else.
  static KitsuEntry? parseKitsuMapping(List<int> data) {
    final root = StremioJson.object(data);
    final mappings = root?['data'];
    if (root == null || mappings is! List) return null;
    Map<String, Object?>? item;
    for (final mapping in mappings) {
      final rel = mapping is Map ? mapping['relationships'] : null;
      final node = rel is Map ? rel['item'] : null;
      final dataNode = node is Map ? node['data'] : null;
      if (dataNode is Map && dataNode['type'] == 'anime') {
        item = dataNode.cast<String, Object?>();
        break;
      }
    }
    if (item == null) return null;
    final id = _int(item['id']);
    if (id == null) return null;
    final included = root['included'];
    Map? entry;
    if (included is List) {
      for (final e in included) {
        if (e is Map && e['type'] == 'anime' && _int(e['id']) == id) {
          entry = e;
          break;
        }
      }
    }
    final attributes = entry?['attributes'];
    return KitsuEntry(
      id: id,
      subtype: attributes is Map ? attributes['subtype'] as String? : null,
      episodeCount: attributes is Map ? _int(attributes['episodeCount']) : null,
    );
  }

  /// Kitsu's mapping, else the entry's stored Kitsu id, else ani.zip's; MAL and IMDb from the entry, else ani.zip.
  static ({AnimeStremioIds ids, bool movie}) ids({
    required AnimeKnownIds known,
    KitsuEntry? kitsu,
    AnimeStremioIds? aniZip,
  }) {
    final ids = AnimeStremioIds(
      kitsu: kitsu?.id ?? known.kitsu ?? aniZip?.kitsu,
      mal: known.mal ?? aniZip?.mal,
      imdb: known.imdb ?? aniZip?.imdb,
    );
    return (ids: ids, movie: known.movie || (kitsu?.isMovie ?? false));
  }

  /// Cinemeta's search for a title: used when AniList knows the anime but neither Kitsu's mappings nor ani.zip give a
  /// Kitsu or IMDb id.
  static Uri? cinemetaSearchUrl(String title, {required bool movie}) {
    final query = Uri.encodeComponent(title);
    if (query.isEmpty) return null;
    return Uri.parse('https://v3-cinemeta.strem.io/catalog/${movie ? 'movie' : 'series'}/top/search=$query.json');
  }

  /// The IMDb id of the search result whose name is exactly one of [titles] (ignoring case) and whose year is
  /// [year]; null without a year or such a result.
  static String? cinemetaImdb(List<int> searchJson, {required List<String> titles, int? year}) {
    if (year == null) return null;
    final metas = StremioJson.objects(StremioJson.object(searchJson), 'metas');
    final wanted = {
      for (final t in titles)
        if (t.trim().isNotEmpty) t.trim().toLowerCase(),
    };
    for (final meta in metas) {
      final name = meta['name'];
      if (name is! String || !wanted.contains(name.trim().toLowerCase())) continue;
      final released = (meta['releaseInfo'] as String?) ?? (meta['year'] as String?) ?? '';
      if (!released.startsWith('$year')) continue;
      final id = (meta['imdb_id'] as String?) ?? (meta['id'] as String?);
      if (id != null && id.startsWith('tt')) return id;
    }
    return null;
  }

  /// Whether the manifest's `stream` resource answers anime ids (its own types and prefixes, else the manifest's).
  static AnimeStremioSupport support(StremioManifest manifest) {
    bool answers(String id) => ['series', 'anime', 'movie'].any((t) => manifest.answers(resource: 'stream', type: t, id: id));
    if (answers('kitsu:1:1')) return AnimeStremioSupport.kitsu;
    return answers('tt0000001:1:1') ? AnimeStremioSupport.imdbOnly : AnimeStremioSupport.none;
  }

  /// Every installed add-on that answers anime ids is asked for anime (there is no per-add-on switch).
  static bool usedForAnime(StremioManifest manifest) => support(manifest) != AnimeStremioSupport.none;

  // Sub / Dub

  static const _dubWords = {'dub', 'dubs', 'dubbed', 'engdub', 'dublado', 'doblado', 'doblaje'};
  static const _subWords = {'sub', 'subs', 'subtitle', 'subtitles', 'subbed', 'esub', 'esubs'};

  static List<String> _words(String text) => [
    for (final w in text.toLowerCase().split(RegExp(r'[^\p{L}\p{N}]', unicode: true)))
      if (w.isNotEmpty) w,
  ];

  /// Reads an anime stream's text (name, title, filename). The show title's words never count ("Dubai Detective");
  /// flags alone never make a dub (anime releases flag their subtitle languages).
  static AnimeAudio audio({required String text, String? title}) {
    final titleWords = title == null ? <String>{} : _words(title).toSet();
    final all = _words(text).where((w) => !titleWords.contains(w)).toList();
    for (var i = 0; i < all.length; i++) {
      final next = i + 1 < all.length ? all[i + 1] : null;
      switch (all[i]) {
        case 'dual' || 'dualaudio' || 'multiaudio' || 'multi':
          if (next == null || !_subWords.contains(next)) return AnimeAudio.both;
      }
    }
    var englishAudio = false;
    for (var i = 0; i + 1 < all.length; i++) {
      if ((all[i] == 'english' || all[i] == 'eng') && all[i + 1] == 'audio') englishAudio = true;
    }
    return all.any(_dubWords.contains) || englishAudio ? AnimeAudio.dub : AnimeAudio.sub;
  }

  /// The add-on streams of an anime episode with their Sub/Dub kind from the release text.
  static StremioStreamResult classified(StremioStreamResult result, {String? title, StreamKind? asked}) {
    result.playable = [
      for (final item in result.playable)
        item.withStream(
          item.stream.copyWith(
            kind: audio(text: [item.detail, item.filename].whereType<String>().join('\n'), title: title).kind(asked),
          ),
        ),
    ];
    return result;
  }
}

/// Lets an anime episode ask Stremio add-ons for streams (port of `AnimeStremioBridge`).
abstract final class AnimeStremioBridge {
  /// The ids in an ani.zip body; null without `mappings`.
  static AnimeStremioIds? parseAniZip(List<int> data) {
    final root = StremioJson.object(data);
    final raw = root?['mappings'];
    if (raw is! Map) return null;
    final mappings = raw.cast<String, Object?>();
    final imdb = StremioJson.text(mappings, 'imdb_id');
    return AnimeStremioIds(
      kitsu: StremioJson.integer(mappings, 'kitsu_id'),
      mal: StremioJson.integer(mappings, 'mal_id'),
      imdb: imdb != null && imdb.startsWith('tt') ? imdb : null,
    );
  }

  /// The video refs to ask for an entry episode, most specific first. Each series id comes as `series` and `anime`
  /// (add-ons differ); movies use the bare ids as `movie`. The IMDb form needs the TVDB season (> 0) and episode.
  static List<StremioRef> videoRefs(
    AnimeStremioIds ids, {
    required int entryEpisode,
    int? tvdbSeason,
    int? tvdbEpisode,
    required bool movie,
  }) {
    final refs = <StremioRef>[];
    void add(String type, String id) {
      refs.add(StremioRef(type, id));
      if (type == 'series') refs.add(StremioRef('anime', id));
    }

    if (movie) {
      if (ids.kitsu != null) add('movie', 'kitsu:${ids.kitsu}');
      if (ids.mal != null) add('movie', 'mal:${ids.mal}');
      if (ids.imdb != null) add('movie', ids.imdb!);
      return refs;
    }
    if (ids.kitsu != null) add('series', 'kitsu:${ids.kitsu}:$entryEpisode');
    if (ids.mal != null) add('series', 'mal:${ids.mal}:$entryEpisode');
    if (ids.imdb != null && tvdbSeason != null && tvdbSeason > 0 && tvdbEpisode != null) {
      add('series', '${ids.imdb}:$tvdbSeason:$tvdbEpisode');
    }
    return refs;
  }

  /// [videoRefs] with the TVDB numbering from ani.zip's episode mapping.
  static List<StremioRef> videoRefsMapped(
    AnimeStremioIds ids, {
    required int entryEpisode,
    EpisodeMapper? mapper,
    required bool movie,
  }) {
    final mapping = mapper?.forEntry(entryEpisode);
    return videoRefs(
      ids,
      entryEpisode: entryEpisode,
      tvdbSeason: mapping?.tvdbSeason,
      tvdbEpisode: mapping?.tvdbEpisode,
      movie: movie,
    );
  }

  /// The first ref this add-on answers for [resource] (default `stream`), or null.
  static StremioRef? firstAnswered(StremioAddonRef addon, List<StremioRef> refs, {String resource = 'stream'}) {
    if (!addon.isUsable) return null;
    for (final ref in refs) {
      if (addon.manifest.answers(resource: resource, type: ref.type, id: ref.id)) return ref;
    }
    return null;
  }

  /// Each usable add-on that answers one of [refs], in position order, with the ref to ask it for.
  static List<({StremioAddonRef addon, StremioRef ref})> requests(
    List<StremioAddonRef> addons,
    List<StremioRef> refs, {
    String resource = 'stream',
  }) => [
    for (final addon in StremioSelection.ordered(addons))
      if (firstAnswered(addon, refs, resource: resource) case final ref?) (addon: addon, ref: ref),
  ];

  /// Whether any installed add-on would answer; nothing is asked otherwise.
  static bool anyAnswers(List<StremioAddonRef> addons, List<StremioRef> refs, {String resource = 'stream'}) => refs.any(
    (r) => StremioSelection.answering(addons, resource: resource, type: r.type, id: r.id).isNotEmpty,
  );
}
