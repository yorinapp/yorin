/// The JSON shapes that cross the JS host boundary (host API level 2, `sdk/src/host.ts` of the extensions repo),
/// ported from the iOS `ExtensionModels.swift` and Android's `JsModels.kt`. No Flutter imports.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../domain/manga.dart';

/// Host API level this app implements, as `extensionHostAPILevel` on iOS and `JS_HOST_API_LEVEL` on Android:
/// 1 is HTTP, HTML, preferences, hashing and isolated evaluation; 2 adds WebView runs and image transforms.
const int jsHostApiLevel = 2;

/// One entry of a repository's `index.json` (Tachiyomi's `index.min.json` shape).
class JsExtensionInfo {
  const JsExtensionInfo({
    required this.name,
    required this.pkg,
    required this.versionCode,
    required this.versionName,
    required this.lang,
    required this.nsfw,
    required this.api,
    required this.file,
    required this.sha256,
    required this.sources,
    this.icon,
  });

  final String name;

  /// Unique package name, such as `en.mangahere`.
  final String pkg;
  final int versionCode;
  final String versionName;
  final String lang;
  final bool nsfw;

  /// Host API level the extension needs.
  final int api;

  /// Script file, relative to the index URL.
  final String file;

  /// Lower-case hex SHA-256 of the script, checked before install.
  final String sha256;

  /// Icon path relative to the index; older indexes have none.
  final String? icon;
  final List<JsExtensionSourceInfo> sources;

  factory JsExtensionInfo.fromJson(Map<String, Object?> json) => JsExtensionInfo(
        name: json['name']! as String,
        pkg: json['pkg']! as String,
        versionCode: (json['versionCode']! as num).toInt(),
        versionName: json['versionName']! as String,
        lang: json['lang']! as String,
        nsfw: json['nsfw']! as bool,
        api: (json['api']! as num).toInt(),
        file: json['file']! as String,
        sha256: json['sha256']! as String,
        icon: json['icon'] as String?,
        sources: [
          for (final source in json['sources']! as List<Object?>)
            JsExtensionSourceInfo.fromJson(source! as Map<String, Object?>),
        ],
      );

  Map<String, Object?> toJson() => {
        'name': name,
        'pkg': pkg,
        'versionCode': versionCode,
        'versionName': versionName,
        'lang': lang,
        'nsfw': nsfw,
        'api': api,
        'file': file,
        'sha256': sha256,
        if (icon != null) 'icon': icon,
        'sources': [for (final source in sources) source.toJson()],
      };

  /// Parses a whole `index.json`.
  static List<JsExtensionInfo> parseIndex(String json) => [
        for (final entry in jsonDecode(json) as List<Object?>)
          JsExtensionInfo.fromJson(entry! as Map<String, Object?>),
      ];

  /// The index's icon, else where the extension repo's pipeline puts it (`icon/<pkg>.png`).
  Uri iconUrl(Uri repository) => repository.resolve((icon?.isNotEmpty ?? false) ? icon! : 'icon/$pkg.png');
}

class JsExtensionSourceInfo {
  const JsExtensionSourceInfo({required this.name, required this.lang, required this.id, required this.baseUrl});

  final String name;
  final String lang;

  /// Decimal string: source IDs are 64-bit and do not fit in a JavaScript number.
  final String id;
  final String baseUrl;

  factory JsExtensionSourceInfo.fromJson(Map<String, Object?> json) => JsExtensionSourceInfo(
        name: json['name']! as String,
        lang: json['lang']! as String,
        id: json['id']! as String,
        baseUrl: json['baseUrl']! as String,
      );

  Map<String, Object?> toJson() => {'name': name, 'lang': lang, 'id': id, 'baseUrl': baseUrl};
}

/// What a script says about one of its sources (`describe(index)`), read once after loading.
class JsSourceInfo {
  const JsSourceInfo({
    required this.name,
    required this.lang,
    required this.baseUrl,
    required this.supportsLatest,
    this.versionId,
    this.id,
    this.userAgent,
    this.rateLimits = const [],
    this.preferences = const [],
    this.hasImageTransform = false,
    this.shim,
    this.hasSettingsForm = false,
    this.hasCloudflareRequest = false,
    this.nsfw = false,
  });

  final String name;
  final String lang;
  final String baseUrl;
  final bool supportsLatest;
  final int? versionId;
  final String? id;
  final String? userAgent;
  final List<JsRateLimit> rateLimits;

  /// Preference descriptions (`{type, key, title, summary, default, entries}`), for a settings screen.
  final List<Map<String, Object?>> preferences;
  final bool hasImageTransform;

  /// The foreign format a shim source comes from (`paperback`, `mana`, `suwatte`, `seanime`); null for a JS source.
  final String? shim;

  /// A shim source with a settings form (`getSettingsForm`, `setSetting`): the source settings screen shows it.
  final bool hasSettingsForm;

  /// A shim source that can name the page to open when a site wants a Cloudflare check (`getCloudflareRequest`).
  final bool hasCloudflareRequest;
  final bool nsfw;

  factory JsSourceInfo.fromJson(Map<String, Object?> json) {
    final client = (json['client'] as Map<String, Object?>?) ?? const {};
    return JsSourceInfo(
      name: json['name']! as String,
      lang: json['lang']! as String,
      baseUrl: json['baseUrl']! as String,
      supportsLatest: json['supportsLatest']! as bool,
      versionId: (json['versionId'] as num?)?.toInt(),
      id: json['id'] as String?,
      userAgent: client['userAgent'] as String?,
      rateLimits: [
        for (final limit in (client['rateLimits'] as List<Object?>?) ?? const [])
          JsRateLimit.fromJson(limit! as Map<String, Object?>),
      ],
      preferences: [
        for (final preference in (json['preferences'] as List<Object?>?) ?? const [])
          (preference! as Map).cast<String, Object?>(),
      ],
      hasImageTransform: (json['hasImageTransform'] as bool?) ?? false,
      shim: json['shim'] as String?,
      hasSettingsForm: _truthy(json['settingsForm']),
      hasCloudflareRequest: _truthy(json['cloudflare']),
      nsfw: json['nsfw'] == true,
    );
  }

  /// The source ID: the script's fixed one, else Mihon's generated one.
  int get sourceId {
    final fixed = id;
    if (fixed == null) return jsSourceId(name, lang, versionId ?? 1);
    return int.tryParse(fixed) ?? (throw FormatException('Invalid source ID $fixed'));
  }
}

class JsRateLimit {
  const JsRateLimit({required this.permits, required this.periodMs, this.intervalMs = 0});
  final int permits;
  final int periodMs;
  final int intervalMs;

  factory JsRateLimit.fromJson(Map<String, Object?> json) => JsRateLimit(
        permits: (json['permits']! as num).toInt(),
        periodMs: (json['periodMs']! as num).toInt(),
        intervalMs: (json['intervalMs'] as num?)?.toInt() ?? 0,
      );
}

/// The ID a source without a fixed one gets, as Mihon's `HttpSource.generateId` and the iOS app compute it: the first
/// 8 bytes of MD5(`"<name lowercased>/<lang>/<versionId>"`), sign bit cleared.
int jsSourceId(String name, String lang, int versionId) {
  final digest = md5.convert(utf8.encode('${name.toLowerCase()}/$lang/$versionId')).bytes;
  final view = ByteData.sublistView(Uint8List.fromList(digest.sublist(0, 8)));
  return view.getInt64(0) & 0x7fffffffffffffff;
}

// Mihon's SManga / SChapter / Page as scripts see them, with upstream's field names.

Map<String, Object?> jsMangaJson(SourceManga manga) => {
      'url': manga.url,
      'title': manga.title,
      'artist': manga.artist,
      'author': manga.author,
      'description': manga.description,
      'genre': manga.genres.isEmpty ? null : manga.genres.join(', '),
      'status': manga.status.code,
      'thumbnail_url': manga.thumbnailUrl,
      'update_strategy': 0,
      'initialized': manga.initialized,
    };

SourceManga jsMangaFromJson(Map<String, Object?> json) => SourceManga.fromJson({
      ...json,
      'url': (json['url'] as String?) ?? '',
      'thumbnailUrl': json['thumbnail_url'],
    });

Map<String, Object?> jsChapterJson(SourceChapter chapter) => {
      'url': chapter.url,
      'name': chapter.name,
      'date_upload': chapter.dateUpload,
      'chapter_number': chapter.chapterNumber,
      'scanlator': chapter.scanlator,
    };

/// A script may hand back a computed, non-integral time.
SourceChapter jsChapterFromJson(Map<String, Object?> json) => SourceChapter(
      url: (json['url'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      dateUpload: (json['date_upload'] as num?)?.toInt() ?? 0,
      chapterNumber: (json['chapter_number'] as num?)?.toDouble() ?? -1,
      scanlator: json['scanlator'] as String?,
    );

Map<String, Object?> jsPageJson(ReaderPage page) => {'index': page.index, 'url': page.url, 'imageUrl': page.imageUrl};

MangasPage jsMangasPageFromJson(Map<String, Object?> json) => MangasPage(
      [for (final manga in json['mangas']! as List<Object?>) jsMangaFromJson((manga! as Map).cast())],
      hasNextPage: (json['hasNextPage'] as bool?) ?? false,
    );

/// The image request a script describes for a page (`getImageRequest`).
class JsImageRequest {
  const JsImageRequest(this.url, this.headers);
  final String url;
  final Map<String, String> headers;

  factory JsImageRequest.fromJson(Map<String, Object?> json) => JsImageRequest(
        json['url']! as String,
        {for (final MapEntry(:key, :value) in ((json['headers'] as Map?) ?? const {}).entries) '$key': '$value'},
      );
}

/// A `describe()` flag that is a boolean or an object (`settingsForm: true`, `cloudflare: {…}`).
bool _truthy(Object? value) => value == true || value is Map && value.isNotEmpty;
