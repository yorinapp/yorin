/// The parts of the native Android app's data that live outside its databases and main preferences, moved where the
/// Flutter app reads them (docs/flutter-rewrite.md section 8, "Secrets" and "Extensions"):
///
/// - **Keystore-encrypted secrets** in their own preference files (`AndroidKeystoreSecretCipher`, alias
///   `shiori_media_source_settings`): the reading-lock PIN, the Stremio account key, add-on secret URLs, the TorBox
///   key, the Nuvio TMDB key and each media source's secret settings. They are decrypted over the
///   `app.yorin/legacy_import` channel and written to `flutter_secure_storage` under the keys the Flutter code reads.
/// - **Media source settings** (`shared_prefs/media_source_<id>.xml`, `value.<key>` as JSON) into
///   `<support>/media-settings.json` (`MediaSettingsStore`, key `media.settings.<id>`).
/// - **JS source preferences** (`shared_prefs/source_<id>.xml`, `SharedPreferencesJsStore`) into
///   `<support>/js-preferences/<id>.json` (`FileJsPreferenceStore`). Mihon extensions read the same XML files in
///   place, so the copy only adds a JSON file they never open.
/// - **Installed media sources** (`files/media-sources/sources/<id>/{source.js, manifest.json, icon.png}`) into
///   `files/MediaSources/<id>/{source.js, source.json, icon.png}` (`MediaSourceManager`).
///
/// Never overwrites what the Flutter app already holds, so a retried import changes nothing the user set since.
/// Server passwords and tokens (Jellyfin, Suwayomi, Yorin server, OPDS, shares) stay behind until the server lists
/// themselves are imported (PARITY_PLAN.md, "In-place update").
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;

import 'android_importer.dart';
import 'legacy_secrets.dart';
import 'shared_prefs_xml.dart';
import '../../l10n/l10n.dart';
import 'migration_issue.dart';

/// Secure storage as the import needs it: read and write by key.
abstract interface class SecretKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class FlutterSecureKeyValueStore implements SecretKeyValueStore {
  const FlutterSecureKeyValueStore([this.storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage storage;

  @override
  Future<String?> read(String key) async {
    try {
      return await storage.read(key: key);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) => storage.write(key: key, value: value);
}

class MemoryKeyValueStore implements SecretKeyValueStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}

/// One encrypted value of the old app and the secure-storage key it moves to.
typedef LegacySecretMove = ({String file, String key, String encrypted, String target});

/// The single-value secret files: (preference file, key in it, Flutter secure-storage key).
const legacySingleSecrets = [
  // ReadingLock.KEY_PIN -> SecurePinStore.key
  ('yorin_habits_lock', 'pin', 'habits_lock_pin'),
  // StremioImportBindings -> StremioKeys.authKey
  ('stremio_account_secure', 'auth_key', 'stremio.account.authKey'),
  // TorBoxBindings -> SecureMediaSecretStore('torbox.apiKey')
  ('torbox_secure', 'api_key', 'media.settings.torbox.apiKey'),
  // NuvioBindings.TMDB_KEY -> SecureMediaSecretStore(NuvioPlugins.tmdbKeyAccount)
  ('nuvio_plugins', 'tmdb_api_key', 'media.settings.plugins.tmdb-key'),
];

/// Every encrypted value in [sharedPrefsDir] this step knows a home for.
List<LegacySecretMove> legacySecretMoves(String sharedPrefsDir) {
  final moves = <LegacySecretMove>[];
  for (final (file, key, target) in legacySingleSecrets) {
    final value = SharedPrefsFile.read(sharedPrefsDir, file).string(key);
    if (value != null && value.isNotEmpty) moves.add((file: file, key: key, encrypted: value, target: target));
  }
  // StremioBindings: the add-on's `stremio-secret://` placeholder -> its real URL; StremioKeys.secretKey.
  final addons = SharedPrefsFile.read(sharedPrefsDir, 'stremio_addon_urls');
  for (final entry in addons.values.entries) {
    final value = entry.value;
    if (value is String && value.isNotEmpty) {
      moves.add((file: 'stremio_addon_urls', key: entry.key, encrypted: value, target: 'stremio.secret.${entry.key}'));
    }
  }
  // SharedPreferencesMediaSettingsStore: `secret.<key>` -> MediaSettingsStore account `<id>.<key>`.
  for (final id in _prefsIds(sharedPrefsDir, 'media_source_')) {
    final prefs = SharedPrefsFile.read(sharedPrefsDir, 'media_source_$id');
    for (final entry in prefs.values.entries) {
      final value = entry.value;
      if (!entry.key.startsWith(_secretPrefix) || value is! String || value.isEmpty) continue;
      final key = entry.key.substring(_secretPrefix.length);
      moves.add((file: 'media_source_$id', key: entry.key, encrypted: value, target: 'media.settings.$id.$key'));
    }
  }
  return moves;
}

const _secretPrefix = 'secret.';
const _valuePrefix = 'value.';

/// The ids of `<prefix><id>.xml` files in [dir], sorted.
List<int> _prefsIds(String dir, String prefix) {
  final folder = Directory(dir);
  if (!folder.existsSync()) return const [];
  final ids = <int>[];
  for (final file in folder.listSync().whereType<File>()) {
    final name = p.basename(file.path);
    if (!name.startsWith(prefix) || !name.endsWith('.xml')) continue;
    final id = int.tryParse(name.substring(prefix.length, name.length - 4));
    if (id != null) ids.add(id);
  }
  return ids..sort();
}

/// A media source's plain settings (`value.<key>`, each a JSON element as text) as `MediaSettingsStore` keeps them:
/// one JSON object. Values that aren't valid JSON are dropped; null when there are none.
String? mediaSourcePlainSettings(SharedPrefsFile prefs) {
  final values = <String, Object?>{};
  for (final entry in prefs.values.entries) {
    final value = entry.value;
    if (!entry.key.startsWith(_valuePrefix) || value is! String) continue;
    try {
      values[entry.key.substring(_valuePrefix.length)] = jsonDecode(value);
    } on FormatException {
      continue;
    }
  }
  return values.isEmpty ? null : jsonEncode(values);
}

/// A JS source's preferences (`SharedPreferencesJsStore`: booleans, strings, string sets) as `FileJsPreferenceStore`
/// writes them (sets as sorted lists). Null when there are none.
String? jsPreferencesJson(SharedPrefsFile prefs) {
  final values = <String, Object?>{};
  for (final entry in prefs.values.entries) {
    final value = entry.value;
    if (value is bool || value is String) {
      values[entry.key] = value;
    } else if (value is Set<String>) {
      values[entry.key] = value.toList()..sort();
    }
  }
  return values.isEmpty ? null : jsonEncode(values);
}

class LegacyAndroidStoresImport implements LegacyImportExtension {
  LegacyAndroidStoresImport({required this.decryptor, required this.secrets});

  final LegacySecretDecryptor decryptor;
  final SecretKeyValueStore secrets;

  @override
  String get name => currentL10n().coreImportSourceSettingsName;

  @override
  Future<List<MigrationIssue>> apply(AndroidImportPaths paths) async {
    final warnings = <MigrationIssue>[];
    var pinLost = false;
    final lost = <String>[];
    for (final move in legacySecretMoves(paths.sharedPrefsDir)) {
      if (await secrets.read(move.target) != null) continue;
      final plain = await decryptor.decrypt(alias: LegacySecretsImporter.keystoreAlias, base64: move.encrypted);
      if (plain == null) {
        if (move.target == 'habits_lock_pin') {
          pinLost = true;
        } else {
          lost.add(_secretName(move, paths));
        }
        continue;
      }
      await secrets.write(move.target, plain);
    }
    if (pinLost) warnings.add(MigrationIssue(currentL10n().coreImportPinFailed, area: MigrationArea.settings));
    if (lost.isNotEmpty) {
      warnings.add(MigrationIssue(currentL10n().coreImportKeysFailed(lost.length), area: MigrationArea.sources, items: lost));
    }
    _copyMediaSourceSettings(paths);
    _copyJsPreferences(paths);
    final broken = copyLegacyMediaSources(paths.supportDir);
    if (broken.isNotEmpty) {
      warnings.add(MigrationIssue(currentL10n().coreImportVideoSourcesFailed(broken.length), area: MigrationArea.sources, items: broken));
    }
    return warnings;
  }

  void _copyMediaSourceSettings(AndroidImportPaths paths) {
    final file = File(p.join(paths.supportDir, 'media-settings.json'));
    Map<String, Object?> store;
    try {
      store = file.existsSync() ? (jsonDecode(file.readAsStringSync()) as Map).cast<String, Object?>() : {};
    } on Object {
      return; // A file this app can't read is left alone.
    }
    var changed = false;
    for (final id in _prefsIds(paths.sharedPrefsDir, 'media_source_')) {
      final key = 'media.settings.$id';
      if (store.containsKey(key)) continue;
      final json = mediaSourcePlainSettings(SharedPrefsFile.read(paths.sharedPrefsDir, 'media_source_$id'));
      if (json == null) continue;
      store[key] = json;
      changed = true;
    }
    if (changed) _writeAtomic(file, jsonEncode(store));
  }

  void _copyJsPreferences(AndroidImportPaths paths) {
    for (final id in _prefsIds(paths.sharedPrefsDir, 'source_')) {
      final target = File(p.join(paths.supportDir, 'js-preferences', '$id.json'));
      if (target.existsSync()) continue;
      final json = jsPreferencesJson(SharedPrefsFile.read(paths.sharedPrefsDir, 'source_$id'));
      if (json != null) _writeAtomic(target, json);
    }
  }
}

/// Copies `media-sources/sources/<id>/` to `MediaSources/<id>/` (`manifest.json` becomes `source.json`) for each
/// source the Flutter folder doesn't have yet. The old folder stays. Returns the names of those that could not be copied.
List<String> copyLegacyMediaSources(String supportDir) {
  final legacy = Directory(p.join(supportDir, 'media-sources', 'sources'));
  if (!legacy.existsSync()) return const [];
  final failed = <String>[];
  for (final folder in legacy.listSync().whereType<Directory>()) {
    final id = int.tryParse(p.basename(folder.path));
    if (id == null) continue;
    final target = Directory(p.join(supportDir, 'MediaSources', '$id'));
    if (target.existsSync()) continue;
    final script = File(p.join(folder.path, 'source.js'));
    final manifest = File(p.join(folder.path, 'manifest.json'));
    if (!script.existsSync() || !manifest.existsSync()) {
      failed.add(_mediaSourceName(supportDir, id));
      continue;
    }
    final staging = Directory('${target.path}.tmp');
    try {
      if (staging.existsSync()) staging.deleteSync(recursive: true);
      staging.createSync(recursive: true);
      script.copySync(p.join(staging.path, 'source.js'));
      manifest.copySync(p.join(staging.path, 'source.json'));
      final icon = File(p.join(folder.path, 'icon.png'));
      if (icon.existsSync()) icon.copySync(p.join(staging.path, 'icon.png'));
      staging.renameSync(target.path);
    } on FileSystemException {
      failed.add(_mediaSourceName(supportDir, id));
      if (staging.existsSync()) staging.deleteSync(recursive: true);
    }
  }
  return failed;
}

/// The name in an old media source's manifest, else its id.
String _mediaSourceName(String supportDir, int id) {
  try {
    final json = jsonDecode(File(p.join(supportDir, 'media-sources', 'sources', '$id', 'manifest.json')).readAsStringSync());
    if (json case {'entry': {'name': final String name}} || {'name': final String name} when name.isNotEmpty) return name;
  } on Object {
    // Missing or damaged: the id has to do.
  }
  return '$id';
}

/// Whose key [move] is, for the list of what could not be moved.
String _secretName(LegacySecretMove move, AndroidImportPaths paths) => switch (move.file) {
  'stremio_account_secure' => 'Stremio',
  'torbox_secure' => 'TorBox',
  'nuvio_plugins' => 'TMDB',
  // `stremio-secret://<host>/<hash>`: the host tells which add-on.
  'stremio_addon_urls' => 'Stremio: ${Uri.tryParse(move.key)?.host ?? move.key}',
  final file => _mediaSourceName(paths.supportDir, int.tryParse(file.substring('media_source_'.length)) ?? 0),
};

void _writeAtomic(File file, String text) {
  file.parent.createSync(recursive: true);
  final temporary = File('${file.path}.tmp')..writeAsStringSync(text);
  temporary.renameSync(file.path);
}
