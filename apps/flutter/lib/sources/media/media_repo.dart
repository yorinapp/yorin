import 'dart:convert';

import '../js/js_shim_scripts.dart' show MangaShimFormat;
import '../runtime/source_ids.dart';
import 'media_errors.dart';
import 'media_json.dart';
import 'media_prelude.dart';
import 'shim_formats.dart';
import '../../l10n/l10n.dart';

/// The two repository formats media sources come from.
enum MediaRepoFormat {
  /// Our `media.json`: an array of entries with `kind: "media"`. Scripts must match their `sha256`.
  shiori,

  /// A Zangetsu provider repo: `{sources: […]}`. Scripts are trusted on first use and shown as unverified.
  zangetsu,

  /// One Sora module (its JSON, `sourceName` and `scriptUrl`): a source through `sora-shim.js`. Trusted on first use,
  /// unverified like Zangetsu's.
  sora,

  /// A Hayase extension manifest: torrent, subtitle and web-seed sources through `hayase-shim.js`. They are not
  /// browsable sources: their offers join the stream lists ([MediaSourceManager.offerSources]).
  hayase,

  /// A Paperback repository (`versioning.json`, 0.9 and 0.8): manga sources through `paperback-shim.js`.
  paperback,

  /// A Mana source list (`sources.json`): manga sources through `mana-shim.js`.
  mana,

  /// A Suwatte runner list (`runners.json`): manga sources through `suwatte-shim.js`.
  suwatte,

  /// A Seanime extension manifest: a manga provider (a manga source), an online-streaming provider (a media source)
  /// or an anime torrent provider (feeds the stream lists like a Hayase extension) through `seanime-shim.js`.
  seanime,
}

/// Source ids for media sources: `md5("<repoURL>|<id>")` (the manga id shape), so a source keeps its id across
/// versions and the same id in two repositories stays two sources.
int mediaSourceId(String repository, String scriptId) => md5SourceId('$repository|$scriptId');

/// One source a repository offers.
class MediaRepoEntry {
  const MediaRepoEntry({
    required this.repository,
    required this.format,
    required this.scriptId,
    required this.name,
    this.lang = '',
    this.types = const ['anime'],
    this.pkg,
    this.version = '',
    this.versionCode,
    required this.scriptUrl,
    this.sha256,
    this.iconUrl,
    this.nsfw = false,
    this.mediaApi = 1,
    this.baseUrl,
    this.hasSettings = false,
    this.module,
    this.unsupportedReason,
  });

  final Uri repository;
  final MediaRepoFormat format;

  /// The source's `id`: its `__SOURCE_ID`, stable across versions.
  final String scriptId;
  final String name;
  final String lang;

  /// `anime`, `movie`, `tv`.
  final List<String> types;

  /// Our package name (`en.testmedia`); null for Zangetsu entries.
  final String? pkg;

  /// For display: `versionName` (ours) or `version` (Zangetsu).
  final String version;

  /// Ours only: updates are offered when it grows.
  final int? versionCode;
  final Uri scriptUrl;

  /// Required for ours; optional for Zangetsu (enforced when present).
  final String? sha256;
  final Uri? iconUrl;
  final bool nsfw;
  final int mediaApi;
  final String? baseUrl;
  final bool hasSettings;

  /// The shim's own description of the source: a Sora module's JSON text, a Hayase manifest entry's JSON text.
  final String? module;

  /// Why this device can't run it, in words (a Hayase Usenet extension); null when it can.
  final String? unsupportedReason;

  /// A Hayase extension or a Seanime torrent provider: it feeds the stream lists instead of being browsed.
  bool get isOffer => format == MediaRepoFormat.hayase || (format == MediaRepoFormat.seanime && _moduleKind == 'torrent');

  /// A manga source from a shim format (Paperback, Mana, Suwatte, a Seanime manga provider): it installs as a JS
  /// manga extension (`JsExtensionManager.installShim`), not as a media source.
  bool get isMangaShim =>
      format == MediaRepoFormat.paperback ||
      format == MediaRepoFormat.mana ||
      format == MediaRepoFormat.suwatte ||
      (format == MediaRepoFormat.seanime && _moduleKind == 'manga');

  /// The shim format a manga source installs through; null for the others.
  MangaShimFormat? get mangaShimFormat => !isMangaShim
      ? null
      : switch (format) {
          MediaRepoFormat.paperback => MangaShimFormat.paperback,
          MediaRepoFormat.mana => MangaShimFormat.mana,
          MediaRepoFormat.suwatte => MangaShimFormat.suwatte,
          _ => MangaShimFormat.seanime,
        };

  String? get _moduleKind {
    final text = module;
    if (text == null) return null;
    try {
      final entry = jsonDecode(text);
      return entry is Map ? entry['kind'] as String? : null;
    } on FormatException {
      return null;
    }
  }

  /// A Hayase extension's kind from its manifest entry (`torrent`, `subtitle`, `webseed`, `nzb`), or a Seanime
  /// torrent provider's (`torrent`); null for the others.
  String? get offerKind => isOffer ? _moduleKind : null;

  /// Library entries are keyed by this.
  int get id => mediaSourceId(repository.toString(), scriptId);

  /// Ours is signed by hash; a Zangetsu script is trusted on first use: show an Unverified badge.
  bool get isVerified => format == MediaRepoFormat.shiori;

  /// Whether this app's prelude can run it.
  bool get isSupported => mediaApi <= MediaPrelude.mediaApi && unsupportedReason == null;

  /// Whether this entry is a newer version than [installed] of the same source.
  bool isNewerThan(MediaRepoEntry installed) {
    final code = versionCode;
    final current = installed.versionCode;
    if (code != null && current != null && format == MediaRepoFormat.shiori) return code > current;
    return SemanticVersion(version).compareTo(SemanticVersion(installed.version)) > 0;
  }

  Map<String, Object?> toJson() => {
        'repository': repository.toString(),
        'format': format.name,
        'scriptID': scriptId,
        'name': name,
        'lang': lang,
        'types': types,
        'pkg': ?pkg,
        'version': version,
        'versionCode': ?versionCode,
        'scriptURL': scriptUrl.toString(),
        'sha256': ?sha256,
        'iconURL': ?iconUrl?.toString(),
        'nsfw': nsfw,
        'mediaApi': mediaApi,
        'baseUrl': ?baseUrl,
        'hasSettings': hasSettings,
        'module': ?module,
        'unsupportedReason': ?unsupportedReason,
      };

  factory MediaRepoEntry.fromJson(Map<String, Object?> json) => MediaRepoEntry(
        repository: Uri.parse(json['repository']! as String),
        format: MediaRepoFormat.values.where((f) => f.name == json['format']).firstOrNull ?? MediaRepoFormat.shiori,
        scriptId: json['scriptID']! as String,
        name: (json['name'] as String?) ?? '',
        lang: (json['lang'] as String?) ?? '',
        types: jsonStrings(json['types']),
        pkg: json['pkg'] as String?,
        version: (json['version'] as String?) ?? '',
        versionCode: jsonInt(json['versionCode']),
        scriptUrl: Uri.parse(json['scriptURL']! as String),
        sha256: json['sha256'] as String?,
        iconUrl: json['iconURL'] is String ? Uri.tryParse(json['iconURL']! as String) : null,
        nsfw: json['nsfw'] == true,
        mediaApi: jsonInt(json['mediaApi']) ?? 1,
        baseUrl: json['baseUrl'] as String?,
        hasSettings: json['hasSettings'] == true,
        module: json['module'] as String?,
        unsupportedReason: json['unsupportedReason'] as String?,
      );
}

/// A fetched repository index.
class MediaRepoIndex {
  const MediaRepoIndex({required this.repository, required this.format, required this.name, required this.entries});
  final Uri repository;
  final MediaRepoFormat format;
  final String name;
  final List<MediaRepoEntry> entries;
}

/// Reads either repository format (MangaKit `MediaRepoParser`).
abstract final class MediaRepoParser {
  static MediaRepoIndex parse(List<int> data, Uri repository) {
    Object? json;
    try {
      json = jsonDecode(utf8.decode(data, allowMalformed: true));
    } on FormatException {
      throw MediaRuntimeException.repository(currentL10n().coreRepoNotJson);
    }
    if (json is List) {
      final entries = json.where((e) => e is Map && e['kind'] == 'media').toList();
      if (json.isNotEmpty && entries.isEmpty) {
        throw MediaRuntimeException.repository(currentL10n().coreRepoMangaIndex);
      }
      return MediaRepoIndex(
        repository: repository,
        format: MediaRepoFormat.shiori,
        name: displayName(repository),
        entries: [for (final e in entries) _shiori(jsonObject(e)!, repository)],
      );
    }
    if (json is Map && ShimFormats.isSoraModule(json)) {
      return MediaRepoIndex(repository: repository, format: MediaRepoFormat.sora, name: jsonNonEmpty(json['sourceName']) ?? displayName(repository), entries: [_sora(json.cast<String, Object?>(), repository)]);
    }
    final sources = json is Map ? json['sources'] : null;
    if (json is Map && sources is List) {
      return MediaRepoIndex(
        repository: repository,
        format: MediaRepoFormat.zangetsu,
        name: jsonNonEmpty(json['name']) ?? displayName(repository),
        entries: [for (final e in sources) ?_zangetsu(jsonObject(e) ?? const {}, repository)],
      );
    }
    throw MediaRuntimeException.repository(currentL10n().coreRepoNotMedia('{"sources": […]}'));
  }

  static MediaRepoEntry _shiori(Map<String, Object?> json, Uri repository) {
    final file = jsonNonEmpty(json['file']);
    final sha = jsonNonEmpty(json['sha256']);
    final id = jsonNonEmpty(json['id']);
    if (file == null || sha == null || id == null) {
      throw MediaRuntimeException.repository(currentL10n().coreRepoEntryIncomplete(jsonString(json['name']) ?? '?'));
    }
    final scriptUrl = _resolve(repository, file);
    if (scriptUrl == null) {
      throw MediaRuntimeException.repository(currentL10n().coreRepoEntryIncomplete(jsonString(json['name']) ?? '?'));
    }
    final icon = jsonNonEmpty(json['icon']);
    return MediaRepoEntry(
      repository: repository,
      format: MediaRepoFormat.shiori,
      scriptId: id,
      name: jsonString(json['name']) ?? id,
      lang: jsonString(json['lang']) ?? '',
      types: _types(json['type']),
      pkg: jsonNonEmpty(json['pkg']),
      version: jsonString(json['versionName']) ?? jsonString(json['versionCode']) ?? '',
      versionCode: jsonInt(json['versionCode']) ?? 0,
      scriptUrl: scriptUrl,
      sha256: sha.toLowerCase(),
      iconUrl: icon == null ? null : _resolve(repository, icon),
      nsfw: jsonBool(json['nsfw']) ?? false,
      mediaApi: jsonInt(json['mediaApi']) ?? 1,
      baseUrl: jsonNonEmpty(json['baseUrl']),
      hasSettings: jsonBool(json['hasSettings']) ?? false,
    );
  }

  /// A Sora module: the source is keyed by the module JSON's address (the media sources' id rule), its script is the
  /// module's `scriptUrl` and the module's own text rides along for the shim.
  static MediaRepoEntry _sora(Map<String, Object?> json, Uri repository) {
    final name = jsonString(json['sourceName']) ?? '';
    final script = jsonNonEmpty(json['scriptUrl']);
    final scriptUrl = script == null ? null : _resolve(repository, script);
    if (scriptUrl == null) {
      throw MediaRuntimeException.repository(currentL10n().coreRepoEntryIncomplete(name));
    }
    final icon = jsonNonEmpty(json['iconUrl']);
    final language = jsonString(json['language']) ?? '';
    return MediaRepoEntry(
      repository: repository,
      format: MediaRepoFormat.sora,
      scriptId: 'sora',
      name: name,
      lang: ShimFormats.soraLanguage(language),
      types: ShimFormats.soraTypes(json['type']),
      version: jsonString(json['version']) ?? '0',
      scriptUrl: scriptUrl,
      iconUrl: icon == null ? null : _resolve(repository, icon),
      baseUrl: jsonNonEmpty(json['baseUrl']),
      module: jsonEncode(json),
    );
  }

  /// `file` (or `url`/`script`/`path`) and `logo` resolve against the manifest's URL; entries without a script are
  /// skipped.
  static MediaRepoEntry? _zangetsu(Map<String, Object?> json, Uri repository) {
    final file = ['file', 'url', 'script', 'path'].map((k) => jsonNonEmpty(json[k])).nonNulls.firstOrNull;
    if (file == null) return null;
    final Uri scriptUrl;
    try {
      scriptUrl = repository.resolve(file);
    } on FormatException {
      return null;
    }
    final stem = _stem(scriptUrl);
    final logo = jsonNonEmpty(json['logo']) ?? jsonNonEmpty(json['icon']);
    return MediaRepoEntry(
      repository: repository,
      format: MediaRepoFormat.zangetsu,
      scriptId: jsonNonEmpty(json['id']) ?? stem,
      name: jsonNonEmpty(json['name']) ?? stem,
      lang: jsonString(json['lang']) ?? '',
      types: _types(json['type'] ?? json['types']),
      version: jsonString(json['version']) ?? '0',
      scriptUrl: scriptUrl,
      sha256: jsonNonEmpty(json['sha256'])?.toLowerCase(),
      iconUrl: logo == null ? null : _resolve(repository, logo),
      nsfw: jsonBool(json['nsfw']) ?? false,
      mediaApi: jsonInt(json['mediaApi']) ?? 1,
      baseUrl: jsonNonEmpty(json['baseUrl']),
      hasSettings: jsonBool(json['hasSettings']) ?? false,
    );
  }

  /// [reference] against [base]; null when it is not a URL (iOS `URL(string:relativeTo:)` returning nil).
  static Uri? _resolve(Uri base, String reference) {
    try {
      return base.resolve(reference);
    } on FormatException {
      return null;
    }
  }

  static String _stem(Uri url) {
    final last = url.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? '';
    final dot = last.lastIndexOf('.');
    return dot > 0 ? last.substring(0, dot) : last;
  }

  static List<String> _types(Object? json) {
    if (json == null) return const ['anime'];
    final single = jsonNonEmpty(json);
    if (single != null) return [single];
    final list = jsonStrings(json);
    return list.isEmpty ? const ['anime'] : list;
  }

  /// `owner/repo` for GitHub raw URLs, else the host.
  static String displayName(Uri url) {
    final host = url.host.isEmpty ? url.toString() : url.host;
    final parts = url.pathSegments.where((s) => s.isNotEmpty).toList();
    if (host == 'raw.githubusercontent.com' && parts.length >= 2) return '${parts[0]}/${parts[1]}';
    return host;
  }
}

/// A lenient semantic version: dot-separated numbers (missing ones are 0), then an optional pre-release, which sorts
/// before the release (`1.2.0-beta < 1.2.0`). A leading `v` is ignored.
class SemanticVersion implements Comparable<SemanticVersion> {
  factory SemanticVersion(String text) {
    var core = text.trim();
    if (core.toLowerCase().startsWith('v')) core = core.substring(1);
    core = core.split('+').first;
    final dash = core.indexOf('-');
    final numbers = (dash < 0 ? core : core.substring(0, dash))
        .split('.')
        .where((p) => p.isNotEmpty)
        .map((p) => int.tryParse(RegExp(r'^\d*').firstMatch(p)!.group(0)!) ?? 0)
        .toList();
    return SemanticVersion._(numbers, dash < 0 ? null : core.substring(dash + 1));
  }

  const SemanticVersion._(this.numbers, this.prerelease);

  final List<int> numbers;
  final String? prerelease;

  @override
  int compareTo(SemanticVersion other) {
    final count = [numbers.length, other.numbers.length, 3].reduce((a, b) => a > b ? a : b);
    for (var i = 0; i < count; i++) {
      final left = i < numbers.length ? numbers[i] : 0;
      final right = i < other.numbers.length ? other.numbers[i] : 0;
      if (left != right) return left.compareTo(right);
    }
    final a = prerelease;
    final b = other.prerelease;
    if (a != null && b != null) return _numericCompare(a, b);
    if (a != null) return -1;
    if (b != null) return 1;
    return 0;
  }

  @override
  bool operator ==(Object other) => other is SemanticVersion && compareTo(other) == 0;

  @override
  int get hashCode {
    final trimmed = [...numbers];
    while (trimmed.isNotEmpty && trimmed.last == 0) {
      trimmed.removeLast();
    }
    return Object.hash(Object.hashAll(trimmed), prerelease);
  }

  /// Foundation's `.numeric` compare: runs of digits compare by value.
  static int _numericCompare(String a, String b) {
    final pattern = RegExp(r'\d+|\D+');
    final left = pattern.allMatches(a).map((m) => m.group(0)!).toList();
    final right = pattern.allMatches(b).map((m) => m.group(0)!).toList();
    for (var i = 0; i < left.length && i < right.length; i++) {
      final x = int.tryParse(left[i]);
      final y = int.tryParse(right[i]);
      final order = x != null && y != null ? x.compareTo(y) : left[i].compareTo(right[i]);
      if (order != 0) return order;
    }
    return left.length.compareTo(right.length);
  }
}
