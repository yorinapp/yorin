// Parity captures of the Settings pages fixed against the native app side by side (design-reference/ios-sim/set-*):
// Sources (the on-device runtime switch stored on), Modes, Download manager, Reading habits, General, Tracking,
// Browse, Downloads, Send to TV and Statistics. Writes `v-set-*-light|dark.png` to design-reference/flutter-ios/.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData, ProviderScope;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/downloads/downloaded_library.dart' show DownloadedManga;
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/features/backup/automatic_backups.dart';
import 'package:yorin/features/downloads/download_settings_screen.dart';
import 'package:yorin/features/downloads/downloads_model.dart';
import 'package:yorin/features/downloads/downloads_screen.dart';
import 'package:yorin/features/habits/reading_habits_settings.dart';
import 'package:yorin/features/habits/stats_screen.dart';
import 'package:yorin/features/servers/tv_transfer_screen.dart';
import 'package:yorin/features/settings/browse_settings_screen.dart';
import 'package:yorin/features/settings/general_settings_screen.dart';
import 'package:yorin/features/settings/modes_settings_screen.dart';
import 'package:yorin/features/settings/settings_keys.dart';
import 'package:yorin/features/sources/sources_settings_screen.dart';
import 'package:yorin/features/stremio/data/stremio_storage.dart' show stremioPreferencesProvider;
import 'package:yorin/features/tracking/tracking_settings_screen.dart';

import '../parity_harness.dart';

late SharedPreferences _prefs;

/// An empty in-memory database, as a fresh install has.
List<Override> _data(bool dark) {
  final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
  addTearDown(db.close);
  final backups = Directory.systemTemp.createTempSync('yorin_parity_backups');
  return [
    stremioPreferencesProvider.overrideWithValue(AsyncData(_prefs)),
    databaseProvider.overrideWithValue(db),
    localBackupFolderProvider.overrideWithValue(() async => backups),
    // Nothing downloaded, answered at once (the real scan reads the downloads folder).
    downloadedLibraryProvider.overrideWith((ref) async => const <DownloadedManga>[]),
  ];
}

void _capture(String name, Widget Function() page, {Future<void> Function(WidgetTester tester)? prepare}) =>
    parityCapture(name, tab: ParityTab.settings, pushed: true, overridesFor: _data, (context) => page(), prepare: prepare);

void main() {
  setUpAll(() async {
    await loadParityFonts();
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
  });

  _capture(
    'v-set-sources',
    () => const SourcesSettingsScreen(),
    // The native simulator had the beta switch on from an earlier run.
    prepare: (tester) async {
      final container = ProviderScope.containerOf(tester.element(find.byType(SourcesSettingsScreen)));
      await container.read(boolSettingProvider(AppSettingKeys.localExtensionsEnabled).notifier).set(true);
    },
  );
  _capture('v-set-modes', () => const ModesSettingsScreen());
  _capture('v-set-download-manager', () => const DownloadsScreen());
  _capture('v-set-reading-habits', () => const ReadingHabitsSettingsScreen());
  _capture('v-set-general', () => const GeneralSettingsScreen());
  _capture('v-set-tracking', () => const TrackingSettingsScreen());
  _capture('v-set-browse', () => const BrowseSettingsScreen());
  _capture('v-set-downloads', () => const DownloadSettingsScreen());
  _capture('v-set-send-to-tv', () => const SendToTvScreen());
  _capture('v-set-statistics', () => const StatsScreen());
}
