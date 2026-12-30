/// "Don't set up here" (`docs/setup-sync.md`): which rows a skip covers (iOS `YorinAccount/Setup/SetupSkips.swift`).
/// No Flutter imports.
library;

import '../cloud_json.dart';
import 'setup_key.dart';
import 'setup_row.dart';

abstract final class SetupSkips {
  /// The address of the repository a `repo:<format>:<url>` key stands for.
  static String? repoAddress(String key) {
    final parsed = SetupKey.parse(key);
    if (parsed is SetupKeyParsed && parsed.key is SetupRepo) return (parsed.key as SetupRepo).url;
    return null;
  }

  /// The address of the repository a row (`ext`, `media`, `plugin`, `nuvio`) comes from.
  static String? parentAddress(SetupRow row) {
    if (!const {'ext', 'media', 'plugin', 'nuvio'}.contains(row.kind)) return null;
    final url = Cj.string(row.data['repo_url']);
    if (url == null || url.isEmpty) return null;
    return SetupUrl.normalize(url) ?? url;
  }

  /// Rows that depend on a skipped repository.
  static Set<String> dependents(Set<String> skipped, List<SetupRow> rows) {
    final repos = skipped.map(repoAddress).whereType<String>().toSet();
    if (repos.isEmpty) return {};
    return {
      for (final row in rows)
        if (!row.deleted && repos.contains(parentAddress(row))) row.key,
    };
  }

  /// The rows that depend on the repository [key] (empty for any other key).
  static Set<String> dependentsOf(String key, List<SetupRow> rows) => dependents({key}, rows);

  /// [skipped] plus what waits on a skipped repository.
  static Set<String> effective(Set<String> skipped, List<SetupRow> rows) => {...skipped, ...dependents(skipped, rows)};

  /// [skipped] without the keys whose row is deleted or gone.
  static Set<String> pruned(Set<String> skipped, List<SetupRow> rows) {
    final alive = {for (final r in rows) if (!r.deleted) r.key};
    return skipped.intersection(alive);
  }

  /// Which OPDS preset a server row's sign-in opens: the row's own `preset`, else Standard Ebooks by its address,
  /// else `other`.
  static String opdsPreset(Map<String, String> fields, String keyUrl) {
    const known = ['calibreWeb', 'kavita', 'komga', 'standardEbooks', 'other'];
    final preset = fields['preset'];
    if (preset != null && known.contains(preset)) return preset;
    final field = fields['url'];
    final url = (field != null && field.isNotEmpty ? field : keyUrl).toLowerCase();
    if (Uri.tryParse(url)?.host == 'standardebooks.org') return 'standardEbooks';
    return 'other';
  }
}
