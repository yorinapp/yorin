/// Small preference files of the native Android app, one decision each (docs/flutter-rewrite.md section 8):
///
/// | Native file (`shared_prefs/`)                | What happens                                                                    |
/// | -------------------------------------------- | ------------------------------------------------------------------------------- |
/// | `stremio_import.xml` (`StremioAccount.kt`)   | Moved: the account's e-mail, the last import's time and its newest change time, |
/// |                                              | so the first import after the update reads only what is new (the session key    |
/// |                                              | itself is moved by [LegacyAndroidStoresImport]).                                |
/// | `active_downloads.xml` (`DownloadStore.kt`)  | Named: the chapters still waiting in the download queue. The Flutter queue is   |
/// |                                              | in memory and has no way to take them, so the user is told which to queue again.|
/// | `chapters_to_delete.xml`                     | Not moved: chapters of read manga whose downloaded files were due to be deleted |
/// |                                              | later. The files stay and can be deleted from Downloads; nothing is lost.       |
/// | `novellist_ids.xml`                          | Moved by [LegacyTrackerAccountsImport].                                         |
/// | `friends_covers.xml` (`CoverThumbnails.kt`)  | A cache: which covers were uploaded for friends. They upload again when needed. |
/// | `files/update-errors.json` (`UpdateErrorStore`) | A log of the last library update's failures; the next update writes it again.|
/// | `tracking_queue.xml` (`DelayedTrackingStore`)| Read by [readNativeTrackingQueue]; sending it needs the retry queue.             |
///
/// `files/novels/{books,covers}` need no step: the Flutter app keeps books at the same place with the same names
/// (`NovelFiles`), and the importer already carried each book's `file_path`, hash and cover into the database.
library;

import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../features/stremio/data/stremio_storage.dart' show StremioKeys;
import '../../l10n/l10n.dart';
import 'android_importer.dart';
import 'legacy_android_stores.dart' show LegacyAndroidStoresImport;
import 'legacy_tracker_accounts.dart' show LegacyTrackerAccountsImport;
import 'legacy_tracking_queue.dart' show readNativeTrackingQueue;
import 'migration_issue.dart';
import 'shared_prefs_xml.dart';

/// The Stremio account's plain values as the Flutter app keeps them (`shared_preferences`).
abstract interface class StremioAccountPrefs {
  String? string(String key);
  int? integer(String key);
  Future<void> setString(String key, String value);
  Future<void> setInt(String key, int value);
}

class SharedStremioAccountPrefs implements StremioAccountPrefs {
  SharedStremioAccountPrefs(this._prefs);
  final SharedPreferences _prefs;

  static Future<SharedStremioAccountPrefs> open() async => SharedStremioAccountPrefs(await SharedPreferences.getInstance());

  @override
  String? string(String key) => _prefs.getString(key);

  @override
  int? integer(String key) => _prefs.getInt(key);

  @override
  Future<void> setString(String key, String value) => _prefs.setString(key, value);

  @override
  Future<void> setInt(String key, int value) => _prefs.setInt(key, value);
}

class MemoryStremioAccountPrefs implements StremioAccountPrefs {
  final values = <String, Object>{};

  @override
  String? string(String key) => values[key] as String?;

  @override
  int? integer(String key) => values[key] as int?;

  @override
  Future<void> setString(String key, String value) async => values[key] = value;

  @override
  Future<void> setInt(String key, int value) async => values[key] = value;
}

class LegacySmallStoresImport implements LegacyImportExtension {
  LegacySmallStoresImport({required this.stremio});

  final StremioAccountPrefs stremio;

  @override
  String get name => currentL10n().coreImportSmallStoresName;

  @override
  Future<List<MigrationIssue>> apply(AndroidImportPaths paths) async {
    final issues = <MigrationIssue>[];
    try {
      await _stremioAccount(paths);
    } on Object catch (error) {
      issues.add(MigrationIssue(currentL10n().coreImportPartFailed('Stremio'), area: MigrationArea.account, detail: '$error'));
    }
    try {
      if (queuedChapters(paths) case final issue?) issues.add(issue);
    } on Object catch (error) {
      issues.add(MigrationIssue(currentL10n().coreImportPartFailed(currentL10n().coreImportQueuedChaptersName), area: MigrationArea.downloads, detail: '$error'));
    }
    return issues;
  }

  Future<void> _stremioAccount(AndroidImportPaths paths) async {
    final old = SharedPrefsFile.read(paths.sharedPrefsDir, 'stremio_import');
    final email = old.string('stremio_import_email');
    if (email != null && email.isNotEmpty && stremio.string(StremioKeys.email) == null) {
      await stremio.setString(StremioKeys.email, email);
    }
    for (final (native, target) in [
      ('stremio_import_last_mtime', StremioKeys.lastMtime),
      ('stremio_import_last_at', StremioKeys.lastImportAt),
    ]) {
      final value = old.integer(native);
      if (value != null && value > 0 && stremio.integer(target) == null) await stremio.setInt(target, value);
    }
  }

  /// The chapters that were queued for download, by "Title · Chapter" (a chapter the old database no longer knows is
  /// left out: there is nothing to name).
  MigrationIssue? queuedChapters(AndroidImportPaths paths) {
    final queue = SharedPrefsFile.read(paths.sharedPrefsDir, 'active_downloads');
    final entries = <({int chapterId, int order})>[];
    for (final value in queue.values.values) {
      if (value is! String) continue;
      try {
        final json = jsonDecode(value);
        if (json is Map && json['chapterId'] is int) entries.add((chapterId: json['chapterId'] as int, order: (json['order'] as num?)?.toInt() ?? 0));
      } on FormatException {
        continue;
      }
    }
    if (entries.isEmpty) return null;
    final file = File(paths.legacyDb(AndroidImportPaths.mangaDb));
    if (!file.existsSync()) return null;
    entries.sort((a, b) => a.order.compareTo(b.order));
    final names = <int, String>{};
    final db = sqlite3.open(file.path, mode: OpenMode.readOnly);
    try {
      for (final r in db.select('SELECT c.id, c.remote_name, m.remote_title FROM chapter c JOIN manga m ON m.id = c.manga_id')) {
        names[r['id'] as int] = '${r['remote_title']} · ${r['remote_name']}';
      }
    } finally {
      db.close();
    }
    final items = [for (final e in entries) ?names[e.chapterId]];
    if (items.isEmpty) return null;
    return MigrationIssue(currentL10n().coreImportQueuedChaptersLost(items.length), area: MigrationArea.downloads, items: items);
  }
}

/// Whether the old app left a tracker queue to look at (for the issue list and the retry queue's author).
bool hasNativeTrackingQueue(String sharedPrefsDir) => readNativeTrackingQueue(sharedPrefsDir).isNotEmpty;
