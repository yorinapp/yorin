import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/account/account_api.dart';
import '../../data/account/account_models.dart';
import '../../data/account/account_session.dart';
import '../../data/account/cloud_database.dart';
import '../../data/account/plugins/secure_token_store.dart';
import '../../data/db/providers.dart';
import '../settings/settings_providers.dart' show appInfoProvider;
import 'account_state.dart';

/// The `yorin` project, from the build's dart-defines (`YORIN_ACCOUNT_URL`, `YORIN_ACCOUNT_KEY`); null while they
/// are empty, and the account screens then say accounts aren't set up in this build.
final accountConfigProvider = Provider<AccountConfig?>((ref) => AccountConfig.fromEnvironment());

/// Where the session is kept: secure storage. Tests override it with a [MemoryTokenStore].
/// The bundle id finds the native app's Keychain item, read once after the Flutter app replaces it.
final accountTokenStoreProvider = Provider<TokenStore>(
  (ref) => SecureTokenStore(bundleId: ref.watch(appInfoProvider).bundleId),
);

/// The account backend; null without a configured project.
final accountApiProvider = Provider<AccountApi?>((ref) {
  final config = ref.watch(accountConfigProvider);
  if (config == null) return null;
  return AccountApi(config: config, store: ref.watch(accountTokenStoreProvider));
});

/// This device's side of account sync, on the app database.
final cloudDatabaseProvider = Provider<CloudDatabase>((ref) => CloudDatabase(ref.watch(databaseProvider)));

/// The app version this build reports (`--dart-define=YORIN_APP_VERSION=…`); the integrator can override this
/// provider with `package_info_plus`'s version.
final accountAppVersionProvider = Provider<String>(
  (ref) => const String.fromEnvironment('YORIN_APP_VERSION', defaultValue: '0'),
);

/// The system's name for this device. Hostnames are a fair default on desktop; the integrator can override this
/// provider with `device_info_plus` (the iPhone's or the Android device's name).
final systemDeviceNameProvider = Provider<String>((ref) {
  try {
    final host = Platform.localHostname;
    if (host.isNotEmpty && host != 'localhost') return host.replaceAll('.local', '');
  } catch (_) {}
  return switch (defaultTargetPlatform) {
    TargetPlatform.iOS => 'iPhone',
    TargetPlatform.android => 'Android device',
    TargetPlatform.macOS => 'Mac',
    TargetPlatform.windows => 'Windows PC',
    _ => 'Computer',
  };
});

/// Whether this build runs as the Android TV shell (overridden by the TV entry point).
final accountIsTvProvider = Provider<bool>((ref) => false);

/// The `platform` this install reports.
final accountPlatformProvider = Provider<AccountPlatform>((ref) {
  if (ref.watch(accountIsTvProvider)) return AccountPlatform.tv;
  return switch (defaultTargetPlatform) {
    TargetPlatform.iOS => AccountPlatform.ios,
    TargetPlatform.android => AccountPlatform.android,
    _ => AccountPlatform.desktop,
  };
});

/// What this install tells the account about itself.
final accountDeviceInfoProvider = Provider<AccountDeviceInfo>((ref) => AccountDeviceInfo(
  name: ref.watch(systemDeviceNameProvider),
  platform: ref.watch(accountPlatformProvider),
  appVersion: ref.watch(accountAppVersionProvider),
));
