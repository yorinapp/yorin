import 'dart:convert';

import 'media_errors.dart';
import 'media_json.dart';
import 'media_repo.dart';

/// Reads the repository files of the shim formats into [MediaRepoIndex]es (contracts/source-shims/README.md, "Manga
/// context": which entry and which code each format's `load` takes). Pure: no network and no script.
abstract final class ShimRepos {
  /// Paperback: an object with `builtWith` and `sources` (`versioning.json`).
  static bool isPaperback(Object? json) => json is Map && json.containsKey('builtWith') && json['sources'] is List;

  /// Mana: an object with `sources` and `repositoryName`.
  static bool isMana(Object? json) => json is Map && json['sources'] is List && json.containsKey('repositoryName');

  /// Suwatte: an object with `runners`.
  static bool isSuwatte(Object? json) =>
      json is Map && (json['runners'] is List || (json['sources'] is List && (json.containsKey('listName') || json.containsKey('catalogVersion'))));

  /// Seanime: an object with `manifestURI` and a `type` ending in `-provider`.
  static bool isSeanime(Object? json) =>
      json is Map && json.containsKey('manifestURI') && '${json['type'] ?? ''}'.endsWith('-provider');

  /// A Seanime marketplace: a list of manifests (`id`, `type` and `manifestURI` or `payloadURI`).
  static bool isSeanimeMarketplace(Object? json) =>
      json is List &&
      json.isNotEmpty &&
      json.every((e) => e is Map && e.containsKey('id') && e.containsKey('type')) &&
      json.any((e) => e is Map && (e.containsKey('manifestURI') || e.containsKey('payloadURI')));

  /// A Paperback repository at [repository] (the folder; `versioning.json` is in it). A source's code is
  /// `<repository>/<id>/source.js` (0.8 toolchain) or `<id>/index.js` (0.9).
  static MediaRepoIndex paperback(Map<String, Object?> json, Uri repository) {
    final base = _folder(repository);
    final built = jsonObject(json['builtWith']) ?? const {};
    final version = jsonString(built['types']) ?? jsonString(built['toolchain']) ?? '';
    final oldBundle = version.startsWith('0.') && !version.startsWith('0.9');
    final entries = <MediaRepoEntry>[];
    for (final raw in json['sources']! as List) {
      final s = jsonObject(raw);
      final id = jsonNonEmpty(s?['id']);
      if (s == null || id == null) continue;
      final rating = jsonString(s['contentRating'])?.toUpperCase() ?? 'SAFE';
      // 0.8 intents: 1 is chapters, 2 is tracking. A tracker without chapters has nothing to read.
      final tracker = oldBundle && (int.tryParse('${s['intents']}') ?? 0) & 3 == 2;
      entries.add(MediaRepoEntry(
        repository: base,
        format: MediaRepoFormat.paperback,
        scriptId: id,
        name: jsonNonEmpty(s['name']) ?? id,
        lang: _language(s['language']),
        types: const ['manga'],
        version: jsonString(s['version']) ?? '0',
        scriptUrl: base.resolve('${Uri.encodeComponent(id)}/${oldBundle ? 'source.js' : 'index.js'}'),
        unsupportedReason: tracker ? 'Paperback trackers are not supported in Yorin' : null,
        nsfw: rating == 'ADULT' || rating == 'NSFW',
        baseUrl: jsonNonEmpty(s['websiteBaseURL']),
        module: jsonEncode({'source': s, 'builtWith': built, 'repoUrl': base.toString().replaceFirst(RegExp(r'/$'), '')}),
      ));
    }
    final repo = jsonObject(json['repository']);
    return MediaRepoIndex(
      repository: base,
      format: MediaRepoFormat.paperback,
      name: jsonNonEmpty(repo?['name']) ?? MediaRepoParser.displayName(base),
      entries: entries,
    );
  }

  /// A Mana source list at [repository] (`sources.json`): a source's code is `sources/<path>.mana` next to it.
  static MediaRepoIndex mana(Map<String, Object?> json, Uri repository) => _list(
        json,
        repository,
        format: MediaRepoFormat.mana,
        listKey: 'sources',
        folder: 'sources',
        extension: 'mana',
        nameKey: 'repositoryName',
        entryKey: 'source',
        urlKey: 'repoUrl',
        tracker: 'Mana trackers are not supported in Yorin yet',
      );

  /// A Suwatte runner list at [repository] (`runners.json`): a runner's code is `runners/<path>.stt` next to it.
  static MediaRepoIndex suwatte(Map<String, Object?> json, Uri repository) => _list(
        json,
        repository,
        format: MediaRepoFormat.suwatte,
        listKey: json['runners'] is List ? 'runners' : 'sources',
        folder: json['runners'] is List ? 'runners' : 'sources',
        extension: 'stt',
        nameKey: 'listName',
        entryKey: 'runner',
        urlKey: 'listUrl',
        tracker: 'Suwatte trackers are not supported in Yorin yet',
      );

  static MediaRepoIndex _list(
    Map<String, Object?> json,
    Uri repository, {
    required MediaRepoFormat format,
    required String listKey,
    required String folder,
    required String extension,
    required String nameKey,
    required String entryKey,
    required String urlKey,
    required String tracker,
  }) {
    final entries = <MediaRepoEntry>[];
    for (final raw in json[listKey]! as List) {
      final s = jsonObject(raw);
      final id = jsonNonEmpty(s?['id']);
      final path = jsonNonEmpty(s?['path']);
      if (s == null || id == null || path == null) continue;
      final environment = jsonString(s['environment'])?.toLowerCase();
      final runnable = environment == null || environment == 'source' || environment == 'jsc' || environment == '0';
      final novels = format == MediaRepoFormat.suwatte && ((s['capabilities'] as List?) ?? const []).contains('novels');
      entries.add(MediaRepoEntry(
        repository: repository,
        format: format,
        scriptId: id,
        name: jsonNonEmpty(s['name']) ?? id,
        lang: _language(s['supportedLanguages'] ?? s['languages']),
        types: const ['manga'],
        version: jsonString(s['version']) ?? '0',
        scriptUrl: _code(repository, folder, path, extension),
        baseUrl: jsonNonEmpty(s['website']),
        nsfw: _adult(s),
        module: jsonEncode({entryKey: s, urlKey: repository.toString()}),
        unsupportedReason: runnable ? (novels ? 'Suwatte novel sources are not supported in Yorin yet' : null) : tracker,
      ));
    }
    return MediaRepoIndex(
      repository: repository,
      format: format,
      name: jsonNonEmpty(json[nameKey]) ?? MediaRepoParser.displayName(repository),
      entries: entries,
    );
  }

  /// A Seanime extension manifest: [parsed] is the shim's `parseManifest` result (kind, support, payload address,
  /// settings), [raw] the manifest object. One entry; a plugin, a TypeScript or Go extension comes with its reason.
  static MediaRepoIndex seanime(Map<String, Object?> raw, Map<String, Object?> parsed, Uri repository) {
    final kind = jsonString(parsed['kind']) ?? 'unknown';
    final manga = kind == 'manga';
    final inline = jsonNonEmpty(raw['payload']) != null;
    final payload = jsonNonEmpty(parsed['payloadUrl']);
    final icon = jsonNonEmpty(parsed['icon']);
    final id = jsonNonEmpty(parsed['id']) ?? 'extension';
    return MediaRepoIndex(
      repository: repository,
      format: MediaRepoFormat.seanime,
      name: jsonNonEmpty(parsed['name']) ?? id,
      entries: [
        MediaRepoEntry(
          repository: repository,
          format: MediaRepoFormat.seanime,
          scriptId: id,
          name: jsonNonEmpty(parsed['name']) ?? id,
          lang: _language(parsed['lang']),
          types: manga ? const ['manga'] : const ['anime'],
          version: jsonString(parsed['version']) ?? '0',
          scriptUrl: payload == null ? repository : Uri.parse(payload),
          iconUrl: icon == null ? null : Uri.tryParse(icon),
          nsfw: jsonBool(parsed['nsfw']) ?? false,
          baseUrl: jsonNonEmpty(parsed['website']),
          hasSettings: ((parsed['settings'] as List?) ?? const []).isNotEmpty,
          module: jsonEncode({
            'manifest': raw,
            'manifestUrl': repository.toString(),
            'kind': kind,
            'inline': inline,
          }),
          unsupportedReason: parsed['supported'] == false
              ? (jsonNonEmpty(parsed['reason']) ?? 'This extension cannot run here')
              : (!inline && payload == null && seanimeOwnManifest(raw, repository) == null
                  ? 'The extension has no code to download'
                  : null),
        ),
      ],
    );
  }

  /// Whether a marketplace row names a manifest or code at all; one that does not is left out of the list.
  static bool seanimeHasAddress(Map<Object?, Object?> row) =>
      const ['manifestURI', 'payloadURI', 'payload'].any((key) => jsonNonEmpty(row[key]) != null);

  /// The manifest a summary row has to fetch before it installs, or null when it carries its code already.
  static Uri? seanimeOwnManifest(Map<String, Object?> row, Uri address) {
    if (jsonNonEmpty(row['payload']) != null || row.containsKey('payloadURI')) return null;
    final link = jsonNonEmpty(row['manifestURI']);
    final url = link == null ? null : Uri.tryParse(link);
    if (url == null) return null;
    final resolved = address.resolveUri(url);
    return resolved.isScheme('http') || resolved.isScheme('https') ? resolved : null;
  }

  /// [seanimeOwnManifest] of a repository entry.
  static Uri? seanimeSummaryManifest(MediaRepoEntry entry) {
    final manifest = jsonObject(jsonObject(jsonDecode(entry.module ?? '{}'))?['manifest']);
    return manifest == null ? null : seanimeOwnManifest(manifest, entry.repository);
  }

  /// A Seanime manifest's inline code, or null when its payload is downloaded.
  static String? seanimeInlinePayload(MediaRepoEntry entry) {
    final text = entry.module;
    if (text == null) return null;
    final module = jsonObject(jsonDecode(text));
    if (module?['inline'] != true) return null;
    return jsonNonEmpty(jsonObject(module?['manifest'])?['payload']);
  }

  /// What `load` takes as its entry argument (`module` without the app's own keys).
  static String loadEntry(MediaRepoEntry entry) {
    final module = jsonObject(jsonDecode(entry.module ?? '{}')) ?? const {};
    return jsonEncode(jsonRemoving(module, const {'kind', 'inline'}));
  }

  /// The pre-parsed manifest error for a body that is not one.
  static MediaRuntimeException notRecognised(String name) => MediaRuntimeException.repository('not a $name repository');

  /// `<folder of the list>/<folder>/<path>.<extension>`, each part encoded.
  static Uri _code(Uri list, String folder, String path, String extension) {
    final dir = [...list.pathSegments];
    if (dir.isNotEmpty) dir.removeLast();
    final parts = path.split('/');
    parts[parts.length - 1] = '${parts.last}.$extension';
    return Uri(
      scheme: list.scheme,
      userInfo: list.userInfo,
      host: list.host,
      port: list.hasPort ? list.port : null,
      pathSegments: [...dir.where((p) => p.isNotEmpty), folder, ...parts],
    );
  }

  static Uri _folder(Uri repository) {
    final path = repository.path;
    final fixed = path.toLowerCase().endsWith('/versioning.json') ? path.substring(0, path.length - 'versioning.json'.length) : path;
    return repository.replace(path: fixed.endsWith('/') ? fixed : '$fixed/');
  }

  /// 0 safe, 1 mixed (most scanlation sites), 2 NSFW, as the shims read it.
  static bool _adult(Map<String, Object?> source) {
    final rating = source['rating'];
    return jsonBool(source['nsfw']) == true ||
        (rating is num && rating >= 2) ||
        (rating is String && rating.toUpperCase() == 'NSFW');
  }

  /// `en_US` or `["en_US"]` as a language code (`all` for several).
  static String _language(Object? value) {
    final codes = <String>{
      for (final item in value is List ? value : [value])
        if (jsonNonEmpty(item) case final text?) text.split(RegExp('[-_]')).first.toLowerCase(),
    };
    return codes.length == 1 ? codes.first : (codes.isEmpty ? '' : 'all');
  }
}
