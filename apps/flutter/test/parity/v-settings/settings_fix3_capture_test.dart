// Parity captures of the third Settings fix pass against design-reference/ios-sim/set-*: About (no launch check, the
// automatic check's clock.arrow.circlepath on iOS 26 teal), Statistics (the In library tile's books.vertical.fill)
// and the Video downloads options menu (gearshape and a disabled trash item). Writes `v-set-*-light|dark.png` to
// design-reference/flutter-ios/.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/repositories/stats_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/downloads/downloaded_library.dart' show DownloadedManga;
import 'package:yorin/features/backup/automatic_backups.dart';
import 'package:yorin/features/downloads/downloads_model.dart';
import 'package:yorin/features/downloads/media_downloads_screen.dart';
import 'package:yorin/features/habits/reading_insights.dart';
import 'package:yorin/features/habits/stats_screen.dart';
import 'package:yorin/features/settings/about_screen.dart';
import 'package:yorin/features/settings/settings_providers.dart';
import 'package:yorin/features/stremio/data/stremio_storage.dart' show stremioPreferencesProvider;

import '../parity_harness.dart';

late SharedPreferences _prefs;

List<Override> _data(bool dark) {
  final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
  addTearDown(db.close);
  final backups = Directory.systemTemp.createTempSync('yorin_parity_backups');
  return [
    stremioPreferencesProvider.overrideWithValue(AsyncData(_prefs)),
    databaseProvider.overrideWithValue(db),
    localBackupFolderProvider.overrideWithValue(() async => backups),
    downloadedLibraryProvider.overrideWith((ref) async => const <DownloadedManga>[]),
    // The simulator's build.
    appInfoProvider.overrideWithValue(const AppInfo(
      name: 'Yorin',
      version: '0.22.20',
      build: 82,
      bundleId: 'app.yorin.ios',
      updateRepo: 'yorinapp/yorin',
      social: false,
    )),
    // The native simulator's library: 35 series, 5 of 16 chapters read.
    statsDataProvider.overrideWithValue(StatsData(
      summary: LibraryStatsSummary(series: 35, chapters: 16, read: 5, unread: 11, inProgressSeries: 5, notStartedSeries: 30),
      stats: const LibraryStats(),
      insights: ReadingInsights(),
    )),
    downloadedSizeProvider.overrideWith((ref) async => 0),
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

  _capture('v-set-about', () => const AboutScreen());
  _capture('v-set-statistics-data', () => const StatsScreen());
  _capture(
    'v-set-video-downloads-menu',
    () => const MediaDownloadsScreen(),
    prepare: (tester) async {
      await tester.tap(find.bySemanticsLabel('Download options'));
    },
  );
}
