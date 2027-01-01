import 'media_json.dart';
import 'media_prelude.dart';

// What media sources return (mediaApi 1, the extension repo's sdk/media/models.ts). Read leniently: unknown fields
// are kept in `extra`, a missing optional field is null. Ports of MangaKit's MediaRuntime models.

/// `getInfo()`: the source's own description.
class MediaSourceInfo {
  MediaSourceInfo.fromJson(Object? json)
      : name = jsonString(_o(json)['name']) ?? '',
        lang = jsonString(_o(json)['lang']) ?? '',
        baseUrl = jsonString(_o(json)['baseUrl']) ?? '',
        logo = jsonNonEmpty(_o(json)['logo']),
        type = jsonString(_o(json)['type']) ?? jsonStrings(_o(json)['type']).firstOrNull ?? 'anime',
        version = jsonString(_o(json)['version']) ?? '';

  final String name;
  final String lang;
  final String baseUrl;
  final String? logo;

  /// `anime`, `movie` or `tv`.
  final String type;
  final String version;
}

/// Options passed to browse and detail calls.
class MediaCallOptions {
  const MediaCallOptions({this.category, this.media, this.extra = const {}});

  static const none = MediaCallOptions();

  /// The cut the user picked (`sub` or `dub`).
  final String? category;

  /// The AniList entry a search is for, in Seanime's field names: its providers look titles up by `media.id`/`idMal`
  /// (contracts/source-shims/README.md).
  final Map<String, Object?>? media;
  final Map<String, Object?> extra;

  Map<String, Object?> toJson() => {...extra, 'category': ?category, 'media': ?media};
}

/// A card: one show or movie in a list.
class MediaItem {
  MediaItem.fromJson(Object? json)
      : url = jsonString(_o(json)['url']) ?? '',
        id = jsonNonEmpty(_o(json)['id']) ?? jsonString(_o(json)['url']) ?? '',
        title = jsonString(_o(json)['title']) ?? '',
        cover = jsonNonEmpty(_o(json)['cover']),
        englishTitle = jsonNonEmpty(_o(json)['englishTitle']),
        type = jsonNonEmpty(_o(json)['type']),
        year = jsonNonEmpty(_o(json)['year']),
        genres = jsonStrings(_o(json)['genres']),
        subCount = jsonInt(_o(json)['subCount']),
        dubCount = jsonInt(_o(json)['dubCount']),
        sourceId = jsonNonEmpty(_o(json)['sourceId']),
        extra = jsonRemoving(_o(json), keys);

  static const keys = {
    'id', 'title', 'url', 'cover', 'englishTitle', 'type', 'year', 'genres', 'subCount', 'dubCount', 'sourceId',
  };

  final String id;
  final String title;

  /// What the app passes back to `getDetail`.
  final String url;
  final String? cover;
  final String? englishTitle;
  final String? type;

  /// The year as the source wrote it.
  final String? year;
  final List<String> genres;
  final int? subCount;
  final int? dubCount;
  final String? sourceId;
  final Map<String, Object?> extra;

  static List<MediaItem> list(Object? json) =>
      json is List ? [for (final item in json) if (item is Map) MediaItem.fromJson(item)] : const [];
}

/// A row of the source's home screen. A row with an [id] pages through `getHomePage`.
class MediaHomeSection {
  MediaHomeSection.fromJson(Object? json)
      : title = jsonString(_o(json)['title']) ?? '',
        id = jsonNonEmpty(_o(json)['id']),
        items = MediaItem.list(_o(json)['items']);

  final String title;
  final String? id;
  final List<MediaItem> items;
}

/// One episode of a show (a movie has one).
class MediaEpisode {
  MediaEpisode.fromJson(Object? json)
      : url = jsonString(_o(json)['url']) ?? '',
        id = jsonNonEmpty(_o(json)['id']) ?? jsonString(_o(json)['url']) ?? '',
        number = jsonDouble(_o(json)['number']) ?? 0,
        title = jsonNonEmpty(_o(json)['title']),
        thumbnail = jsonNonEmpty(_o(json)['thumbnail']),
        airDate = jsonNonEmpty(_o(json)['airDate']),
        filler = jsonBool(_o(json)['filler']) ?? false,
        extra = jsonRemoving(_o(json), keys);

  static const keys = {'id', 'number', 'title', 'url', 'thumbnail', 'airDate', 'filler'};

  final String id;

  /// The source's number; map it to tracker numbering with the episode mapper.
  final double number;
  final String? title;

  /// What the app passes to `getVideoSources`.
  final String url;
  final String? thumbnail;
  final String? airDate;
  final bool filler;
  final Map<String, Object?> extra;

  static List<MediaEpisode> list(Object? json) =>
      json is List ? [for (final item in json) if (item is Map) MediaEpisode.fromJson(item)] : const [];
}

/// `getDetail`: the item plus its description, ids and episodes.
class MediaDetail {
  MediaDetail.fromJson(Object? json)
      : item = MediaItem.fromJson(json),
        description = jsonNonEmpty(_o(json)['description']),
        status = jsonNonEmpty(_o(json)['status']),
        studios = jsonStrings(_o(json)['studios']),
        episodes = MediaEpisode.list(_o(json)['episodes']),
        malId = jsonInt(_o(json)['malId']),
        anilistId = jsonInt(_o(json)['anilistId']),
        tmdbId = jsonInt(_o(json)['tmdbId']),
        tmdbIsTv = jsonBool(_o(json)['tmdbIsTv']),
        extra = jsonRemoving(jsonRemoving(_o(json), MediaItem.keys), keys);

  static const keys = {'description', 'status', 'studios', 'episodes', 'malId', 'anilistId', 'tmdbId', 'tmdbIsTv'};

  final MediaItem item;
  final String? description;
  final String? status;
  final List<String> studios;
  final List<MediaEpisode> episodes;
  final int? malId;
  final int? anilistId;
  final int? tmdbId;
  final bool? tmdbIsTv;
  final Map<String, Object?> extra;

  String get title => item.title;
}

enum MediaSettingKind { text, secret, bool, choice }

/// A user setting the source declares in `getSettings()`; values reach the script as `__settings[__SOURCE_ID][key]`.
class MediaSettingDef {
  MediaSettingDef.fromJson(Object? json)
      : key = jsonString(_o(json)['key']) ?? '',
        label = jsonString(_o(json)['label']) ?? jsonString(_o(json)['key']) ?? '',
        kind = switch (jsonString(_o(json)['type'])) {
          'secret' => MediaSettingKind.secret,
          'bool' => MediaSettingKind.bool,
          'enum' => MediaSettingKind.choice,
          _ => MediaSettingKind.text,
        },
        defaultValue = _o(json)['default'],
        options = [
          for (final option in (_o(json)['options'] as List?) ?? const [])
            if (jsonString(_o(option)['value']) case final value?)
              (value: value, label: jsonString(_o(option)['label']) ?? value),
        ],
        isSecret = jsonString(_o(json)['type']) == 'secret' || jsonBool(_o(json)['secret']) == true;

  final String key;
  final String label;
  final MediaSettingKind kind;
  final Object? defaultValue;
  final List<({String value, String label})> options;

  /// Kept in secure storage, never in plain settings or backups: `type: "secret"` or `secret: true`.
  final bool isSecret;

  String get id => key;

  static List<MediaSettingDef> list(Object? json) => json is List
      ? [for (final item in json) MediaSettingDef.fromJson(item)].where((d) => d.key.isNotEmpty).toList()
      : const [];
}

/// What `__mediaRuntime.describe()` reports once the script is loaded.
class MediaSourceDescription {
  MediaSourceDescription.fromJson(Object? json)
      : format = jsonString(_o(json)['format']) ?? 'sdk',
        mediaApi = jsonInt(_o(json)['mediaApi']) ?? MediaPrelude.mediaApi,
        info = MediaSourceInfo.fromJson(_o(json)['info']),
        settings = MediaSettingDef.list(_o(json)['settings']),
        methods = jsonStrings(_o(json)['methods']);

  /// `sdk` (a `defineMediaExtension` bundle) or `zangetsu` (plain global functions).
  final String format;
  final int mediaApi;
  final MediaSourceInfo info;
  final List<MediaSettingDef> settings;

  /// The methods the script defines itself (missing optional ones still answer `[]`).
  final List<String> methods;
}

Map<String, Object?> _o(Object? json) => jsonObject(json) ?? const {};
