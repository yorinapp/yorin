import 'media_errors.dart';
import 'media_json.dart';
import 'media_source_host.dart';

/// What the app asks a Hayase torrent extension for (`contracts/source-shims/README.md`, "Hayase": the query the app
/// sends): the title's AniList id and names, the episode and the quality wanted.
class HayaseQuery {
  const HayaseQuery({
    required this.anilistId,
    this.titles = const [],
    this.episode,
    this.episodeCount,
    this.resolution = '1080',
    this.exclusions = const [],
    this.type,
  });

  final int anilistId;
  final List<String> titles;
  final int? episode;
  final int? episodeCount;

  /// `1080` or `1080p`.
  final String resolution;
  final List<String> exclusions;
  final String? type;

  Map<String, Object?> toJson() => {
        'anilistId': anilistId,
        'titles': titles,
        'episode': ?episode,
        'episodeCount': ?episodeCount,
        'resolution': resolution,
        'exclusions': exclusions,
        'type': ?type,
      };
}

/// One offer of a Hayase source: a torrent (a hash, peers, optional web seeds) or a direct web-seed file.
class HayaseOffer {
  const HayaseOffer({
    required this.title,
    required this.url,
    this.infoHash,
    this.sources = const [],
    this.webSeeds = const [],
    this.seeders,
    this.leechers,
    this.size,
    this.batch = false,
    this.direct = false,
    this.sourceId = '',
  });

  factory HayaseOffer.fromJson(Map<String, Object?> json) => HayaseOffer(
        title: jsonString(json['title']) ?? '',
        url: jsonString(json['url']) ?? '',
        infoHash: jsonNonEmpty(json['infoHash'])?.toLowerCase(),
        sources: jsonStrings(json['sources']),
        webSeeds: jsonStrings(json['webSeeds']),
        seeders: jsonInt(json['seeders']),
        leechers: jsonInt(json['leechers']),
        size: jsonInt(json['size']),
        batch: jsonBool(json['batch']) ?? false,
        direct: jsonBool(json['direct']) ?? false,
        sourceId: jsonString(json['sourceId']) ?? '',
      );

  final String title;

  /// The magnet, or the file's address for a [direct] offer.
  final String url;

  /// Lower-case hex; null for a [direct] offer.
  final String? infoHash;

  /// `tracker:<url>` peer sources.
  final List<String> sources;
  final List<String> webSeeds;
  final int? seeders;
  final int? leechers;

  /// Bytes.
  final int? size;
  final bool batch;
  final bool direct;
  final String sourceId;
}

/// A source's answer: the offers, and the results it dropped (with the reason, for the picker's footer).
class HayaseAnswer {
  const HayaseAnswer({this.offers = const [], this.skipped = const []});

  final List<HayaseOffer> offers;
  final List<String> skipped;
}

/// Asks installed Hayase extensions for offers (`single`, `batch`, `movie`) and subtitles.
abstract final class HayaseOffers {
  /// The torrent offers of [host] for [query]: an episode (`single`), the whole season (`batch`) or a film (`movie`).
  static Future<HayaseAnswer> torrents(MediaSourceHost host, HayaseQuery query, {String method = 'single'}) async {
    final result = await host.invoke(method, [query.toJson()]);
    final json = jsonObject(result);
    if (json == null) throw MediaRuntimeException.invalidResult(method, 'not an object');
    return HayaseAnswer(
      offers: [
        for (final offer in (json['offers'] as List?) ?? const [])
          if (jsonObject(offer) case final o?) HayaseOffer.fromJson(o),
      ],
      skipped: [
        for (final s in (json['skipped'] as List?) ?? const [])
          if (jsonObject(s) case final o?) jsonString(o['reason']) ?? '' else if (s is String) s,
      ],
    );
  }

  /// The subtitle tracks of a Hayase subtitle source: `{url, lang, label, format, default}` each.
  static Future<List<({String url, String? lang, String label, String? format, bool isDefault})>> subtitles(
    MediaSourceHost host,
    HayaseQuery query,
  ) async {
    final result = await host.invoke('subtitles', [query.toJson()]);
    return [
      for (final item in (result as List?) ?? const [])
        if (jsonObject(item) case final o? when jsonNonEmpty(o['url']) != null)
          (
            url: jsonString(o['url'])!,
            lang: jsonNonEmpty(o['lang']),
            label: jsonNonEmpty(o['label']) ?? jsonNonEmpty(o['lang']) ?? '',
            format: jsonNonEmpty(o['format']),
            isDefault: jsonBool(o['default']) ?? false,
          ),
    ];
  }
}
