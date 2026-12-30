import 'dart:async' show unawaited;
import 'package:flutter/foundation.dart';
import 'services/plugins/webview_hidden_challenge.dart' show readPlatformWebViewUserAgent;
import '../sources/runtime/platform_user_agent.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart' show pdfrxFlutterInitialize;

import '../data/db/open_app_database.dart';
import '../data/db/providers.dart' show databaseProvider;
import '../data/importer/android_import_bootstrap.dart';
import '../data/importer/android_importer.dart' show LegacyImportExtension;
import '../data/importer/migration_issue.dart';
import '../l10n/l10n.dart';
import '../data/importer/import_models.dart';
import '../data/importer/ios_import_bootstrap.dart' show WelcomeCounts, iosWelcomeCounts, runIosImportIfNeeded, verifyIosMigration;
import '../data/importer/ios_importer.dart' show IosImportOutcome;
import '../data/db/migration_assets.dart' show loadMigrationsFromAssets;
import '../data/db/yorin_database.dart' show NewerSchemaException, YorinDatabase;
import '../data/settings/settings_providers.dart';
import '../design/adaptive_layout.dart';
import '../sources/runtime/network_options.dart';
import '../data/settings/settings_store.dart';
import '../design/haptics.dart';
import '../features/servers/servers.dart' show serverOverrides;
import '../features/settings/settings_keys.dart' show AppSettingKeys;
import '../features/settings/settings_providers.dart' show AppInfo, appInfoProvider;
import '../player/stream_headers.dart' show StreamUserAgent;
import '../features/onboarding/welcome_new_yorin.dart' show WelcomeSummary, WelcomeSummaryNotifier, welcomeSummaryProvider;
import 'android_import_notice.dart' show androidImportExtensionsProvider;
import 'app_services.dart';
import 'shell_tabs.dart' show startupErrorProvider;
import 'debug_seeds.dart';
import 'migration_dump.dart' show writeMigrationDumpIfRequested;
import 'feature_overrides.dart';
import 'services/plugins/device_plugins.dart' show systemDeviceName;
import 'tv/is_television.dart';

/// What start-up found, for screens that must replace the app (a database from a newer Yorin).
class BootstrapResult {
  const BootstrapResult(this.overrides, {this.newerSchema});
  final List<Override> overrides;
  final NewerSchemaException? newerSchema;
}

/// Start-up work before the first frame: player engine, PDF engine, database migrations, settings, TV detection, the
/// saved servers and this install's identity. [background] is a background wake-up (no player or PDF engine).
///
/// [importExtensions] are the build's extra steps of the one-time Android import (the Friends build passes the Friends
/// session's); the plain build passes none.
///
/// [settingsStore] and [database] replace the stored settings and the library database (the perf benchmark in
/// `integration_test/perf_scroll_test.dart` runs on a seeded in-memory library); with them no import or seed runs.
Future<BootstrapResult> bootstrap({
  bool background = false,
  List<LegacyImportExtension> importExtensions = const [],
  @visibleForTesting SettingsStore? settingsStore,
  @visibleForTesting YorinDatabase? database,
}) async {
  if (!background) {
    MediaKit.ensureInitialized();
    try {
      await pdfrxFlutterInitialize();
    } catch (error) {
      debugPrint('PDF engine unavailable: $error');
    }
  }
  final overrides = <Override>[];

  final settings = settingsStore ?? await SettingsStore.open();
  // The one-time import of the native iOS app's settings, accounts and folders (the in-place update over apps/ios),
  // before anything reads a setting or syncs. Not from a background wake-up: the dispatcher waits for it.
  IosImportOutcome? iosImported;
  MigrationIssue? iosImportFailed;
  if (!background && settingsStore == null && database == null) {
    try {
      final imported = iosImported = await runIosImportIfNeeded();
      if (imported != null) debugPrint('ios import: $imported ${imported.warnings.join('; ')}');
    } catch (error) {
      debugPrint('ios import failed: $error');
      // Nothing was changed; the next launch tries again.
      iosImportFailed = MigrationIssue(
        isOutOfSpace(error) ? currentL10n().coreImportNoSpace : currentL10n().coreImportCouldNotRead('$error'),
        area: MigrationArea.settings,
        detail: '$error',
      );
    }
  }
  overrides.add(settingsStoreProvider.overrideWithValue(AsyncData(settings)));
  // Settings › General › Haptics, for every haptic of the app (`HapticsSettings`).
  Haptics.enabled = settings.get(AppSettingKeys.haptics);
  settings.changes.where((name) => name == AppSettingKeys.haptics.name).listen((_) {
    Haptics.enabled = settings.get(AppSettingKeys.haptics);
  });

  // Android's Advanced > Network options (DoH, user agent, logging, redaction) for every source request.
  void loadNetworkOptions() {
    NetworkOptions.dohProvider = settings.get(AppSettingKeys.dohProvider);
    NetworkOptions.userAgent = settings.get(AppSettingKeys.defaultUserAgent);
    NetworkOptions.verbose = settings.get(AppSettingKeys.verboseLogging);
    NetworkOptions.redact = settings.get(AppSettingKeys.redactHeaders);
  }

  AdaptiveLayout.androidTabletMode = settings.get(AppSettingKeys.tabletUiMode);
  settings.changes.where((name) => name == AppSettingKeys.tabletUiMode.name).listen((_) {
    AdaptiveLayout.androidTabletMode = settings.get(AppSettingKeys.tabletUiMode);
  });
  loadNetworkOptions();
  settings.changes.where(const {'doh_provider', 'default_user_agent', 'verbose_logging', 'redact_sensitive_headers'}.contains).listen((_) => loadNetworkOptions());

  // The one-time import from the native Android app, before anything opens `tachiyomi.sqlite` (it swaps the imported
  // file in). Not from a background wake-up: the first foreground launch runs it, with the notice after.
  overrides.add(androidImportExtensionsProvider.overrideWithValue(importExtensions));
  if (!background && database == null) {
    ImportOutcome? imported;
    try {
      imported = await runAndroidImportIfNeeded(settings: settings, extensions: importExtensions);
    } catch (error) {
      debugPrint('android import failed: $error');
      imported = ImportOutcome(ImportStatus.failed, error: error);
    }
    if (imported != null) {
      final outcome = imported;
      overrides.add(androidImportOutcomeProvider.overrideWith(() => AndroidImportOutcomeNotifier(outcome)));
    }
  }

  NewerSchemaException? newer;
  try {
    final db = database ?? await openAppDatabase();
    overrides.add(databaseProvider.overrideWithValue(db));
    if (database == null && !background) {
      try {
        final support = await getApplicationSupportDirectory();
        final counts = iosWelcomeCounts(iosImported, db.raw, support.path);
        final issues = [?iosImportFailed, ...await verifyIosMigration(db.raw), ...?counts?.warnings];
        if (counts != null || issues.isNotEmpty) {
          await saveMigrationIssues(settings, issues);
          final summary = _iosWelcome(counts, issues);
          overrides.add(welcomeSummaryProvider.overrideWith(() => WelcomeSummaryNotifier(summary)));
        }
      } catch (error) {
        debugPrint('ios migration check failed: $error');
      }
    }
    if (database == null) await runDebugSeeds(settings, db);
    // `YORIN_DEBUG_SEED=welcome` (debug and profile) or `YORIN_PREVIEW_WELCOME=true` (any build, for a test phone): the
    // welcome page with sample numbers, to look at it without an import.
    if (debugWelcomePreview || const bool.fromEnvironment('YORIN_PREVIEW_WELCOME')) overrides.add(welcomeSummaryProvider.overrideWith(() => WelcomeSummaryNotifier(_previewWelcome)));
    if (database == null && !background) await writeMigrationDumpIfRequested(db);
  } on NewerSchemaException catch (error) {
    newer = error;
    debugPrint('database is from a newer Yorin: $error');
  } catch (error) {
    // iOS `AppModel.live`: an empty in-memory library so nothing on disk is overwritten, and the shell's banner.
    debugPrint('library database could not be opened: $error');
    final db = YorinDatabase.openInMemory(await loadMigrationsFromAssets());
    overrides.add(databaseProvider.overrideWithValue(db));
    overrides.add(startupErrorProvider.overrideWithValue('$error'));
  }

  final tv = await detectTelevision();
  // A ready value, so the first frame already knows (the launch animation is off on TV).
  overrides.add(isTelevisionProvider.overrideWithValue(AsyncData(tv)));
  overrides.addAll(appServiceOverrides(television: tv));
  // Sources send the platform WebView's own User-Agent (Chrome on Android, Safari on iPhone), so a clearance the
  // WebView earned stays valid for the app's requests; until it answers, a per-platform default stands in.
  unawaited(readPlatformWebViewUserAgent().then(PlatformUserAgent.resolve));
  overrides.addAll(await serverOverrides());

  final identity = await _identity();
  final appInfo = _appInfo(identity);
  StreamUserAgent.version = appInfo.version;
  overrides.add(appInfoProvider.overrideWithValue(appInfo));
  overrides.addAll(featureOverrides(television: tv, identity: identity));

  return BootstrapResult(overrides, newerSchema: newer);
}

WelcomeSummary _iosWelcome(WelcomeCounts? c, List<MigrationIssue> issues) => WelcomeSummary(
  ios: true,
  manga: c?.manga ?? 0,
  media: c?.media ?? 0,
  novels: c?.novels ?? 0,
  categories: c?.categories ?? 0,
  trackerLinks: c?.trackerLinks ?? 0,
  extensions: c?.extensions ?? 0,
  downloads: c?.downloads ?? 0,
  settings: c?.settings ?? 0,
  issues: issues,
  backupMade: c?.backupMade ?? false,
);

const _previewWelcome = WelcomeSummary(
  manga: 128,
  media: 42,
  novels: 9,
  categories: 6,
  trackerLinks: 87,
  extensions: 14,
  downloads: 311,
  settings: 64,
  issues: [
    MigrationIssue(
      '2 titles could not be moved. Search for them and add them again.',
      area: MigrationArea.titles,
      items: ['The Paper Lighthouse', 'Night Market Days'],
    ),
    MigrationIssue('Sign in to MyAnimeList again in Settings › Tracking.', area: MigrationArea.trackers),
  ],
  backupMade: true,
);

Future<DeviceIdentity> _identity() async {
  PackageInfo? package;
  try {
    package = await PackageInfo.fromPlatform();
  } catch (_) {}
  String? device;
  try {
    device = await systemDeviceName();
  } catch (_) {}
  return DeviceIdentity(
    version: package?.version.isEmpty ?? true ? null : package!.version,
    build: int.tryParse(package?.buildNumber ?? ''),
    bundleId: package?.packageName.isEmpty ?? true ? null : package!.packageName,
    deviceName: device == null || device.isEmpty ? null : device,
  );
}

/// The real version, build and bundle id; the `--dart-define` values stay the fallback (`appInfoProvider`).
AppInfo _appInfo(DeviceIdentity identity) {
  const social = bool.fromEnvironment('YORIN_SOCIAL');
  return AppInfo(
    name: social ? 'Yorin Friends' : 'Yorin',
    version: identity.version ?? const String.fromEnvironment('YORIN_APP_VERSION', defaultValue: '0'),
    build: identity.build ?? const int.fromEnvironment('YORIN_APP_BUILD'),
    bundleId: identity.bundleId ?? const String.fromEnvironment('YORIN_BUNDLE_ID', defaultValue: 'app.yorin'),
    updateRepo: const String.fromEnvironment('YORIN_UPDATE_REPO', defaultValue: 'yorinapp/yorin'),
    social: social,
    nightlyLabel: AppInfo.definedNightlyLabel,
    isNightly: AppInfo.definedNightly,
  );
}
