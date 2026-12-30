/// The app-start hook for the one-time Android importer, and the provider the UI reads its outcome from.
///
/// Bootstrap calls [runAndroidImportIfNeeded] on Android after the settings store opened and **before**
/// `openAppDatabase()`, so the imported file is swapped in before anything opens it. On other platforms it returns
/// null at once.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../features/servers/server_store.dart' show SecureServerSecretStore, SharedServerPrefs;
import '../account/plugins/secure_token_store.dart';
import '../db/migration_assets.dart';
import '../settings/settings_store.dart';
import '../tracking/tracker_credentials.dart';
import '../translation/translation_secrets.dart';
import 'android_importer.dart';
import 'import_models.dart';
import 'legacy_android_stores.dart';
import 'legacy_file_stores.dart';
import 'legacy_small_stores.dart';
import 'legacy_secrets.dart';
import 'legacy_servers.dart';
import 'legacy_sources.dart';
import 'legacy_tracker_accounts.dart';
import 'legacy_translation.dart';
import 'migration_issue.dart';

/// Builds the importer with the app's real stores.
Future<AndroidDataImporter> createAndroidImporter({
  required SettingsStore settings,
  ImportProgressListener? onProgress,
  List<LegacyImportExtension> extensions = const [],
}) async {
  final support = await getApplicationSupportDirectory();
  await Directory(support.path).create(recursive: true);
  final serverPrefs = await SharedServerPrefs.open();
  return AndroidDataImporter(
    paths: AndroidImportPaths.fromSupportDirectory(support.path),
    migrations: await loadMigrationsFromAssets(),
    settings: settings,
    secrets: LegacySecretsImporter(
      decryptor: const MethodChannelSecretDecryptor(),
      tokens: SecureTokenStore(),
      credentials: SecureCredentialStore(),
      settings: settings,
    ),
    // Keystore secrets in their own files, source settings and installed media sources, before the build's own.
    extensions: [
      LegacyAndroidStoresImport(
        decryptor: const MethodChannelSecretDecryptor(),
        secrets: const FlutterSecureKeyValueStore(),
      ),
      // The server lists (Jellyfin, shares, Suwayomi, Yorin server, OPDS) with their passwords and tokens.
      LegacyServersImport(decryptor: const MethodChannelSecretDecryptor(), prefs: serverPrefs, secrets: SecureServerSecretStore()),
      // Installed book plugins' storage and the CloudStream repositories (the plugins and repositories themselves are read in place).
      LegacySourcesImport(prefs: serverPrefs, settings: settings),
      // Translation settings, AI keys and models, the reader's bar.
      _translationImport(settings),
      // Hardcover, Novel Updates, NovelList, Trakt and Simkl logins.
      LegacyTrackerAccountsImport(
        decryptor: const MethodChannelSecretDecryptor(),
        credentials: SecureCredentialStore(),
        prefs: serverPrefs,
      ),
      // Custom covers, the reader's font, plugin repositories and the remembered anime seasons.
      LegacyFileStoresImport(settings: settings, externalFilesDir: await _externalFilesDir()),
      // The Stremio account's details and the chapter download queue (named, it cannot be carried).
      LegacySmallStoresImport(stremio: await SharedStremioAccountPrefs.open()),
      ...extensions,
    ],
    onProgress: onProgress,
  );
}

/// Runs the import when it hasn't run on this install; afterwards counts launches (the old files are never removed). Returns the outcome of a run, or null when nothing ran (not Android, already done).
Future<ImportOutcome?> runAndroidImportIfNeeded({
  required SettingsStore settings,
  ImportProgressListener? onProgress,
  List<LegacyImportExtension> extensions = const [],
}) async {
  if (!Platform.isAndroid) return null;
  final importer = await createAndroidImporter(settings: settings, onProgress: onProgress, extensions: extensions);
  if (importer.isDone) {
    await importer.noteLaunch();
    await _catchUpSources(settings, importer);
    return null;
  }
  return importer.run();
}

/// `getExternalFilesDir(null)`, where the old app kept its custom covers; null without one.
Future<String?> _externalFilesDir() async {
  try {
    return (await getExternalStorageDirectory())?.path;
  } on Object {
    return null;
  }
}

LegacyTranslationImport _translationImport(SettingsStore settings) => LegacyTranslationImport(
  decryptor: const MethodChannelSecretDecryptor(),
  settings: settings,
  keys: SecureTranslationKeyStore(),
);

/// An install that imported before [LegacySourcesImport] (or [LegacyTranslationImport], [LegacyFileStoresImport],
/// [LegacySmallStoresImport]) existed gets its steps once now: the old files are never removed, so the book plugins'
/// storage, the CloudStream repositories, the language default, the custom covers and the rest are still there.
/// What they could not move is added to the saved list of what did not come across. Failures are left for the next launch.
Future<void> _catchUpSources(SettingsStore settings, AndroidDataImporter importer) async {
  const revision = 3;
  if (settings.get(AndroidImportKeys.sourcesCatchUp) >= revision || settings.get(AndroidImportKeys.oldFilesRemoved)) return;
  try {
    final support = await getApplicationSupportDirectory();
    final paths = AndroidImportPaths.fromSupportDirectory(support.path);
    await LegacySourcesImport(prefs: await SharedServerPrefs.open(), settings: settings).apply(paths);
    await _translationImport(settings).apply(paths); // since revision 2
    // Since revision 3.
    await importer.catchUpTitleSettings();
    final issues = [
      ...await LegacyFileStoresImport(settings: settings, externalFilesDir: await _externalFilesDir()).apply(paths),
      ...await LegacySmallStoresImport(stremio: await SharedStremioAccountPrefs.open()).apply(paths),
    ];
    if (issues.isNotEmpty) {
      await saveMigrationIssues(settings, [...loadMigrationIssues(settings), ...issues]);
    }
    await settings.set(AndroidImportKeys.sourcesCatchUp, revision);
  } on Object {
    // Tried again at the next launch.
  }
}

/// The outcome of this launch's import (null when none ran), for the "Welcome to the new Yorin" notice, the
/// warnings (tracker logins to repeat) and, on failure, the retry / import anyway / restore from backup screen.
/// Bootstrap overrides it with the value [runAndroidImportIfNeeded] returned.
final androidImportOutcomeProvider = NotifierProvider<AndroidImportOutcomeNotifier, ImportOutcome?>(
  AndroidImportOutcomeNotifier.new,
);

class AndroidImportOutcomeNotifier extends Notifier<ImportOutcome?> {
  AndroidImportOutcomeNotifier([this._initial]);

  final ImportOutcome? _initial;

  @override
  ImportOutcome? build() => _initial;

  void set(ImportOutcome? outcome) => state = outcome;

  /// Clears the notice once the user dismissed it.
  void dismiss() => state = null;
}
