/// The app-start hook for the one-time iOS import ([IosLegacyImporter]) and its platform pieces: the Runner's
/// `app.yorin/legacy_state` channel (`ios/Runner/LegacyStateChannel.swift`), `shared_preferences` and
/// `flutter_secure_storage`.
///
/// Bootstrap calls [runIosImportIfNeeded] on iOS after the settings store opened and before anything reads settings
/// or syncs; on other platforms it returns null at once.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' show Database;

import '../../l10n/l10n.dart';
import 'ios_importer.dart';
import 'migration_issue.dart';
import 'migration_safety.dart';

/// The Runner channel. Every call answers empty when the Runner lacks it (tests, other platforms).
class MethodChannelIosLegacySource implements IosLegacySource {
  const MethodChannelIosLegacySource([this._channel = const MethodChannel('app.yorin/legacy_state')]);

  final MethodChannel _channel;

  @override
  Future<Map<String, Object?>> defaults({String? suite}) async {
    final map = await _channel.invokeMapMethod<String, Object?>('defaults', {'suite': ?suite});
    return map ?? const {};
  }

  @override
  Future<List<LegacyKeychainItem>> keychainItems({String? service}) async {
    final list = await _channel.invokeListMethod<Object?>('keychainItems', {'service': ?service}) ?? const [];
    return [
      for (final item in list)
        if (item case {'account': final String account, 'value': final String value})
          LegacyKeychainItem(account, value),
    ];
  }

  @override
  Future<String?> resolveBookmark(Uint8List bookmark) =>
      _channel.invokeMethod<String>('resolveBookmark', {'data': bookmark});

  @override
  Future<List<Map<String, Object?>>> cookies() async {
    final list = await _channel.invokeListMethod<Object?>('cookies') ?? const [];
    return [
      for (final c in list)
        if (c is Map) c.cast<String, Object?>(),
    ];
  }

  /// Removes the native app's pending and delivered notifications with these identifiers (the Discover episode
  /// reminders `episode-reminder-<key>`, which the Flutter notification plugin cannot address by string id).
  Future<void> removeNotifications(List<String> identifiers) =>
      _channel.invokeMethod<void>('removeNotifications', {'identifiers': identifiers});
}

class SharedPreferencesImportPreferences implements ImportPreferences {
  SharedPreferencesImportPreferences(this._prefs);

  final SharedPreferences _prefs;

  @override
  bool has(String key) => _prefs.containsKey(key);

  @override
  Future<void> write(String key, Object value) async {
    final ok = switch (value) {
      final bool v => await _prefs.setBool(key, v),
      final int v => await _prefs.setInt(key, v),
      final double v => await _prefs.setDouble(key, v),
      final String v => await _prefs.setString(key, v),
      final List<String> v => await _prefs.setStringList(key, v),
      _ => throw ArgumentError.value(value, 'value', 'not a preference type'),
    };
    if (!ok) throw StateError('Could not save $key');
  }
}

/// `flutter_secure_storage` with the default service, as every Flutter owner of these keys reads it; the owners
/// that keep their items "this device only" get that accessibility (reads find either level).
class SecureStorageImportSecrets implements ImportSecrets {
  const SecureStorageImportSecrets();

  static const _default = FlutterSecureStorage();
  static const _thisDevice = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device, synchronizable: false),
  );

  @override
  Future<bool> has(String key) async => await _default.read(key: key) != null;

  @override
  Future<void> write(String key, String value, {bool thisDeviceOnly = false}) =>
      (thisDeviceOnly ? _thisDevice : _default).write(key: key, value: value);
}

Future<IosLegacyImporter> createIosImporter() async {
  final prefs = await SharedPreferences.getInstance();
  final support = await getApplicationSupportDirectory();
  return IosLegacyImporter(
    source: const MethodChannelIosLegacySource(),
    prefs: SharedPreferencesImportPreferences(prefs),
    secrets: const SecureStorageImportSecrets(),
    supportDir: support.path,
  );
}

/// Runs the import when it hasn't run on this install. Returns its outcome, or null when nothing ran (not iOS,
/// already done). Before it does anything, the native files are copied to `pre-flutter-migration/`.
Future<IosImportOutcome?> runIosImportIfNeeded() async {
  if (!Platform.isIOS) return null;
  final importer = await createIosImporter();
  if (importer.isDone) return null;
  return importer.run();
}

/// After the library opened: compares the numbers from before the update with the library now, once. When something is
/// missing the import's steps run once more (they only add), and what is still missing comes back by name.
Future<List<MigrationIssue>> verifyIosMigration(Database db) async {
  if (!Platform.isIOS) return const [];
  final importer = await createIosImporter();
  if (importer.reviewAccepted) return const [];
  // Compared once, right after the update: later the user changes the library and the numbers differ for good.
  final support = await getApplicationSupportDirectory();
  final backup = PreFlutterBackup.find(support.path);
  if (backup != null && (MigrationReport.read(backup.path)?.ok ?? false)) return const [];
  var report = await importer.verify(db);
  if (report != null && !report.ok) report = await importer.retry(db);
  if (backup == null || report == null || report.ok) return const [];
  await importer.acceptReview();
  final titles = missingTitles(db, p.join(backup.path, 'tachiyomi.sqlite'));
  return [
    if (titles.isNotEmpty)
      MigrationIssue(currentL10n().coreImportEntriesNotMoved(titles.length), area: MigrationArea.titles, items: titles),
    ?mismatchIssue(report),
  ];
}

/// Whether this is iOS and the import has not run yet (the native app was just updated and not opened since).
/// Background work waits for the first foreground launch.
Future<bool> iosImportPending() async {
  if (!Platform.isIOS) return false;
  try {
    final prefs = await SharedPreferences.getInstance();
    return !prefs.containsKey('yorin.${IosImportKeys.completedAt.name}');
  } catch (_) {
    return false;
  }
}

/// What the welcome page lists after the update: the library as the Flutter app opened it, the installed extensions
/// and downloaded files, and the settings the import wrote. Null when this launch imported nothing.
WelcomeCounts? iosWelcomeCounts(IosImportOutcome? outcome, Database db, String supportDir) {
  if (outcome == null || !outcome.imported) return null;
  int n(String sql) {
    try {
      return db.select(sql).first.values.first as int;
    } catch (_) {
      return 0;
    }
  }

  return WelcomeCounts(
    manga: n('SELECT COUNT(*) FROM mangas WHERE favorite = 1'),
    media: n('SELECT COUNT(*) FROM media WHERE favorite = 1'),
    novels: n('SELECT COUNT(*) FROM novel WHERE favorite = 1'),
    categories: n('SELECT COUNT(*) FROM categories WHERE _id > 0') +
        n('SELECT COUNT(*) FROM media_category') +
        n('SELECT COUNT(*) FROM novel_category'),
    trackerLinks: n('SELECT COUNT(*) FROM manga_sync') + n('SELECT COUNT(*) FROM media_track') + n('SELECT COUNT(*) FROM novel_track'),
    extensions: countEntries(p.join(supportDir, 'js-extensions')),
    downloads: countFiles(p.join(supportDir, 'Downloads')),
    settings: outcome.settings.length,
    warnings: outcome.warnings,
    backupMade: PreFlutterBackup.find(supportDir) != null,
  );
}

/// The numbers of a welcome page, without the page's own types (this file has no Flutter widgets).
class WelcomeCounts {
  const WelcomeCounts({
    required this.manga,
    required this.media,
    required this.novels,
    required this.categories,
    required this.trackerLinks,
    required this.extensions,
    required this.downloads,
    required this.settings,
    required this.warnings,
    required this.backupMade,
  });

  final int manga, media, novels, categories, trackerLinks, extensions, downloads, settings;
  final List<MigrationIssue> warnings;
  final bool backupMade;
}
