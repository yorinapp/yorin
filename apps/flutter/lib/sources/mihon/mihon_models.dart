/// The JSON forms of the extension host protocol (docs/flutter-rewrite.md section 5), as Yorin Server, the iOS
/// runtime (`LocalExtensionModels.swift`) and the Android plugin write them. No Flutter imports.
library;

import '../../domain/manga.dart';

/// Extension families, as the host says them (`family`); absent means manga.
abstract final class MihonFamily {
  static const manga = 'manga';
  static const anime = 'anime';
}

/// A source of an installed extension (`sources`, `install`). Its id is a string in JSON: it exceeds 2^53.
class MihonSourceInfo {
  const MihonSourceInfo({
    required this.id,
    required this.name,
    required this.lang,
    this.supportsLatest = false,
    this.pkgName,
    this.baseUrl,
    this.configurable = false,
    this.family,
    this.headers = const {},
    this.novel = false,
    this.format,
    this.legacyIds = const [],
  });

  factory MihonSourceInfo.fromJson(Map<String, Object?> json) => MihonSourceInfo(
        id: _id(json['id']),
        name: (json['name'] as String?) ?? '',
        lang: (json['lang'] as String?) ?? '',
        supportsLatest: (json['supportsLatest'] as bool?) ?? false,
        pkgName: json['pkgName'] as String?,
        baseUrl: json['baseUrl'] as String?,
        configurable: (json['configurable'] as bool?) ?? false,
        family: json['family'] as String?,
        novel: json['novel'] == true,
        format: json['format'] as String?,
        legacyIds: [
          for (final value in (json['legacyIds'] as List?) ?? const [])
            if (value is String) ?int.tryParse(value),
        ],
        headers: {
          for (final MapEntry(:key, :value) in ((json['headers'] as Map?) ?? const {}).entries)
            if (value is String) key as String: value,
        },
      );

  /// Mihon's 63-bit source id, the same on every platform and in backups.
  final int id;
  final String name;
  final String lang;
  final bool supportsLatest;
  final String? pkgName;
  final String? baseUrl;
  final bool configurable;
  final String? family;

  /// A Tsundoku source (`isNovelSource` with `fetchPageText`): its chapters are text, so Novels lists it, not Manga
  /// ([MihonNovels], docs/sources-everywhere.md).
  final bool novel;

  /// The source's request headers (Android's host only), sent with cover images.
  final Map<String, String> headers;

  /// Ids the host listed this source under before (a hosted IReader source's own `id`): what is saved under one moves
  /// to [id] ([legacyNovelIdMoves]).
  final List<int> legacyIds;

  /// `kotatsu`, `shosetsu` or `ireader` for a source of the hosted formats (`hosted.install`); null for Mihon and Aniyomi.
  final String? format;

  Map<String, Object?> toJson() => {
        'id': id.toString(),
        'name': name,
        'lang': lang,
        'supportsLatest': supportsLatest,
        'pkgName': pkgName,
        'baseUrl': baseUrl,
        'configurable': configurable,
        'family': family,
        'novel': novel,
        'format': format,
        'headers': headers,
        if (legacyIds.isNotEmpty) 'legacyIds': [for (final id in legacyIds) id.toString()],
      };

  bool get isAnime => family == MihonFamily.anime;

  /// The id as the host takes it back.
  String get hostId => id.toString();

  static int _id(Object? value) => switch (value) {
        final String text => int.parse(text),
        final int number => number,
        _ => throw FormatException('a source id must be a string, not $value'),
      };
}

/// An installed extension (`install`, `installed`).
class MihonInstalledExtension {
  const MihonInstalledExtension({
    required this.pkgName,
    required this.name,
    required this.versionName,
    required this.versionCode,
    required this.libVersion,
    required this.lang,
    required this.sources,
    this.family,
    this.isShared = false,
    this.loaded = true,
    this.reason,
    this.message,
    this.signatureHash,
    this.iconPath,
    this.systemInstall = false,
    this.contentWarning,
    this.format,
  });

  factory MihonInstalledExtension.fromJson(Map<String, Object?> json) => MihonInstalledExtension(
        pkgName: json['pkgName']! as String,
        name: (json['name'] as String?) ?? '',
        versionName: (json['versionName'] as String?) ?? '',
        versionCode: (json['versionCode'] as num?)?.toInt() ?? 0,
        libVersion: (json['libVersion'] as num?)?.toDouble() ?? 0,
        lang: (json['lang'] as String?) ?? '',
        sources: _list(json['sources']).map(MihonSourceInfo.fromJson).toList(),
        family: json['family'] as String?,
        isShared: json['isShared'] == true,
        loaded: json['loaded'] != false,
        reason: json['reason'] as String?,
        message: json['message'] as String?,
        signatureHash: json['signatureHash'] as String?,
        iconPath: json['iconPath'] as String?,
        systemInstall: json['systemInstall'] == true,
        contentWarning: json['contentWarning'] as String?,
        format: json['format'] as String?,
      );

  final String pkgName;
  final String name;
  final String versionName;
  final int versionCode;
  final double libVersion;
  final String lang;
  final List<MihonSourceInfo> sources;

  /// The extension's own icon, as a PNG file the host drew from its package (native `ExtensionIconFetcher`).
  final String? iconPath;

  /// An update was handed to Android's installer (a shared extension): this is still the version in use, and the
  /// system's package broadcast reloads the extension once the update is installed.
  final bool systemInstall;

  /// `SAFE`, `MIXED` or `NSFW` (native `ContentWarning`), when the host says.
  final String? contentWarning;
  final String? family;

  /// `kotatsu`, `shosetsu` or `ireader` for a hosted extension; null for Mihon and Aniyomi.
  final String? format;

  /// The saved form, for the extensions remembered from a Yorin server.
  Map<String, Object?> toJson() => {
        'pkgName': pkgName,
        'name': name,
        'versionName': versionName,
        'versionCode': versionCode,
        'libVersion': libVersion,
        'lang': lang,
        'sources': [for (final s in sources) s.toJson()],
        'family': family,
        'format': format,
      };

  /// Installed system-wide as its own app (by Mihon, Keiyoushi's installer or Aniyomi), not in this app's private
  /// folder: native's "shared" extension. Uninstalling it opens Android's uninstall.
  final bool isShared;

  /// False for an installed extension that did not load (native `Extension.NotLoaded`); [reason] says why.
  final bool loaded;

  /// The host's reason code when not [loaded]: `untrusted`, `unsupportedLibVersion`, `unsigned`, `malformed`,
  /// `filtered` or `failed`.
  final String? reason;
  final String? message;

  /// The signer an untrusted extension is trusted by (native `Reason.Untrusted.signatureHash`).
  final String? signatureHash;

  bool get isUntrusted => !loaded && reason == 'untrusted';

  /// The name without the "Tachiyomi: " or "Aniyomi: " prefix.
  String get displayName => stripFamilyPrefix(name);
}

/// An extension a repository offers (`repo` → `extensions`).
class MihonAvailableExtension {
  const MihonAvailableExtension({
    required this.name,
    required this.pkg,
    required this.apkUrl,
    required this.libVersion,
    required this.versionCode,
    required this.versionName,
    required this.lang,
    this.iconUrl,
    this.contentWarning,
    this.family,
    this.sources = const [],
  });

  factory MihonAvailableExtension.fromJson(Map<String, Object?> json) => MihonAvailableExtension(
        name: (json['name'] as String?) ?? '',
        pkg: json['pkg']! as String,
        apkUrl: json['apkUrl']! as String,
        iconUrl: json['iconUrl'] as String?,
        libVersion: (json['libVersion'] as num?)?.toDouble() ?? 0,
        versionCode: (json['versionCode'] as num?)?.toInt() ?? 0,
        versionName: (json['versionName'] as String?) ?? '',
        lang: (json['lang'] as String?) ?? '',
        contentWarning: json['contentWarning'] as String?,
        family: json['family'] as String?,
        sources: _list(json['sources']).map(MihonAvailableSource.fromJson).toList(),
      );

  /// The sources the extension offers, each with its own language (native `Extension.Available.sources`).
  final List<MihonAvailableSource> sources;

  final String name;
  final String pkg;
  final String apkUrl;
  final String? iconUrl;
  final double libVersion;
  final int versionCode;
  final String versionName;
  final String lang;
  final String? contentWarning;
  final String? family;

  bool get isAnime => family == MihonFamily.anime;

  /// Lib versions the hosts run (contracts/fixtures/extension-host/support-check.json).
  static const supportedLibVersions = [1.4, 1.6];
  static const supportedAnimeLibVersions = [14.0, 16.0, 17.0];

  bool get isSupportedLib => (isAnime ? supportedAnimeLibVersions : supportedLibVersions).contains(libVersion);

  String get displayName => stripFamilyPrefix(name);
}

/// One source of an available extension (`repo` → `extensions[].sources`): Mihon lists a multi-language extension once,
/// with a source per language.
class MihonAvailableSource {
  const MihonAvailableSource({required this.id, required this.name, required this.lang, this.baseUrl});

  factory MihonAvailableSource.fromJson(Map<String, Object?> json) => MihonAvailableSource(
        id: (json['id'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        lang: (json['lang'] as String?) ?? '',
        baseUrl: json['baseUrl'] as String?,
      );

  /// The source id as the host writes it (a string: it exceeds 2^53).
  final String id;
  final String name;
  final String lang;
  final String? baseUrl;
}

/// A repository's answer (`repo`): its store's name and signing key, and its extensions.
class MihonRepository {
  const MihonRepository({required this.indexUrl, required this.name, this.signingKey, required this.extensions});

  factory MihonRepository.fromJson(Map<String, Object?> json) {
    final store = (json['store']! as Map).cast<String, Object?>();
    return MihonRepository(
      indexUrl: store['indexUrl']! as String,
      name: (store['name'] as String?) ?? '',
      signingKey: store['signingKey'] as String?,
      extensions: _list(json['extensions']).map(MihonAvailableExtension.fromJson).toList(),
    );
  }

  final String indexUrl;
  final String name;
  final String? signingKey;
  final List<MihonAvailableExtension> extensions;
}

String stripFamilyPrefix(String name) {
  for (final prefix in const ['Tachiyomi: ', 'Aniyomi: ']) {
    if (name.startsWith(prefix)) return name.substring(prefix.length);
  }
  return name;
}

/// Manga, chapters and pages in the host's JSON (Mihon's field names in camelCase; `genre` is one string).
abstract final class MihonJson {
  static Map<String, Object?> manga(SourceManga manga, {Map<String, Object?>? memo}) => {
        'url': manga.url,
        'title': manga.title,
        'artist': ?manga.artist,
        'author': ?manga.author,
        'description': ?manga.description,
        if (manga.genres.isNotEmpty) 'genre': manga.genres.join(', '),
        'status': manga.status.code,
        'thumbnailUrl': ?manga.thumbnailUrl,
        'initialized': manga.initialized,
        'memo': ?memo,
      };

  static Map<String, Object?> chapter(SourceChapter chapter, {Map<String, Object?>? memo}) => {
        'url': chapter.url,
        'name': chapter.name,
        'dateUpload': chapter.dateUpload,
        'chapterNumber': chapter.chapterNumber,
        'scanlator': ?chapter.scanlator,
        'memo': ?memo,
      };

  static Map<String, Object?> page(ReaderPage page) => {
        'index': page.index,
        'url': page.url,
        'imageUrl': ?page.imageUrl,
      };

  static MangasPage mangasPage(Object? result) {
    final json = _map(result);
    return MangasPage(
      _list(json['mangas']).map(SourceManga.fromJson).toList(),
      hasNextPage: (json['hasNextPage'] as bool?) ?? false,
    );
  }
}

Map<String, Object?> _map(Object? value) => switch (value) {
      final Map<Object?, Object?> map => map.cast<String, Object?>(),
      _ => throw FormatException('expected a JSON object, not $value'),
    };

List<Map<String, Object?>> _list(Object? value) => switch (value) {
      final List<Object?> list => [for (final item in list) _map(item)],
      null => const [],
      _ => throw FormatException('expected a JSON array, not $value'),
    };

/// [value] as a JSON object (for results the callers decode themselves).
Map<String, Object?> mihonObject(Object? value) => _map(value);

/// [value] as a list of JSON objects.
List<Map<String, Object?>> mihonObjects(Object? value) => _list(value);
