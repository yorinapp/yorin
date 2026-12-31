import 'dart:convert';

import 'novel_repo.dart';

/// Mana book sources (contracts/source-shims/README.md, "Mana"): a source whose chapters are documents (HTML or text)
/// is installed in Novels and runs in the novel engine through `mana-shim.js`'s `loadNovel`. A Mana repository index
/// does not say which sources are books, so the source's code decides ([isDocumentSource], the shim's rule).
abstract final class ManaBooks {
  static final _documentKey = RegExp(r'''[{,]\s*["']?document["']?\s*:''');

  /// Whether [code] can send a chapter as `{document: …}`.
  static bool isDocumentSource(String code) => _documentKey.hasMatch(code);

  /// The Novels entry of a Mana source: plugin id `mana.<source id>`; [entry] is `{source, repoUrl}`.
  static NovelRepoEntry novelEntry(Map<String, Object?> entry, {required Uri scriptUrl, Uri? iconUrl}) {
    final source = (entry['source'] as Map?)?.cast<String, Object?>() ?? const {};
    final id = source['id'] as String? ?? '';
    final langs = (source['supportedLanguages'] as List?)?.whereType<String>().toList() ?? const <String>[];
    return NovelRepoEntry(
      repository: Uri.tryParse(entry['repoUrl'] as String? ?? '') ?? scriptUrl,
      pluginId: 'mana.$id',
      name: source['name'] as String? ?? id,
      site: source['website'] as String? ?? '',
      lang: langs.length == 1 ? langs.single.split(RegExp('[_-]')).first.toLowerCase() : 'all',
      version: source['version'] as String? ?? '',
      scriptUrl: scriptUrl,
      iconUrl: iconUrl,
      manaEntry: jsonEncode(entry),
    );
  }
}

/// What an installed Mana book source keeps as its plugin script: the entry and the source's code in one text, so the
/// plugin store, its hash check and the plugin loader stay as they are.
abstract final class ManaEnvelope {
  static const marker = '//yorin-shim:mana\n';

  static String encode({required String entry, required String code}) => '$marker${jsonEncode({'entry': entry, 'code': code})}';

  static bool isEnvelope(String source) => source.startsWith(marker);

  static ({String entry, String code}) decode(String source) {
    final json = jsonDecode(source.substring(marker.length)) as Map;
    return (entry: json['entry']! as String, code: json['code']! as String);
  }
}
