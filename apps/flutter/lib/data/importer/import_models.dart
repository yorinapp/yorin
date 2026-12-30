/// The one-time Android importer's state, progress and outcome (docs/flutter-rewrite.md sections 3 and 8). No
/// Flutter imports.
library;

import 'dart:io' show FileSystemException;

import '../settings/setting_keys.dart';
import 'migration_issue.dart';
import 'migration_safety.dart';
import '../settings/setting_value.dart';
import '../../l10n/l10n.dart';

/// The importer's own settings: device-only, never in backups or sync.
abstract final class AndroidImportKeys {
  /// When the import finished (ms since epoch); 0 while it hasn't. This is the "runs once" marker.
  static const completedAt = IntKey('android_import_completed_at', SettingKind.int, 0, synced: false);

  /// What finished: `imported`, `nothing` (a fresh install) or `partial` (the user accepted the errors).
  static const completedAs = StringKey('android_import_completed_as', SettingKind.string, '', synced: false);

  /// Failed attempts so far, and the last error, for the retry screen and bug reports.
  static const attempts = IntKey('android_import_attempts', SettingKind.int, 0, synced: false);
  static const lastError = StringKey('android_import_last_error', SettingKind.string, '', synced: false);

  /// App launches since the import, for removing the old files later ([AndroidDataImporter.cleanUpOldFiles]).
  static const launchesSince = IntKey('android_import_launches_since', SettingKind.int, 0, synced: false);

  /// Where the copy of the native files was made before the import (`pre-flutter-migration/<time>`).
  static const backupPath = StringKey('android_import_backup_path', SettingKind.string, '', synced: false);

  /// Whether the old files were removed (the importer no longer removes them; kept for installs that did).
  static const oldFilesRemoved = BoolKey('android_import_old_files_removed', SettingKind.bool, false, synced: false);

  /// The catch-up for installs that imported before the source stores (book plugin storage, CloudStream repositories,
  /// the source-language default) were moved: the revision of [LegacySourcesImport] that has run on them.
  static const sourcesCatchUp = IntKey('android_import_sources_catch_up', SettingKind.int, 0, synced: false);

  /// Set when the background export of the old app's downloaded episodes has dealt with every one (converted, or named in
  /// an issue); until then it runs again at each start ([LegacyMediaDownloadExporter]).
  static const mediaDownloadsExported = BoolKey('android_import_media_downloads_exported', SettingKind.bool, false, synced: false);

  static const all = <SettingKey<Object>>[
    sourcesCatchUp,
    mediaDownloadsExported,
    completedAt,
    completedAs,
    attempts,
    lastError,
    launchesSince,
    oldFilesRemoved,
    backupPath,
  ];
}

/// The importer's steps, in order.
enum ImportStep {
  checking('Looking for your data'),
  copying('Copying the old databases'),
  readingLibrary('Reading your manga'),
  readingMedia('Reading your shows'),
  readingNovels('Reading your novels'),
  writing('Saving your library'),
  settings('Moving your settings'),
  accounts('Moving your accounts'),
  finishing('Finishing up'),
  done('Done');

  const ImportStep(this.title);
  final String title;
}

/// Where the importer is: a step and the overall fraction (0...1).
class ImportProgress {
  const ImportProgress(this.step, this.fraction, {this.detail});

  final ImportStep step;
  final double fraction;

  /// "120 of 450 titles", when the step counts.
  final String? detail;

  @override
  String toString() => 'ImportProgress(${step.name}, ${(fraction * 100).round()}%${detail == null ? '' : ', $detail'})';
}

typedef ImportProgressListener = void Function(ImportProgress progress);

/// How a run ended.
enum ImportStatus {
  /// The marker was already set: nothing ran.
  alreadyDone,

  /// No old data was found (a fresh install, or iOS/desktop): the marker is set.
  nothingToImport,

  /// Everything was imported and the marker is set.
  imported,

  /// Imported, but not everything ([ImportOutcome.issues] names what is missing). The marker is set: the user goes on
  /// with the app and fixes the list when they like. The old files stay.
  importedWithErrors,

  /// Nothing was changed: the app database and settings are as before, the old files untouched, the marker unset.
  /// The app offers a retry or a restore from backup.
  failed,
}

/// What a run did.
class ImportOutcome {
  ImportOutcome(
    this.status, {
    this.counts = const ImportCounts(),
    this.errors = const [],
    this.error,
    this.failedTitles = const [],
    this.warnings = const [],
    this.report,
  });

  final ImportStatus status;

  /// The old-versus-new counts of a run that got that far.
  final MigrationReport? report;
  final ImportCounts counts;

  /// Entries the restore could not write ("Title: reason"), for the log, and their titles.
  final List<String> errors;
  final List<String> failedTitles;

  /// Why the run failed as a whole (a damaged file, a full disk), when it did.
  final Object? error;

  /// Things that did not move and need the user (tracker logins to repeat, settings with no equivalent).
  final List<MigrationIssue> warnings;

  /// Everything the user should know, the titles first.
  List<MigrationIssue> get issues => [
    if (failedTitles.isNotEmpty)
      MigrationIssue(
        currentL10n().coreImportEntriesNotMoved(failedTitles.length),
        area: MigrationArea.titles,
        items: failedTitles,
        detail: errors.join('\n'),
      ),
    ...warnings,
  ];

  bool get succeeded =>
      status == ImportStatus.imported ||
      status == ImportStatus.importedWithErrors ||
      status == ImportStatus.nothingToImport ||
      status == ImportStatus.alreadyDone;

  @override
  String toString() => 'ImportOutcome($status, $counts, errors: ${errors.length}, error: $error)';
}

/// What was read from the old app.
class ImportCounts {
  const ImportCounts({
    this.manga = 0,
    this.chapters = 0,
    this.categories = 0,
    this.tracks = 0,
    this.media = 0,
    this.episodes = 0,
    this.novels = 0,
    this.novelChapters = 0,
    this.settings = 0,
    this.secrets = 0,
    this.libraryManga = 0,
    this.libraryMedia = 0,
    this.libraryNovels = 0,
  });

  final int manga;
  final int chapters;
  final int categories;
  final int tracks;
  final int media;
  final int episodes;
  final int novels;
  final int novelChapters;
  final int settings;
  final int secrets;

  /// The titles in the library; [manga], [media] and [novels] also count those only opened once.
  final int libraryManga, libraryMedia, libraryNovels;

  ImportCounts copyWith({int? settings, int? secrets}) => ImportCounts(
    libraryManga: libraryManga,
    libraryMedia: libraryMedia,
    libraryNovels: libraryNovels,
    manga: manga,
    chapters: chapters,
    categories: categories,
    tracks: tracks,
    media: media,
    episodes: episodes,
    novels: novels,
    novelChapters: novelChapters,
    settings: settings ?? this.settings,
    secrets: secrets ?? this.secrets,
  );

  @override
  String toString() =>
      'ImportCounts(manga: $manga, chapters: $chapters, categories: $categories, tracks: $tracks, media: $media, '
      'episodes: $episodes, novels: $novels, novelChapters: $novelChapters, settings: $settings, secrets: $secrets)';
}

/// The old database could not be read as the last native release left it.
class LegacyDatabaseException implements Exception {
  LegacyDatabaseException(this.message);

  final String message;

  @override
  String toString() => 'LegacyDatabaseException: $message';
}

/// No entry could be written, or the device ran out of space: everything was rolled back.
class PartialImportException implements Exception {
  PartialImportException(this.errors);

  final List<String> errors;

  @override
  String toString() => 'PartialImportException: ${errors.length} entries could not be imported (${errors.firstOrNull})';
}

/// Whether [error] is a full disk: SQLite's message, or the file system's (ENOSPC 28, EDQUOT 69 on iOS, 122 on Android).
bool isOutOfSpace(Object error) => switch (error) {
  FileSystemException(:final osError?) => const {28, 69, 122}.contains(osError.errorCode),
  PartialImportException(:final errors) => errors.any(isOutOfSpace),
  _ => '$error'.contains('disk is full') || '$error'.contains('No space left'),
};
