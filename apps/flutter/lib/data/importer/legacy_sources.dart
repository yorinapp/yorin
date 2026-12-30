/// The source stores of the native Android app that live in plain files next to the databases, moved where the
/// Flutter app reads them (docs/flutter-rewrite.md section 8, "Extensions"):
///
/// | Native (Android)                                                             | Flutter                                        |
/// | ---------------------------------------------------------------------------- | ---------------------------------------------- |
/// | `files/novel-plugins/<sourceId>/{plugin.js,plugin.json}` (`NovelPluginStore.kt:28`) | the same folder, read in place (the Kotlin `plugin.json` spells `pluginId`/`iconUrl`, which `InstalledNovelPlugin.fromJson` accepts) |
/// | `files/novel-plugin-storage/<sourceId>.json` (`NovelRuntimeBindings.kt:75`, `FileNovelPluginStorage`) | `novel-plugin-storage.json`, key `plugin.<pluginId>` (`FileNovelPluginStorage`) |
/// | `files/cloudstream/repos.json` (`CloudStreamBindings.kt:40`, `CloudStreamCompanion.kt:83`) | `cloudstream.companion.repos` (`ServerKeys.cloudStreamCompanionRepos`) |
///
/// Mihon/Aniyomi extensions (`files/exts/<pkg>.ext`, shared APKs), `shared_prefs/source_<id>.xml`, the JS extensions
/// (`files/js-extensions`), local books (`files/novels/books`) and the media sources are read in place or handled by
/// [LegacyAndroidStoresImport] and the database import; nothing moves for them.
///
/// Never overwrites what the Flutter app already holds, so a retried import changes nothing the user set since.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../features/servers/server_store.dart' show ServerKeys, ServerPrefs;
import '../../l10n/l10n.dart';
import '../../sources/novel/novel_repo.dart' show InstalledNovelPlugin, NovelPluginStore;
import '../settings/setting_keys.dart';
import '../settings/settings_store.dart';
import 'android_importer.dart';
import 'legacy_settings.dart' show LegacyPreferences;
import 'migration_issue.dart';

/// One plugin storage file of the old app and the plugin it belongs to.
typedef LegacyPluginStorage = ({String pluginId, Map<String, String> values});

/// Reads `novel-plugin-storage/<sourceId>.json` files (a `{key: json text}` map each, `FileNovelPluginStorage`) for the
/// plugins installed under `novel-plugins/<sourceId>/` (whose `plugin.json` names the plugin). A file with no
/// readable plugin record, or no values, is left out.
List<LegacyPluginStorage> legacyNovelPluginStorage(String supportDir) {
  final folder = Directory(p.join(supportDir, 'novel-plugin-storage'));
  if (!folder.existsSync()) return const [];
  final out = <LegacyPluginStorage>[];
  for (final file in folder.listSync().whereType<File>()) {
    final name = p.basename(file.path);
    if (!name.endsWith('.json')) continue;
    final sourceId = name.substring(0, name.length - '.json'.length);
    final pluginId = _installedPluginId(supportDir, sourceId);
    if (pluginId == null) continue;
    final Object? decoded;
    try {
      decoded = jsonDecode(file.readAsStringSync());
    } on Object {
      continue;
    }
    if (decoded is! Map) continue;
    final values = <String, String>{
      for (final MapEntry(:key, :value) in decoded.entries)
        if (key is String && value is String && value.isNotEmpty) key: value,
    };
    if (values.isNotEmpty) out.add((pluginId: pluginId, values: values));
  }
  return out..sort((a, b) => a.pluginId.compareTo(b.pluginId));
}

String? _installedPluginId(String supportDir, String sourceId) {
  try {
    final record = jsonDecode(File(p.join(supportDir, 'novel-plugins', sourceId, 'plugin.json')).readAsStringSync());
    if (record is Map<String, Object?>) return InstalledNovelPlugin.fromJson(record).pluginId;
  } on Object {
    // No record, or one without an id: the storage has no plugin to go to.
  }
  return null;
}

/// The repositories of `cloudstream/repos.json` (`{"repos":[{"url","name",...}]}`) as the Flutter companion saves them
/// (`YorinServerRepo.toJson`, no extension list: the add-on's first answer fills it in).
List<Map<String, Object?>> legacyCloudStreamRepos(String supportDir) {
  final file = File(p.join(supportDir, 'cloudstream', 'repos.json'));
  if (!file.existsSync()) return const [];
  try {
    final decoded = jsonDecode(file.readAsStringSync());
    final repos = decoded is Map ? decoded['repos'] : null;
    if (repos is! List) return const [];
    return [
      for (final repo in repos)
        if (repo is Map && repo['url'] is String && (repo['url'] as String).trim().isNotEmpty)
          {'url': (repo['url'] as String).trim(), 'name': (repo['name'] as String?) ?? '', 'extensions': <Object?>[]},
    ];
  } on Object {
    return const [];
  }
}

/// The source-language filter: the old app saved it only once the user changed it, and until then it was `all`, `en`
/// and the device language (`LocaleHelper.getDefaultEnabledLanguages`, `SourcePreferences.kt:30`); this app's default
/// is `all` and `en`, so the device language's sources would disappear from Browse after the update. Null when
/// nothing needs setting.
List<String>? legacyEnabledLanguages({required bool hasPreferences, required List<String>? saved, required String device}) {
  if (saved != null || !hasPreferences) return null;
  return {'all', 'en', device.toLowerCase()}.toList();
}

class LegacySourcesImport implements LegacyImportExtension {
  LegacySourcesImport({required this.prefs, this.settings, this.packageName, this.deviceLanguage, this.storageFile});

  /// The settings the language default is written to; null skips it.
  final SettingsStore? settings;

  /// The package whose `<package>_preferences.xml` holds the old settings.
  final String? packageName;

  /// The device's language code; null reads the platform's.
  final String? deviceLanguage;

  /// Where the Flutter server stores live (`SharedServerPrefs`).
  final ServerPrefs prefs;

  /// The novel plugins' storage file; by default `<support>/novel-plugin-storage.json`.
  final File? storageFile;

  @override
  String get name => currentL10n().coreImportSourcesName;

  /// Plugin storage maps and CloudStream repositories written, and plugins that cannot run, for tests.
  int storageMoved = 0;
  int cloudStreamMoved = 0;
  int pluginsBroken = 0;

  @override
  Future<List<MigrationIssue>> apply(AndroidImportPaths paths) async {
    final warnings = <MigrationIssue>[];
    await _languageDefault(paths);
    _movePluginStorage(paths);
    await _moveCloudStreamRepos(paths);
    final scan = NovelPluginStore(Directory(p.join(paths.supportDir, 'novel-plugins'))).scan();
    pluginsBroken = scan.corrupt.length;
    if (pluginsBroken > 0) {
      warnings.add(MigrationIssue(
        currentL10n().coreImportNovelPluginsBroken(pluginsBroken),
        area: MigrationArea.sources,
        items: [for (final plugin in scan.corrupt) plugin.name],
      ));
    }
    return warnings;
  }

  Future<void> _languageDefault(AndroidImportPaths paths) async {
    final store = settings;
    if (store == null || store.isSet(SettingKeys.enabledLanguages)) return;
    final main = LegacyPreferences.read(paths.sharedPrefsDir, packageName: packageName ?? paths.packageName).main;
    final languages = legacyEnabledLanguages(
      hasPreferences: !main.isEmpty,
      saved: main.stringSet('source_languages'),
      device: deviceLanguage ?? _platformLanguage(),
    );
    if (languages != null) await store.set(SettingKeys.enabledLanguages, languages);
  }

  static String _platformLanguage() {
    try {
      return Platform.localeName.split(RegExp('[_-]')).first;
    } on Object {
      return 'en';
    }
  }

  void _movePluginStorage(AndroidImportPaths paths) {
    final moves = legacyNovelPluginStorage(paths.supportDir);
    if (moves.isEmpty) return;
    final file = storageFile ?? File(p.join(paths.supportDir, 'novel-plugin-storage.json'));
    Map<String, Object?> store;
    try {
      store = file.existsSync() ? (jsonDecode(file.readAsStringSync()) as Map).cast<String, Object?>() : {};
    } on Object {
      return; // A file this app can't read is left alone.
    }
    var changed = false;
    for (final move in moves) {
      final key = 'plugin.${move.pluginId}';
      if (store.containsKey(key)) continue;
      store[key] = move.values;
      changed = true;
      storageMoved++;
    }
    if (!changed) return;
    file.parent.createSync(recursive: true);
    final temporary = File('${file.path}.tmp')..writeAsStringSync(jsonEncode(store));
    temporary.renameSync(file.path);
  }

  Future<void> _moveCloudStreamRepos(AndroidImportPaths paths) async {
    final repos = legacyCloudStreamRepos(paths.supportDir);
    if (repos.isEmpty) return;
    var existing = <Object?>[];
    final text = prefs.read(ServerKeys.cloudStreamCompanionRepos);
    if (text != null) {
      try {
        final decoded = jsonDecode(text);
        if (decoded is List) existing = decoded;
      } on FormatException {
        // Unreadable: replaced by the old list below.
      }
    }
    final known = {for (final r in existing) if (r is Map) r['url']};
    final added = [
      for (final r in repos)
        if (known.add(r['url'])) r,
    ];
    if (added.isEmpty) return;
    cloudStreamMoved += added.length;
    await prefs.write(ServerKeys.cloudStreamCompanionRepos, jsonEncode([...existing, ...added]));
  }
}
