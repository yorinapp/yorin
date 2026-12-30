// Parity captures of the Settings area against `design-reference/ios/settings*.png`: the tab root and the pushed
// Appearance, Library, Backup and Modes pages (Settings › Reader belongs to the reader work).
import 'dart:io';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yorin/features/stremio/data/stremio_storage.dart' show stremioPreferencesProvider;
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/features/backup/automatic_backups.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/backup/backup_settings_screen.dart';
import 'package:yorin/features/settings/appearance_settings_screen.dart';
import 'package:yorin/features/settings/library_settings_screen.dart';
import 'package:yorin/features/settings/modes_settings_screen.dart';
import 'package:yorin/features/settings/settings_screen.dart';

import '../parity_harness.dart';

/// An empty in-memory database and a temp backup folder, as a fresh install has.
List<Override> _data(bool dark) {
  final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
  addTearDown(db.close);
  final backups = Directory.systemTemp.createTempSync('yorin_parity_backups');
  return [
    stremioPreferencesProvider.overrideWithValue(AsyncData(_prefs)),
    databaseProvider.overrideWithValue(db),
    localBackupFolderProvider.overrideWithValue(() async => backups),
    // The iOS reference's seed: 35 manga, nothing in the other modes.
    libraryModeCountsProvider.overrideWithValue(const {LibraryMode.manga: 35, LibraryMode.anime: 0, LibraryMode.moviesTV: 0}),
  ];
}

late SharedPreferences _prefs;

void main() {
  setUpAll(() async {
    await loadParityFonts();
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
  });

  parityCapture('settings', tab: ParityTab.settings, overridesFor: _data, (context) => const SettingsScreen());
  parityCapture('settings-appearance', tab: ParityTab.settings, pushed: true, overridesFor: _data, (context) => const AppearanceSettingsScreen());
  parityCapture('settings-library', tab: ParityTab.settings, pushed: true, overridesFor: _data, (context) => const LibrarySettingsScreen());
  parityCapture('settings-backup', tab: ParityTab.settings, pushed: true, overridesFor: _data, (context) => const BackupSettingsScreen());
  parityCapture('settings-modes', tab: ParityTab.settings, pushed: true, overridesFor: _data, (context) => const ModesSettingsScreen());
}
