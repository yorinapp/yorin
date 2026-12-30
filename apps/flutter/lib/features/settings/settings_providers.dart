/// Providers shared by the settings pages: string and double settings that follow the store (bool and int ones
/// are `boolSettingProvider`, `intSettingProvider`, `stringsSettingProvider`), and the app's identity.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../browse/browse_prefs.dart';

final stringSettingProvider = NotifierProvider.family<SettingNotifier<String>, String, StringKey>(
  SettingNotifier<String>.new,
);

final doubleSettingProvider = NotifierProvider.family<SettingNotifier<double>, double, DoubleKey>(
  SettingNotifier<double>.new,
);

/// What the About page and the updater need to know about this build.
class AppInfo {
  const AppInfo({
    this.name = 'Yorin',
    this.brandName = 'Yorin',
    this.tagline = 'Your nights, in one ring.',
    this.pronunciation = '夜輪 · YOH-rin',
    this.version = '0',
    this.build = 0,
    this.bundleId = 'app.yorin',
    this.updateRepo = 'yorinapp/yorin',
    this.social = false,
    this.nightlyLabel,
    this.isNightly = false,
  });

  /// The display name: "Yorin", or "Yorin Friends" in the social build.
  final String name;
  final String brandName;
  final String tagline;
  final String pronunciation;

  /// The marketing version, "0.21.3".
  final String version;

  /// The build number releases are compared on.
  final int build;
  final String bundleId;

  /// `OWNER/REPO` the updater lists releases of; empty turns the check off.
  final String updateRepo;

  /// The Friends build (`app.yorin.friends` on Android, `app.yorin.ios.friends` on iOS).
  final bool social;

  /// Yorin Nightly's full version, "0.23.0-nightly.20261209" (`YORIN_NIGHTLY_LABEL`, iOS `Brand.nightlyLabel`);
  /// null outside a Nightly build or when the build gives none.
  final String? nightlyLabel;

  /// Yorin Nightly (`--dart-define=YORIN_NIGHTLY=true`, iOS `Brand.isNightly`).
  final bool isNightly;

  static const definedNightly = bool.fromEnvironment('YORIN_NIGHTLY');

  /// The label from the build's defines, in a Nightly build only.
  static String? get definedNightlyLabel {
    const label = String.fromEnvironment('YORIN_NIGHTLY_LABEL');
    return definedNightly && label.trim().isNotEmpty ? label.trim() : null;
  }

  /// The Discord invite About's "Report a nightly bug" opens (iOS `Brand.nightlyBugReport`).
  static final nightlyBugReport = Uri.parse('https://discord.gg/T8rUAeHfu2');

  /// "0.21.3 (51)".
  String get versionWithBuild => build > 0 ? '$version ($build)' : version;
}

/// This build's identity. The defaults read `--dart-define=YORIN_APP_VERSION`, `YORIN_APP_BUILD`,
/// `YORIN_BUNDLE_ID`, `YORIN_UPDATE_REPO` and `YORIN_SOCIAL`; the integrator overrides this provider with
/// `package_info_plus` (`PackageInfo.fromPlatform()`) for the real values.
final appInfoProvider = Provider<AppInfo>((ref) {
  const social = bool.fromEnvironment('YORIN_SOCIAL');
  return AppInfo(
    name: social ? 'Yorin Friends' : 'Yorin',
    version: const String.fromEnvironment('YORIN_APP_VERSION', defaultValue: '0'),
    build: const int.fromEnvironment('YORIN_APP_BUILD'),
    bundleId: const String.fromEnvironment('YORIN_BUNDLE_ID', defaultValue: 'app.yorin'),
    updateRepo: const String.fromEnvironment('YORIN_UPDATE_REPO', defaultValue: 'yorinapp/yorin'),
    social: social,
    nightlyLabel: AppInfo.definedNightlyLabel,
    isNightly: AppInfo.definedNightly,
  );
});
