/// The one-time Android importer (docs/flutter-rewrite.md sections 3 and 8): on the first launch of the Flutter
/// app that replaces the native Android app (same applicationId), it moves the old Mihon/SQLDelight data into the
/// canonical iOS-schema database and the Flutter settings store.
///
/// - Reads `databases/tachiyomi.db` (schema 21), `media.db` and `novel.db` from private copies, so the old files
///   (and their `-wal`/`-shm`) are never opened or changed. `account.db` is the cloud mirror and the change stamps
///   of account sync; the server holds the rows, so the first sync after sign-in rebuilds it and it is not read.
/// - Writes into a staging copy of `tachiyomi.sqlite` in one transaction, checks it, keeps the previous file as
///   `tachiyomi.sqlite.pre-android-import`, then swaps the staging file in. With the database already open
///   ([AndroidDataImporter.run] `database:`), it writes in place in one transaction after `VACUUM INTO` a copy.
/// - Then the settings ([LegacySettingsImporter]), the account session and tracker logins
///   ([LegacySecretsImporter]) and any [LegacyImportExtension] (the Friends session in the Friends build).
/// - The marker ([AndroidImportKeys.completedAt]) is set last. A failed run changes nothing, so it can run again;
///   a run after a partial one only merges (the restore matches on source and URL, categories on name).
///
/// **Fallback.** If the import keeps failing, the app still opens empty and offers "Restore from backup". The last
/// native release writes a full `.tachibk` on launch, once per build, into the app's private storage
/// ([AndroidImportPaths.preSwitchBackupDir], see [PreSwitchBackup]); that screen restores it first. Failing that, the
/// newest automatic backup from the backup folder the user picked (`storage_dir`, under `autobackup/`;
/// [AndroidDataImporter.legacyBackupFolder]). Either restores through `BackupService.restoreFile` with the same
/// mapping this importer uses, minus the settings, logins and the few columns [LegacyPatches] adds.
///
/// No Flutter widgets; `dart:isolate` keeps the heavy part off the UI isolate.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../backup/backup.dart' show Backup, BackupCategory;
import '../backup/backup_restore.dart';
import '../backup/backup_service.dart' show extensionReposToRestore, extensionRepositoryKeysToRestore;
import '../backup/models/sources.dart' show BackupExtensionRepo;
import '../../sources/mihon/repository_keys.dart' show decodeRepositoryKeys, encodeRepositoryKeys, repositoryAddress;
import '../settings/setting_keys.dart' show SettingKeys;
import '../db/migrations.dart';
import '../db/yorin_database.dart';
import '../settings/settings_store.dart';
import '../tracking/pending_track_updates.dart';
import '../tracking/track_storage.dart' show TrackKind;
import 'import_models.dart';
import 'legacy_database_reader.dart';
import 'legacy_secrets.dart';
import 'legacy_settings.dart';
import 'legacy_settings_extra.dart';
import 'legacy_tracking_queue.dart';
import 'migration_safety.dart';
import 'pre_switch_backup.dart';
import 'shared_prefs_xml.dart';
import '../../l10n/l10n.dart';
import 'migration_issue.dart';

/// The app's folders on Android, from Application Support (`/data/user/0/<package>/files`).
class AndroidImportPaths {
  AndroidImportPaths({
    required this.supportDir,
    required this.databasesDir,
    required this.sharedPrefsDir,
    this.packageName,
  });

  /// [supportDir] is `getApplicationSupportDirectory()`, which on Android is `<dataDir>/files`; the old app's
  /// `databases/` and `shared_prefs/` sit next to it.
  factory AndroidImportPaths.fromSupportDirectory(String supportDir, {String? packageName}) {
    final dataDir = p.dirname(supportDir);
    return AndroidImportPaths(
      supportDir: supportDir,
      databasesDir: p.join(dataDir, 'databases'),
      sharedPrefsDir: p.join(dataDir, 'shared_prefs'),
      packageName: packageName ?? _guessPackage(dataDir),
    );
  }

  final String supportDir;
  final String databasesDir;
  final String sharedPrefsDir;

  /// `app.yorin`, `app.yorin.friends`, `app.yorin.nightly`: names `<package>_preferences.xml`.
  final String? packageName;

  /// The old databases, in the order they are read.
  static const mangaDb = 'tachiyomi.db';
  static const mediaDb = 'media.db';
  static const novelDb = 'novel.db';
  static const accountDb = 'account.db';
  static const legacyDatabases = [mangaDb, mediaDb, novelDb, accountDb];

  /// SQLite's side files of a database.
  static const sideSuffixes = ['-wal', '-shm', '-journal'];

  String legacyDb(String name) => p.join(databasesDir, name);
  String get target => p.join(supportDir, YorinDatabase.fileName);
  String get staging => '$target.android-import';
  String get preImport => '$target.pre-android-import';
  String get workDir => p.join(supportDir, 'android-import');

  /// Where the last native release left its full backup (`PreSwitchBackupWorker`), for "Restore from backup".
  String get preSwitchBackupDir => PreSwitchBackup.androidDirectory(supportDir);
  String get snapshotDir => p.join(workDir, 'snapshot');

  /// The old app's saved novel chapters (`NovelFiles.downloads`); this app keeps them in `novel-downloads`.
  String get legacyNovelDownloads => p.join(supportDir, 'novels', 'downloads');

  /// `/data/user/0/app.yorin` → `app.yorin`.
  static String? _guessPackage(String dataDir) {
    final name = p.basename(dataDir);
    return name.startsWith('app.yorin') ? name : null;
  }
}

/// Something else the old app kept that moves at import time (the Friends session in the Friends build). Runs after
/// the database and settings; a failure is a warning, never a failed import.
abstract interface class LegacyImportExtension {
  String get name;

  /// Returns warnings for the user, if any.
  Future<List<MigrationIssue>> apply(AndroidImportPaths paths);
}

class AndroidDataImporter {
  AndroidDataImporter({
    required this.paths,
    required this.migrations,
    required this.settings,
    this.secrets,
    this.extensions = const [],
    this.onProgress,
    this.useIsolate = true,
    this.log,
    int Function()? clock,
  }) : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  final AndroidImportPaths paths;
  final List<Migration> migrations;
  final SettingsStore settings;

  /// Null skips the account and tracker logins (tests, or a build without secure storage).
  final LegacySecretsImporter? secrets;
  final List<LegacyImportExtension> extensions;
  final ImportProgressListener? onProgress;

  /// Where the old-versus-new comparison is logged (default: `dart:developer`).
  final void Function(String message)? log;

  /// Reads and writes the database on a background isolate (staging mode only).
  final bool useIsolate;
  final int Function() _clock;

  /// Whether the import already ran (or found nothing) on this install.
  bool get isDone => settings.get(AndroidImportKeys.completedAt) > 0;

  /// Whether the old app left anything to import.
  bool hasLegacyData() =>
      AndroidImportPaths.legacyDatabases.take(3).any((name) => File(paths.legacyDb(name)).existsSync()) ||
      !LegacyPreferences.read(paths.sharedPrefsDir, packageName: paths.packageName).isEmpty;

  /// The folder the old app kept its backups in (`storage_dir`, a `content://` tree URI or a path), for the
  /// "Restore from backup" fallback; null when it never set one.
  String? legacyBackupFolder() {
    final prefs = LegacyPreferences.read(paths.sharedPrefsDir, packageName: paths.packageName);
    final dir = prefs.main.string('${androidAppStatePrefix}storage_dir') ?? prefs.main.string('storage_dir');
    return dir == null || dir.isEmpty ? null : dir;
  }

  void _report(ImportStep step, double fraction, [String? detail]) =>
      onProgress?.call(ImportProgress(step, fraction, detail: detail));

  /// Runs the import once. An entry that cannot be written is left out and named in [ImportOutcome.issues]; the rest
  /// is kept, so one bad title never holds up the update. Pass the open [database] when the app already opened
  /// `tachiyomi.sqlite`; otherwise call this before opening it, and the file is swapped in.
  Future<ImportOutcome> run({YorinDatabase? database}) async {
    if (isDone) return ImportOutcome(ImportStatus.alreadyDone);
    _report(ImportStep.checking, 0.01);
    final prefs = LegacyPreferences.read(paths.sharedPrefsDir, packageName: paths.packageName);
    final hasDatabases = AndroidImportPaths.legacyDatabases.take(3).any((n) => File(paths.legacyDb(n)).existsSync());
    if (!hasDatabases && prefs.isEmpty) {
      await _markDone('nothing');
      _report(ImportStep.done, 1);
      return ImportOutcome(ImportStatus.nothingToImport);
    }

    final _WorkerResult work;
    final Directory backup;
    final Map<String, int> sourceCounts;
    List<BackupExtensionRepo> legacyRepos = const [];
    try {
      _report(ImportStep.copying, 0.03);
      // A full copy of the old files first, kept untouched (an earlier run's copy is reused). If it cannot be
      // written, nothing is imported.
      backup = _backUpNativeFiles();
      await settings.set(AndroidImportKeys.backupPath, backup.path);
      final snapshot = _snapshot();
      sourceCounts = countAndroidLegacy(
        mangaDb: snapshot[AndroidImportPaths.mangaDb],
        mediaDb: snapshot[AndroidImportPaths.mediaDb],
        novelDb: snapshot[AndroidImportPaths.novelDb],
      );
      legacyRepos = _readExtensionRepos(snapshot[AndroidImportPaths.mangaDb]);
      final args = _WorkerArgs(
        snapshot: snapshot,
        target: paths.target,
        staging: paths.staging,
        migrations: migrations,
        now: _clock(),
      );
      if (database != null) {
        _backupOpenDatabase(database);
        work = _importInto(database, args, _report);
      } else if (useIsolate) {
        work = await _runInIsolate(args);
      } else {
        work = _importToStaging(args, _report);
      }
      if (database == null) _swapIn();
    } on PartialImportException catch (e) {
      _cleanUpWork();
      await _recordFailure(e);
      return ImportOutcome(ImportStatus.failed, errors: e.errors, error: e);
    } catch (e) {
      _cleanUpWork();
      await _recordFailure(e);
      return ImportOutcome(ImportStatus.failed, error: e);
    }

    final warnings = <MigrationIssue>[];
    void failed(String message, Object error, MigrationArea area) =>
        warnings.add(MigrationIssue(message, area: area, detail: '$error'));
    var counts = work.counts;

    // The saved chapters' files, now that the rows they belong to are committed (copied, so the old ones stay).
    final missed = _copyNovelDownloads(work.novelDownloads);
    if (missed.isNotEmpty) {
      warnings.add(MigrationIssue(currentL10n().coreImportNovelChaptersMissed(missed.length), area: MigrationArea.downloads, items: missed));
    }

    // The Mihon / Aniyomi extension repositories (the old `extension_store` table) with their signing keys and names.
    try {
      await _applyExtensionRepos(legacyRepos);
    } catch (e) {
      failed(currentL10n().coreImportPartFailed(currentL10n().coreImportLabelRepos), e, MigrationArea.sources);
    }

    _report(ImportStep.settings, 0.88);
    try {
      final result = await LegacySettingsImporter(settings).apply(prefs, mangaNotes: work.mangaNotes, titleIds: _legacyTitleIds(database, {for (final n in AndroidImportPaths.legacyDatabases) n: p.join(paths.snapshotDir, n)}));
      counts = counts.copyWith(settings: result.applied.length);
      warnings.addAll(result.warnings);
      await _queueTrackerUpdates(
        _waitingTrackerUpdates(database, {for (final n in AndroidImportPaths.legacyDatabases) n: p.join(paths.snapshotDir, n)}),
      );
    } catch (e) {
      // The library is in; the settings can be set again by hand. Not worth failing (and re-merging) over.
      failed(currentL10n().coreImportSettingsFailed, e, MigrationArea.settings);
    }

    _report(ImportStep.accounts, 0.93);
    final secrets = this.secrets;
    if (secrets != null) {
      try {
        final result = await secrets.apply(prefs);
        counts = counts.copyWith(secrets: result.moved);
        warnings.addAll(result.warnings);
      } catch (e) {
        failed(currentL10n().coreImportLoginsFailed, e, MigrationArea.account);
      }
    }
    for (final extension in extensions) {
      try {
        warnings.addAll(await extension.apply(paths));
      } catch (e) {
        failed(currentL10n().coreImportPartFailed(extension.name), e, MigrationArea.settings);
      }
    }

    _report(ImportStep.finishing, 0.97);
    // Old against new: whatever is missing is named for the user. It never blocks: the old files and the backup stay.
    final report = _verify(backup, sourceCounts, database, counts);
    report.record(log: log);
    final failedTitles = {...work.failedTitles};
    if (!report.ok) {
      final snapshot = {for (final n in AndroidImportPaths.legacyDatabases) n: p.join(paths.snapshotDir, n)};
      failedTitles.addAll(_withLibrary(database, (db) => missingAndroidTitles(
        db,
        mangaDb: snapshot[AndroidImportPaths.mangaDb],
        mediaDb: snapshot[AndroidImportPaths.mediaDb],
        novelDb: snapshot[AndroidImportPaths.novelDb],
      )));
      if (mismatchIssue(report) case final issue?) warnings.add(issue);
    }
    await _markDone(work.errors.isNotEmpty ? 'partial' : (report.ok ? 'imported' : 'unverified'));
    _cleanUpWork();
    _report(ImportStep.done, 1);
    final outcome = ImportOutcome(
      failedTitles.isNotEmpty || !report.ok ? ImportStatus.importedWithErrors : ImportStatus.imported,
      counts: counts,
      errors: work.errors,
      failedTitles: failedTitles.toList(),
      warnings: warnings,
      report: report,
    );
    await saveMigrationIssues(settings, outcome.issues);
    return outcome;
  }

  /// Tries the named library titles once more, from the copy of the old databases, into the open [database]. Only
  /// those titles are written; everything else in the library stays as the user has it now. Returns the ones still
  /// missing.
  List<String> retryTitles(YorinDatabase database, List<String> names) {
    if (PreFlutterBackup.find(paths.supportDir) == null) return names;
    return _withOldDatabases((snapshot) {
      final data = _readSnapshot(
        _WorkerArgs(snapshot: snapshot, target: paths.target, staging: paths.staging, migrations: migrations, now: _clock()),
        (_, _, [_]) {},
      ).backup;
      final wanted = names.toSet();
      final manga = [for (final m in data.manga) if (wanted.contains(m.title)) m];
      final anime = [for (final m in data.anime) if (wanted.contains(m.title)) m];
      final novels = [for (final m in data.novels) if (wanted.contains(m.title)) m];
      // Only the categories these titles are in: one the user deleted since does not come back for the others.
      List<BackupCategory> used(List<BackupCategory> all, Iterable<List<int>> orders) {
        final wanted = {for (final o in orders) ...o};
        return [for (final c in all) if (wanted.contains(c.order)) c];
      }

      final found = {for (final m in manga) m.title, for (final m in anime) m.title, for (final m in novels) m.title};
      final result = BackupRestorer(database).restore(
        Backup(
          manga: manga,
          categories: used(data.categories, manga.map((m) => m.categories)),
          sources: data.sources,
          anime: anime,
          animeCategories: used(data.animeCategories, anime.map((m) => m.categories)),
          animeSources: data.animeSources,
          novels: novels,
          novelCategories: used(data.novelCategories, novels.map((m) => m.categories)),
          novelSources: data.novelSources,
        ),
        now: _clock(),
        includeNovels: true,
      );
      return [for (final n in names) if (!found.contains(n) || result.failedTitles.contains(n)) n];
    });
  }

  /// Runs [body] with copies of the old databases, by name (from the backup, or from where the old app kept them),
  /// in a temporary folder: SQLite writes side files next to what it opens.
  T _withOldDatabases<T>(T Function(Map<String, String> copies) body) {
    final backup = PreFlutterBackup.find(paths.supportDir);
    final work = Directory.systemTemp.createTempSync('yorin-old');
    try {
      final copies = <String, String>{};
      for (final name in AndroidImportPaths.legacyDatabases) {
        for (final suffix in ['', ...AndroidImportPaths.sideSuffixes]) {
          final file = File(backup == null ? '${paths.legacyDb(name)}$suffix' : p.join(backup.path, 'databases', '$name$suffix'));
          if (!file.existsSync()) continue;
          file.copySync(p.join(work.path, '$name$suffix'));
          if (suffix.isEmpty) copies[name] = p.join(work.path, name);
        }
      }
      return body(copies);
    } finally {
      work.deleteSync(recursive: true);
    }
  }

  /// For an install that imported before the settings kept per title and per category were carried: writes them, and
  /// any other old setting the app has none for. What the user set since stays.
  Future<Set<String>> catchUpTitleSettings({YorinDatabase? database}) async {
    final (ids, waiting) = _withOldDatabases(
      (copies) => (_legacyTitleIds(database, copies), _waitingTrackerUpdates(database, copies)),
    );
    await _queueTrackerUpdates(waiting);
    final prefs = LegacyPreferences.read(paths.sharedPrefsDir, packageName: paths.packageName);
    return applyAndroidExtraSettings(settings, prefs.main, titleIds: ids);
  }

  /// Copies the old databases (with side files) and preference files to `pre-flutter-migration/<time>`. The old files
  /// stay where they are.
  Directory _backUpNativeFiles() {
    final files = <String, String>{
      for (final name in AndroidImportPaths.legacyDatabases) 'databases/$name': paths.legacyDb(name),
      'shared_prefs': paths.sharedPrefsDir,
    };
    return PreFlutterBackup.create(
      supportDir: paths.supportDir,
      files: files,
      info: {'platform': 'android', 'package': paths.packageName},
      now: DateTime.fromMillisecondsSinceEpoch(_clock(), isUtc: true),
    );
  }

  /// The numbers of the imported library, next to the [source] ones taken from the old databases.
  MigrationReport _verify(Directory backup, Map<String, int> source, YorinDatabase? open, ImportCounts counts) {
    return _withLibrary(open, (db) {
      final imported = countFlutterSchema(db);
      // The Mihon repositories live in a setting, not in the library database.
      imported['extension repos'] = (imported['extension repos'] ?? 0) + settings.get(SettingKeys.localExtensionRepositories).length;
      final extras = <String, int>{
        'saved novel chapters': countFiles(paths.legacyNovelDownloads),
      };
      final importedExtras = <String, int>{
        'saved novel chapters': countFiles(p.join(paths.supportDir, 'novel-downloads')),
      };
      // Settings and logins have no one-to-one count (many old preferences have no equivalent): shown, never blocking.
      final prefs = LegacyPreferences.read(paths.sharedPrefsDir, packageName: paths.packageName);
      // Every non-secret preference is kept raw (and the mapped ones are in their own settings): all must be there.
      extras['settings'] = rawCopyOf(prefs.main).length;
      importedExtras['settings'] = _rawPrefsKept();
      extras['trusted extensions'] = parseTrustedExtensions(
        prefs.main.stringSet('${androidAppStatePrefix}trusted_extensions') ?? prefs.main.stringSet('trusted_extensions'),
      ).length;
      importedExtras['trusted extensions'] = settings.get(LegacyExtraKeys.pendingTrusted).length;
      return MigrationReport.compare(
        {...source, ...extras},
        {...imported, ...importedExtras},
        backupPath: backup.path,
        informational: {'sources'},
      );
    });
  }

  /// Runs [body] on the imported library: the [open] one, or the file just swapped in.
  T _withLibrary<T>(YorinDatabase? open, T Function(Database db) body) {
    if (open != null) return body(open.raw);
    final db = sqlite3.open(paths.target, mode: OpenMode.readOnly);
    try {
      return body(db);
    } finally {
      db.close();
    }
  }

  List<BackupExtensionRepo> _readExtensionRepos(String? mangaDb) {
    if (mangaDb == null) return const [];
    final db = sqlite3.open(mangaDb, mode: OpenMode.readOnly);
    try {
      return [
        for (final r in db.select('SELECT index_url, name, signing_key FROM extension_store ORDER BY index_url'))
          BackupExtensionRepo(
            indexUrl: '${r['index_url']}',
            name: '${r['name'] ?? ''}',
            signingKey: '${r['signing_key'] ?? ''}',
            contactWebsite: '',
          ),
      ];
    } on SqliteException {
      return const [];
    } finally {
      db.close();
    }
  }

  /// Adds the old repositories this install lacks (never removing or reordering what it has) with their keys and names.
  Future<void> _applyExtensionRepos(List<BackupExtensionRepo> repos) async {
    if (repos.isEmpty) return;
    final urls = settings.get(SettingKeys.localExtensionRepositories);
    final missing = extensionReposToRestore(repos, urls);
    if (missing.isNotEmpty) await settings.set(SettingKeys.localExtensionRepositories, [...urls, ...missing]);
    final keys = extensionRepositoryKeysToRestore(repos, settings.get(SettingKeys.localExtensionRepositoryKeys));
    if (keys != null) await settings.set(SettingKeys.localExtensionRepositoryKeys, keys);
    final names = decodeRepositoryKeys(settings.get(SettingKeys.localExtensionRepositoryNames));
    var changed = false;
    for (final repo in repos) {
      final address = repositoryAddress(repo.indexUrl);
      if (repo.name.trim().isEmpty || names.containsKey(address)) continue;
      names[address] = repo.name.trim();
      changed = true;
    }
    if (changed) await settings.set(SettingKeys.localExtensionRepositoryNames, encodeRepositoryKeys(names));
  }

  int _rawPrefsKept() {
    try {
      final v = jsonDecode(settings.get(LegacyExtraKeys.rawPrefs));
      return v is Map ? v.length : 0;
    } catch (_) {
      return 0;
    }
  }

  /// Counts a launch after the import (call once per app start).
  Future<void> noteLaunch() async {
    if (!isDone || settings.get(AndroidImportKeys.oldFilesRemoved)) return;
    await settings.set(AndroidImportKeys.launchesSince, settings.get(AndroidImportKeys.launchesSince) + 1);
  }

  // The old databases, preference files and downloads are never removed by this app: they stay for the user (and for
  // "Restore from backup"), next to the full copy in `pre-flutter-migration/`.

  // MARK: Steps

  /// The old app's novel downloads (`files/novels/downloads/<novel>/<chapter>.html`) copied to where this app reads
  /// them (`<support>/novel-downloads/<novel>/<chapter>.html`, `NovelDownloads.file`) under the new ids. Returns
  /// the chapters that could not be copied, as "Book · Chapter".
  List<String> _copyNovelDownloads(List<NovelDownloadCopy> downloads) {
    final missed = <String>[];
    for (final d in downloads) {
      final from = File(p.join(paths.legacyNovelDownloads, '${d.oldNovelId}', '${d.oldChapterId}.html'));
      final to = File(p.join(paths.supportDir, 'novel-downloads', '${d.newNovelId}', '${d.newChapterId}.html'));
      try {
        if (to.existsSync() || !from.existsSync()) continue;
        to.parent.createSync(recursive: true);
        from.copySync(to.path);
      } on FileSystemException {
        missed.add(d.label);
      }
    }
    return missed;
  }

  /// What the per-title preferences are keyed by, read from the old databases (read-only, best effort): the media
  /// titles' `sourceId|url` (native hashes it into the key), the category names behind the update pickers, and the
  /// new row id of each title.
  LegacyTitleIds _legacyTitleIds(YorinDatabase? database, Map<String, String> copies) {
    final mediaKeys = <String>[];
    final categoryNames = <int, String>{0: ''};
    void read(String name, void Function(Database db) body) {
      final path = copies[name];
      if (path == null) return;
      Database? db;
      try {
        db = sqlite3.open(path);
        body(db);
      } on Object catch (e) {
        // The keys stay in the raw copy.
        log?.call('per-title settings from $name: $e');
      } finally {
        db?.close();
      }
    }

    /// Old row id to the new row id of the same title.
    Map<int, int> matched(String name, String oldSql, String newSql) {
      final ids = <int, int>{};
      read(name, (old) {
        final now = _withLibrary(database, (db) => {
          for (final r in db.select(newSql)) (r['s'], r['u']): (r['i'] as num).toInt(),
        });
        for (final r in old.select(oldSql)) {
          if (now[(r['s'], r['u'])] case final id?) ids[(r['i'] as num).toInt()] = id;
        }
      });
      return ids;
    }

    const media = 'SELECT id AS i, source_id AS s, url AS u FROM media';
    const novel = 'SELECT _id AS i, source_id AS s, url AS u FROM novel';
    final mediaIds = matched(AndroidImportPaths.mediaDb, media, 'SELECT _id AS i, source_id AS s, url AS u FROM media');
    final mediaByKey = <String, int>{};
    read(AndroidImportPaths.mediaDb, (db) {
      for (final r in db.select(media)) {
        final key = '${r['s']}|${r['u']}';
        mediaKeys.add(key);
        if (mediaIds[r['i']] case final id?) mediaByKey[key] = id;
      }
    });
    read(AndroidImportPaths.mangaDb, (db) {
      for (final r in db.select('SELECT id, name FROM category')) {
        categoryNames[(r['id'] as num).toInt()] = '${r['name']}';
      }
    });
    return LegacyTitleIds(
      mediaKeys: mediaKeys,
      categoryNames: categoryNames,
      mediaIds: mediaIds,
      mediaByKey: mediaByKey,
      novelIds: matched(AndroidImportPaths.novelDb, novel, novel),
      mangaIds: matched(
        AndroidImportPaths.mangaDb,
        'SELECT id AS i, source_id AS s, remote_url AS u FROM manga',
        'SELECT _id AS i, source AS s, url AS u FROM mangas',
      ),
    );
  }

  /// Tracker updates the old app could not send yet go on this app's own queue. A retry reads the tracker first and
  /// never lowers its progress, so one that was sent since does no harm.
  Future<void> _queueTrackerUpdates(List<PendingTrackUpdate> waiting) async {
    final queue = PendingTrackUpdates(settings);
    for (final update in waiting) {
      await queue.add(update.kind, update.ownerId, update.syncId, update.chapter);
    }
  }

  /// The old app's waiting updates, with the titles they have here.
  List<PendingTrackUpdate> _waitingTrackerUpdates(YorinDatabase? database, Map<String, String> copies) {
    final waiting = readNativeTrackingQueue(paths.sharedPrefsDir);
    final copy = copies[AndroidImportPaths.mangaDb];
    if (waiting.isEmpty || copy == null) return const [];
    final mangaIds = _legacyTitleIds(database, copies).mangaIds;
    final old = sqlite3.open(copy);
    try {
      return [
        for (final update in waiting)
          for (final row in old.select('SELECT manga_id, tracker_id FROM manga_track WHERE id = ?', [update.trackId]))
            if (mangaIds[(row['manga_id'] as num).toInt()] case final id?)
              PendingTrackUpdate(TrackKind.manga, id, (row['tracker_id'] as num).toInt(), update.lastChapterRead),
      ];
    } finally {
      old.close();
    }
  }

  /// Copies each old database with its side files into the work folder; returns the copies' paths by name.
  Map<String, String> _snapshot() {
    final dir = Directory(paths.snapshotDir);
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    final copies = <String, String>{};
    for (final name in AndroidImportPaths.legacyDatabases.take(3)) {
      final source = File(paths.legacyDb(name));
      if (!source.existsSync()) continue;
      final copy = p.join(dir.path, name);
      source.copySync(copy);
      for (final suffix in AndroidImportPaths.sideSuffixes) {
        final side = File('${source.path}$suffix');
        if (side.existsSync()) side.copySync('$copy$suffix');
      }
      copies[name] = copy;
    }
    return copies;
  }

  /// Keeps a copy of the open database before writing into it.
  void _backupOpenDatabase(YorinDatabase database) {
    _deleteWithSides(paths.preImport);
    database.raw.execute('VACUUM INTO ?', [paths.preImport]);
  }

  /// Moves the current `tachiyomi.sqlite` (if any) aside and the staging file in.
  void _swapIn() {
    _report(ImportStep.finishing, 0.86);
    final target = File(paths.target);
    final moved = <(String, String)>[];
    try {
      if (target.existsSync()) {
        _deleteWithSides(paths.preImport);
        for (final suffix in ['', ...AndroidImportPaths.sideSuffixes]) {
          final file = File('${paths.target}$suffix');
          if (file.existsSync()) {
            file.renameSync('${paths.preImport}$suffix');
            moved.add(('${paths.target}$suffix', '${paths.preImport}$suffix'));
          }
        }
      }
      File(paths.staging).renameSync(paths.target);
    } catch (_) {
      // Put the previous file back so the app opens what it had.
      for (final (from, to) in moved.reversed) {
        if (File(to).existsSync() && !File(from).existsSync()) File(to).renameSync(from);
      }
      rethrow;
    }
  }

  void _cleanUpWork() {
    _deleteWithSides(paths.staging);
    final dir = Directory(paths.workDir);
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }

  Future<void> _markDone(String how) async {
    await settings.set(AndroidImportKeys.completedAt, _clock());
    await settings.set(AndroidImportKeys.completedAs, how);
    await settings.set(AndroidImportKeys.lastError, '');
  }

  Future<void> _recordFailure(Object error) async {
    await settings.set(AndroidImportKeys.attempts, settings.get(AndroidImportKeys.attempts) + 1);
    final text = '$error';
    await settings.set(AndroidImportKeys.lastError, text.length > 1000 ? text.substring(0, 1000) : text);
  }

  Future<_WorkerResult> _runInIsolate(_WorkerArgs args) async {
    final port = ReceivePort();
    final listener = onProgress;
    final sub = port.listen((message) {
      if (message is (int, double, String?)) {
        listener?.call(ImportProgress(ImportStep.values[message.$1], message.$2, detail: message.$3));
      }
    });
    try {
      return await _isolateImport(args, port.sendPort);
    } finally {
      await sub.cancel();
      port.close();
    }
  }
}

/// Top level, so the closure sent to the isolate holds only [args] and [send].
Future<_WorkerResult> _isolateImport(_WorkerArgs args, SendPort send) => Isolate.run(
  () => _importToStaging(args, (step, fraction, [detail]) => send.send((step.index, fraction, detail))),
  debugName: 'android-import',
);

void _deleteWithSides(String path) {
  for (final suffix in ['', ...AndroidImportPaths.sideSuffixes]) {
    final file = File('$path$suffix');
    if (file.existsSync()) file.deleteSync();
  }
}

typedef _Report = void Function(ImportStep step, double fraction, [String? detail]);

class _WorkerArgs {
  _WorkerArgs({
    required this.snapshot,
    required this.target,
    required this.staging,
    required this.migrations,
    required this.now,
  });

  /// Database name → its private copy.
  final Map<String, String> snapshot;
  final String target;
  final String staging;
  final List<Migration> migrations;
  final int now;
}

class _WorkerResult {
  _WorkerResult({required this.counts, required this.errors, required this.failedTitles, required this.mangaNotes, required this.novelDownloads});

  final ImportCounts counts;
  final List<String> errors;
  final List<String> failedTitles;
  final Map<(int, String), String> mangaNotes;
  final List<NovelDownloadCopy> novelDownloads;
}

/// Reads the snapshot into [LegacyData].
LegacyData _readSnapshot(_WorkerArgs args, _Report report) {
  Database? open(String name) {
    final path = args.snapshot[name];
    return path == null ? null : sqlite3.open(path);
  }

  final dbs = LegacyDatabases(
    manga: open(AndroidImportPaths.mangaDb),
    media: open(AndroidImportPaths.mediaDb),
    novel: open(AndroidImportPaths.novelDb),
  );
  try {
    return LegacyDatabaseReader(
      dbs,
      onProgress: (step, done, total) {
        final (start, span) = switch (step) {
          ImportStep.readingLibrary => (0.1, 0.25),
          ImportStep.readingMedia => (0.35, 0.08),
          _ => (0.43, 0.07),
        };
        report(step, start + (total == 0 ? span : span * done / total), total == 0 ? null : '$done of $total');
      },
    ).read();
  } finally {
    dbs.dispose();
  }
}

/// Builds the staging database: a copy of the current one (if any), migrated, with the import merged in, checked.
_WorkerResult _importToStaging(_WorkerArgs args, _Report report) {
  final data = _readSnapshot(args, report);
  report(ImportStep.writing, 0.5);
  _deleteWithSides(args.staging);
  if (File(args.target).existsSync()) {
    final current = sqlite3.open(args.target);
    try {
      current.execute('VACUUM INTO ?', [args.staging]);
    } finally {
      current.close();
    }
  }
  final db = YorinDatabase.open(args.staging, args.migrations);
  try {
    final result = _write(db, data, args);
    report(ImportStep.writing, 0.8);
    final check = db.raw.select('PRAGMA quick_check').first.values.first;
    if (check != 'ok') throw StateError('The imported database failed its check: $check');
    db.raw.execute('PRAGMA wal_checkpoint(TRUNCATE)');
    db.raw.select('PRAGMA journal_mode = DELETE');
    return result;
  } finally {
    db.close();
  }
}

/// Imports into an already open database, in one transaction.
_WorkerResult _importInto(YorinDatabase db, _WorkerArgs args, _Report report) {
  final data = _readSnapshot(args, report);
  report(ImportStep.writing, 0.5);
  final result = _write(db, data, args);
  report(ImportStep.writing, 0.85);
  return result;
}

/// The tables the import writes besides the restore's.
const _importTables = {
  'media_mapping',
  'title_alias',
  'chapter_finishes',
  'sync_changes',
  'media_sync_changes',
  'novel_sync_changes',
  'sync_position_devices',
  'media_sync_position_devices',
  'novel_sync_position_devices',
};

/// The restore plus the patches, in one transaction: any throw rolls all of it back.
///
/// The change-tracking triggers are suppressed meanwhile: without that, every imported row would be stamped with
/// the import's time and win over newer changes other devices made since the old app last synced. The old app's own
/// stamps are copied over instead ([applyLegacyPatches]), as a sync apply keeps the other device's times.
_WorkerResult _write(YorinDatabase db, LegacyData data, _WorkerArgs args) {
  final (errors, failedTitles, downloads) = db.write({...restoreTables, ..._importTables}, (raw) {
    final suppress = raw.select('SELECT suppress FROM sync_flags WHERE id = 1').firstOrNull?['suppress'] as int?;
    raw.execute('INSERT OR IGNORE INTO sync_flags (id, suppress, clock) VALUES (1, 0, NULL)');
    raw.execute('UPDATE sync_flags SET suppress = 1 WHERE id = 1');
    final categoriesBefore = existingCategoryIds(raw);
    final result = BackupRestorer(db).restore(data.backup, now: args.now, includeNovels: true);
    // Nothing got in, or the disk filled up half way: roll back, so a retry starts clean.
    final restored = result.mangaRestored + result.mediaRestored + result.novelsRestored;
    if (result.errors.isNotEmpty && (restored == 0 || result.errors.any(isOutOfSpace))) throw PartialImportException(result.errors);
    final downloads = applyLegacyPatches(raw, data.patches, categoriesBefore: categoriesBefore);
    raw.execute('UPDATE sync_flags SET suppress = ? WHERE id = 1', [suppress ?? 0]);
    return (result.errors, result.failedTitles, downloads);
  });
  return _WorkerResult(
    counts: data.counts,
    errors: errors,
    failedTitles: failedTitles,
    mangaNotes: data.patches.mangaNotes,
    novelDownloads: downloads,
  );
}

/// The ids of the categories of each kind, before the restore creates any.
Map<String, Set<int>> existingCategoryIds(Database raw) => {
  for (final table in const ['categories', 'media_category', 'novel_category'])
    table: {for (final r in raw.select('SELECT _id FROM $table')) r['_id'] as int},
};

/// A downloaded novel chapter's saved HTML, from the old app's path (its ids) to the new one's (the new ids).
/// [label] is "Book · Chapter", for the list of what could not be copied.
typedef NovelDownloadCopy = ({int oldNovelId, int oldChapterId, int newNovelId, int newChapterId, String label});

/// Writes back what the backup format has no field for, matching entries on (source, url). [categoriesBefore] is
/// [existingCategoryIds] from before the restore: only categories the import created take the old uuids. Returns
/// the downloaded novel chapters whose files are to be copied once the import is committed.
List<NovelDownloadCopy> applyLegacyPatches(
  Database raw,
  LegacyPatches patches, {
  Map<String, Set<int>> categoriesBefore = const {},
}) {
  for (final entry in patches.sourceLanguages.entries) {
    raw.execute("UPDATE sources SET lang = ? WHERE _id = ? AND lang = ''", [entry.value, entry.key]);
  }
  for (final m in patches.manga) {
    raw.execute(
      'UPDATE mangas SET last_update = MAX(COALESCE(last_update, 0), ?), initialized = MAX(initialized, ?), '
      "memo = CASE WHEN ? IS NOT NULL AND memo = '{}' THEN ? ELSE memo END WHERE source = ? AND url = ?",
      [m.lastUpdate, m.initialized ? 1 : 0, m.memo, m.memo, m.source, m.url],
    );
  }
  for (final m in patches.media) {
    raw.execute(
      'UPDATE media SET last_update = MAX(last_update, ?), initialized = MAX(initialized, ?), '
      "notes = CASE WHEN notes = '' THEN ? ELSE notes END WHERE source_id = ? AND url = ?",
      [m.lastUpdate, m.initialized ? 1 : 0, m.notes, m.source, m.url],
    );
  }
  for (final n in patches.novels) {
    raw.execute(
      'UPDATE novel SET last_update = MAX(last_update, ?), initialized = MAX(initialized, ?), chapter_flags = ?, '
      'file_path = COALESCE(file_path, ?), file_sha256 = COALESCE(file_sha256, ?), '
      'cover_url = COALESCE(cover_url, ?) WHERE source_id = ? AND url = ?',
      [n.lastUpdate, n.initialized ? 1 : 0, n.chapterFlags, n.filePath, n.fileSha256, n.localCover, n.source, n.url],
    );
  }
  final downloads = <NovelDownloadCopy>[];
  for (final MapEntry(key: (source, url), value: chapters) in patches.downloadedNovelChapters.entries) {
    final novel = raw.select('SELECT _id, title FROM novel WHERE source_id = ? AND url = ?', [source, url]).firstOrNull;
    if (novel == null) continue;
    final novelId = novel['_id'] as int;
    for (final chapter in chapters) {
      final row = raw.select('SELECT _id, name FROM novel_chapter WHERE novel_id = ? AND url = ?', [
        novelId,
        chapter.url,
      ]).firstOrNull;
      if (row == null) continue;
      final chapterId = row['_id'] as int;
      raw.execute('UPDATE novel_chapter SET downloaded = 1 WHERE _id = ?', [chapterId]);
      downloads.add((
        oldNovelId: chapter.oldNovelId,
        oldChapterId: chapter.oldChapterId,
        newNovelId: novelId,
        newChapterId: chapterId,
        label: '${novel['title']} · ${row['name']}',
      ));
    }
  }
  for (final r in patches.novelRepos) {
    raw.execute(
      'INSERT INTO novel_source_repo (url, name, kind, added_at, position) VALUES (?, ?, ?, ?, ?) '
      'ON CONFLICT(url) DO NOTHING',
      [r.url, r.name, r.kind, r.addedAt, r.position],
    );
  }
  for (final m in patches.mediaMappings) {
    // A mapping made on this device in the meantime wins (ON CONFLICT REPLACE would drop it).
    raw.execute(
      'INSERT INTO media_mapping (catalog_provider, catalog_id, source_id, url, manual, updated_at) '
      'SELECT ?, ?, ?, ?, 0, ? WHERE NOT EXISTS (SELECT 1 FROM media_mapping '
      'WHERE catalog_provider = ? AND catalog_id = ? AND source_id = ?)',
      [m.provider, m.catalogId, m.sourceId, m.url, m.updatedAt, m.provider, m.catalogId, m.sourceId],
    );
  }
  for (final a in patches.titleAliases) {
    raw.execute(
      'INSERT OR IGNORE INTO title_alias (title_key, kind, english, source, remote_id, fetched_at) VALUES (?, ?, ?, ?, ?, ?)',
      [a.titleKey, a.kind, a.english, a.source, a.remoteId, a.fetchedAt],
    );
  }

  // Category identities: a category the import created takes the old uuid (when no category here has it), so the
  // old stamps and other devices keep pointing at it; a category matched by name keeps its own, and the old
  // stamps are moved onto it.
  final uuidMap = <String, String>{};
  for (final c in patches.categoryUuids) {
    final before = categoriesBefore[c.table] ?? const <int>{};
    final local = raw
        .select('SELECT _id, name, sync_uuid FROM ${c.table}')
        .where((r) => (r['name'] as String).toLowerCase() == c.name.toLowerCase())
        .firstOrNull;
    if (local == null) continue;
    final id = local['_id'] as int;
    final current = local['sync_uuid'] as String?;
    if (!before.contains(id) &&
        current != c.uuid &&
        raw.select('SELECT 1 FROM ${c.table} WHERE sync_uuid = ?', [c.uuid]).isEmpty) {
      raw.execute('UPDATE ${c.table} SET sync_uuid = ? WHERE _id = ?', [c.uuid, id]);
      uuidMap[c.uuid] = c.uuid;
    } else if (current != null) {
      uuidMap[c.uuid] = current;
    }
  }

  // The old change stamps, the later time winning.
  for (final s in patches.syncStamps) {
    final key = s.entity == 'category' ? (uuidMap[s.key] ?? s.key) : s.key;
    raw.execute(
      'INSERT INTO ${s.table} (entity, key, field, updated_at) VALUES (?, ?, ?, ?) '
      'ON CONFLICT(entity, key, field) DO UPDATE SET updated_at = MAX(updated_at, excluded.updated_at)',
      [s.entity, key, s.field, s.updatedAt],
    );
  }
  for (final d in patches.positionDevices) {
    raw.execute(
      'INSERT INTO ${d.table} (key, device_id, device_name, updated_at) VALUES (?, ?, ?, ?) '
      'ON CONFLICT(key) DO UPDATE SET device_id = excluded.device_id, device_name = excluded.device_name, '
      'updated_at = excluded.updated_at WHERE excluded.updated_at > updated_at',
      [d.key, d.deviceId, d.deviceName, d.updatedAt],
    );
  }

  // Reading habits: Android counts finished chapters from the history; here they are logged in chapter_finishes,
  // which the restore does not fill (the iOS migration that added the table seeds it the same way).
  raw.execute('''
    INSERT OR IGNORE INTO chapter_finishes (chapter_id, manga_id, finished_at)
    SELECT c._id, c.manga_id, h.history_last_read FROM history h
    JOIN chapters c ON c._id = h.history_chapter_id
    WHERE c.read = 1 AND h.history_last_read > 0
  ''');
  return downloads;
}

/// Reads the old preferences (for callers that show what will move before running).
LegacyPreferences readLegacyPreferences(AndroidImportPaths paths) =>
    LegacyPreferences.read(paths.sharedPrefsDir, packageName: paths.packageName);

/// Exposed for tests: the XML reader the importer uses.
SharedPrefsFile readSharedPrefsFile(String dir, String name) => SharedPrefsFile.read(dir, name);
