import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../domain/novels/novel_ids.dart';
import '../media/media_json.dart';
import '../media/media_repo.dart' show MediaRepoParser;
import 'ireader_source.dart';
import 'novel_models.dart';
import '../../l10n/l10n.dart';

/// One plugin a repository offers: an entry of LNReader's `plugins.json` (`{id, name, site, lang, version, url,
/// iconUrl}`).
class NovelRepoEntry {
  const NovelRepoEntry({
    required this.repository,
    required this.pluginId,
    required this.name,
    this.site = '',
    this.lang = '',
    this.version = '',
    required this.scriptUrl,
    this.iconUrl,
    this.runtimeUrl,
    this.ireaderEntry,
    this.manaEntry,
    this.unsupportedReason,
  });

  /// An IReader JS source (`ireader-shim.js`): the shared `runtime.js` next to its bundle, and the index entry as the
  /// shim's `load` takes it. [scriptUrl] is then the source's own bundle.
  final Uri? runtimeUrl;
  final String? ireaderEntry;

  /// A Mana book source (`mana-shim.js`'s `loadNovel`): the `sources.json` entry as `{source, repoUrl}`.
  final String? manaEntry;

  /// Why this device can't run it, in words (an IReader entry that is only an APK or a JAR); null when it can.
  final String? unsupportedReason;

  final Uri repository;
  final String pluginId;
  final String name;
  final String site;
  final String lang;
  final String version;
  final Uri scriptUrl;
  final Uri? iconUrl;

  /// `md5("lnreader|" + pluginId)`: library entries are keyed by this, whichever repository the plugin came from.
  int get id => NovelIds.lnreaderSourceId(pluginId);

  bool isNewerThan(String installed) => NovelVersion(version).compareTo(NovelVersion(installed)) > 0;
}

class NovelRepoIndex {
  const NovelRepoIndex({required this.repository, required this.name, required this.entries, this.ireader = false});
  final Uri repository;
  final String name;
  final List<NovelRepoEntry> entries;

  /// An IReader index, not an LNReader `plugins.json`: its repository is saved as `kind = 'ireader'` and backed up in
  /// `mangaRepos` (docs/media-backup-format.md, "ShioriExtras").
  final bool ireader;
}

/// Reads an LNReader `plugins.json` (a JSON array).
abstract final class NovelRepoParser {
  static NovelRepoIndex parse(List<int> data, Uri repository) {
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(data, allowMalformed: true));
    } on FormatException {
      decoded = null;
    }
    if (decoded is! List) {
      throw NovelRuntimeException(NovelFailure.repository, currentL10n().coreRepoNotPlugins);
    }
    if (IReaderIndex.matches(decoded)) return IReaderIndex.parse(decoded, repository);
    final seen = <String>{};
    final entries = <NovelRepoEntry>[];
    for (final item in decoded.whereType<Map>()) {
      final id = _blank(item['id']);
      final file = _blank(item['url']);
      if (id == null || seen.contains(id) || file == null) continue;
      final Uri scriptUrl;
      try {
        scriptUrl = repository.resolve(file);
      } on FormatException {
        continue;
      }
      seen.add(id);
      final icon = _blank(item['iconUrl']);
      entries.add(NovelRepoEntry(
        repository: repository,
        pluginId: id,
        name: _blank(item['name']) ?? id,
        site: (item['site'] as String?) ?? '',
        lang: (item['lang'] as String?) ?? '',
        version: jsonString(item['version']) ?? '',
        scriptUrl: scriptUrl,
        iconUrl: icon == null ? null : _resolve(repository, icon),
      ));
    }
    if (decoded.isNotEmpty && entries.isEmpty) {
      throw NovelRuntimeException(NovelFailure.repository, currentL10n().coreRepoNoPlugins);
    }
    return NovelRepoIndex(repository: repository, name: MediaRepoParser.displayName(repository), entries: entries);
  }

  static Uri? _resolve(Uri base, String reference) {
    try {
      return base.resolve(reference);
    } on FormatException {
      return null;
    }
  }

  static String? _blank(Object? value) {
    if (value is! String) return null;
    final text = value.trim();
    return text.isEmpty ? null : text;
  }
}


/// A lenient semantic version: dot-separated numbers (trailing zeros dropped), then an optional pre-release, which
/// sorts before the release. A leading `v` is ignored.
class NovelVersion implements Comparable<NovelVersion> {
  factory NovelVersion(String text) {
    var core = text.trim();
    if (core.toLowerCase().startsWith('v')) core = core.substring(1);
    core = core.split('+').first;
    final dash = core.indexOf('-');
    final numbers = (dash < 0 ? core : core.substring(0, dash))
        .split('.')
        .where((s) => s.isNotEmpty)
        .map((s) => int.tryParse(RegExp(r'^\d*').firstMatch(s)!.group(0)!) ?? 0)
        .toList();
    while (numbers.isNotEmpty && numbers.last == 0) {
      numbers.removeLast();
    }
    return NovelVersion._(numbers, dash < 0 ? null : core.substring(dash + 1));
  }

  const NovelVersion._(this.numbers, this.prerelease);

  final List<int> numbers;
  final String? prerelease;

  @override
  int compareTo(NovelVersion other) {
    final count = numbers.length > other.numbers.length ? numbers.length : other.numbers.length;
    for (var i = 0; i < count; i++) {
      final left = i < numbers.length ? numbers[i] : 0;
      final right = i < other.numbers.length ? other.numbers[i] : 0;
      if (left != right) return left.compareTo(right);
    }
    final a = prerelease;
    final b = other.prerelease;
    if (a != null && b != null) return a.compareTo(b);
    if (a != null) return -1;
    if (b != null) return 1;
    return 0;
  }
}

/// What `plugin.json` records about an installed plugin (the iOS file, same keys).
class InstalledNovelPlugin {
  const InstalledNovelPlugin({
    required this.pluginId,
    required this.name,
    this.site = '',
    this.lang = '',
    this.version = '',
    this.repository = '',
    this.iconUrl,
    required this.sha256,
    this.installedAt = 0,
    this.externalId,
  });

  /// Reads the iOS file (`pluginID`, `iconURL`) and the native Android one (`pluginId`, `iconUrl`: Kotlin
  /// `InstalledNovelPlugin`, `NovelPluginStore.kt`), which the in-place update from the native app leaves in
  /// `novel-plugins/<sourceId>/plugin.json`. Throws when there is no id or hash.
  factory InstalledNovelPlugin.fromJson(Map<String, Object?> json) {
    final id = (json['pluginID'] ?? json['pluginId'])! as String;
    return InstalledNovelPlugin(
      pluginId: id,
      name: (json['name'] as String?) ?? id,
      site: (json['site'] as String?) ?? '',
      lang: (json['lang'] as String?) ?? '',
      version: (json['version'] as String?) ?? '',
      repository: (json['repository'] as String?) ?? '',
      iconUrl: (json['iconURL'] ?? json['iconUrl']) as String?,
      sha256: json['sha256']! as String,
      installedAt: jsonInt(json['installedAt']) ?? 0,
    );
  }

  final String pluginId;
  final String name;
  final String site;
  final String lang;
  final String version;
  final String repository;
  final String? iconUrl;

  /// SHA-256 of `plugin.js` as installed; re-checked at launch.
  final String sha256;
  final int installedAt;

  int get id => externalId ?? NovelIds.lnreaderSourceId(pluginId);

  /// The source id of a source that comes from an installed extension (a Tsundoku source), not from a plugin script:
  /// it is listed and browsed like a plugin but has no file here, and is removed with its extension.
  final int? externalId;

  bool get isExternal => externalId != null;

  Map<String, Object?> toJson() => {
        'iconURL': ?iconUrl,
        'installedAt': installedAt,
        'lang': lang,
        'name': name,
        'pluginID': pluginId,
        'repository': repository,
        'sha256': sha256,
        'site': site,
        'version': version,
      };
}

/// The installed plugins: `<dir>/<sourceId>/{plugin.js,plugin.json}` (the iOS layout). Each launch re-hashes
/// `plugin.js` against the hash recorded at install time; a plugin whose file changed is reported, not run.
class NovelPluginStore {
  const NovelPluginStore(this.directory);

  final Directory directory;

  /// Writes the plugin and its record, replacing an older version.
  InstalledNovelPlugin install(NovelRepoEntry entry, List<int> script, {DateTime? now}) {
    final record = InstalledNovelPlugin(
      pluginId: entry.pluginId,
      name: entry.name,
      site: entry.site,
      lang: entry.lang,
      version: entry.version,
      repository: entry.repository.toString(),
      iconUrl: entry.iconUrl?.toString(),
      sha256: sha256Hex(script),
      installedAt: (now ?? DateTime.now()).millisecondsSinceEpoch,
    );
    final folder = _folder(record.id)..createSync(recursive: true);
    _write(File(p.join(folder.path, 'plugin.js')), script);
    _write(
      File(p.join(folder.path, 'plugin.json')),
      utf8.encode(const JsonEncoder.withIndent('  ').convert(record.toJson())),
    );
    return record;
  }

  /// Re-hashes every installed plugin: `valid` match their recorded hash, `corrupt` are missing or changed.
  ({List<InstalledNovelPlugin> valid, List<InstalledNovelPlugin> corrupt}) scan() {
    final valid = <InstalledNovelPlugin>[];
    final corrupt = <InstalledNovelPlugin>[];
    if (!directory.existsSync()) return (valid: valid, corrupt: corrupt);
    final folders = directory.listSync().whereType<Directory>().toList()..sort((a, b) => a.path.compareTo(b.path));
    for (final folder in folders) {
      final InstalledNovelPlugin record;
      try {
        record = InstalledNovelPlugin.fromJson(
          jsonDecode(File(p.join(folder.path, 'plugin.json')).readAsStringSync()) as Map<String, Object?>,
        );
      } catch (_) {
        continue;
      }
      final script = File(p.join(folder.path, 'plugin.js'));
      if (script.existsSync() && sha256Hex(script.readAsBytesSync()) == record.sha256) {
        valid.add(record);
      } else {
        corrupt.add(record);
      }
    }
    return (valid: valid, corrupt: corrupt);
  }

  List<InstalledNovelPlugin> installed() => scan().valid;

  /// The plugin's script, checked against its recorded hash.
  String script(InstalledNovelPlugin plugin) {
    final data = File(p.join(_folder(plugin.id).path, 'plugin.js')).readAsBytesSync();
    if (sha256Hex(data) != plugin.sha256) throw NovelRuntimeException(NovelFailure.integrity, plugin.pluginId);
    return utf8.decode(data, allowMalformed: true);
  }

  void remove(InstalledNovelPlugin plugin) {
    final folder = _folder(plugin.id);
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  }

  Directory _folder(int sourceId) => Directory(p.join(directory.path, '$sourceId'));

  static String sha256Hex(List<int> data) => sha256.convert(data).toString();

  static void _write(File file, List<int> bytes) {
    final temp = File('${file.path}.tmp');
    temp.writeAsBytesSync(bytes, flush: true);
    temp.renameSync(file.path);
  }

  /// Entries of [indexes] newer than the installed plugin of the same id (the newest of them).
  static List<({InstalledNovelPlugin installed, NovelRepoEntry available})> updates(
    List<InstalledNovelPlugin> installed,
    List<NovelRepoIndex> indexes,
  ) {
    final out = <({InstalledNovelPlugin installed, NovelRepoEntry available})>[];
    for (final plugin in installed) {
      NovelRepoEntry? newest;
      for (final entry in indexes.expand((i) => i.entries)) {
        if (entry.pluginId != plugin.pluginId || !entry.isNewerThan(plugin.version)) continue;
        if (newest == null || NovelVersion(entry.version).compareTo(NovelVersion(newest.version)) > 0) newest = entry;
      }
      if (newest != null) out.add((installed: plugin, available: newest));
    }
    return out;
  }
}
