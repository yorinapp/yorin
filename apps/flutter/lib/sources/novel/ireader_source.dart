import 'dart:convert';

import '../media/media_json.dart';
import '../media/media_repo.dart' show MediaRepoParser;
import 'novel_repo.dart';

/// IReader JS sources (contracts/source-shims/README.md, "IReader JS"): an IReader repository's `index.min.json` lists
/// Mihon-style entries; those with a `js` bundle run in the novel engine through `ireader-shim.js` as LNReader plugins.
abstract final class IReaderIndex {
  /// An array of Mihon-style entries (`pkg`, `apk`) where one has `jar` or a name starting `IReader:`
  /// (`format-links.json`, rule 4).
  static bool matches(List<Object?> list) {
    final entries = [for (final e in list) if (e is Map && e.containsKey('pkg') && e.containsKey('apk')) e];
    return entries.isNotEmpty && entries.any((e) => e.containsKey('jar') || RegExp(r'^IReader:').hasMatch('${e['name'] ?? ''}'));
  }

  /// `__ireaderShim.parseIndex`, in Dart: the bundle is `<index folder>/js/<js>` and the shared runtime
  /// `<index folder>/js/runtime.js` (or the entry's `runtime`); an entry without a bundle says it needs the JVM host.
  static NovelRepoIndex parse(List<Object?> list, Uri repository) {
    final base = repository.resolve('./');
    Uri? resolve(String? file) {
      if (file == null || file.isEmpty) return null;
      if (RegExp(r'^https?://', caseSensitive: false).hasMatch(file)) return Uri.tryParse(file);
      return Uri.tryParse('${base.toString().replaceFirst(RegExp(r'[^/]*$'), '')}js/$file');
    }

    final entries = <NovelRepoEntry>[];
    final seen = <String>{};
    for (final item in list.whereType<Map>()) {
      final id = jsonNonEmpty(item['id']) ?? jsonNonEmpty(item['pkg']);
      if (id == null || !seen.add(id)) continue;
      final js = jsonNonEmpty(item['js']) ?? jsonNonEmpty(item['jsFile']);
      final bundle = resolve(js);
      final runtime = js == null ? null : resolve(jsonNonEmpty(item['runtime']) ?? 'runtime.js');
      final name = (jsonString(item['name']) ?? id).replaceFirst(RegExp(r'^IReader:\s*'), '');
      entries.add(NovelRepoEntry(
        repository: repository,
        pluginId: id,
        name: name,
        lang: jsonNonEmpty(item['lang']) ?? 'all',
        version: jsonString(item['version']) ?? '',
        scriptUrl: bundle ?? repository,
        runtimeUrl: runtime,
        ireaderEntry: jsonEncode({
          'id': id,
          'pkg': jsonString(item['pkg']) ?? '',
          'name': name,
          'lang': jsonNonEmpty(item['lang']) ?? 'all',
          'version': jsonString(item['version']) ?? '',
          'nsfw': item['nsfw'] == true || item['nsfw'] == 1,
        }),
        unsupportedReason: bundle == null ? 'IReader APK and JAR extensions need the JVM host, which is not in Yorin yet' : null,
      ));
    }
    return NovelRepoIndex(
        repository: repository, name: MediaRepoParser.displayName(repository), entries: entries, ireader: true);
  }
}

/// What an installed IReader source keeps as its plugin script: the entry, the shared runtime and the source's bundle in
/// one text, so the plugin store, its hash check and the plugin loader stay as they are.
abstract final class IReaderEnvelope {
  static const marker = '//yorin-ireader\n';

  static String encode({required String entry, required String runtime, required String code}) =>
      '$marker${jsonEncode({'entry': entry, 'runtime': runtime, 'code': code})}';

  static bool isEnvelope(String source) => source.startsWith(marker);

  static ({String entry, String runtime, String code}) decode(String source) {
    final json = jsonDecode(source.substring(marker.length)) as Map;
    return (entry: json['entry']! as String, runtime: json['runtime']! as String, code: json['code']! as String);
  }

  /// The names a script declares at its top level (`var x`, `function f`, `class C`, `const`/`let`): the shim looks the
  /// bridge up on the global object, and a sandboxed scope has to be told which names to copy onto it (a name that
  /// turns out to be nested is simply not there).
  static List<String> topLevelNames(String code) => {
        for (final m in RegExp(r'(?:^|[;{}\n(])\s*(?:async\s+)?(?:var|let|const|function\*?|class)\s+([A-Za-z_$][\w$]*)')
            .allMatches(code))
          m.group(1)!,
      }.toList();
}
