/// Settings > Advanced's Android-only actions (native `SettingsAdvancedScreen`): clear cookies, clear WebView data,
/// reindex downloads and reset the per-series reader settings. Each is a provider so a test can stand in for the
/// device.
library;

import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/downloads/download_providers.dart';
import '../../sources/runtime/runtime_providers.dart' show cookieStoreProvider;
import '../downloads/downloads_model.dart' show downloadedLibraryProvider;

/// The Android side of the actions (`yorin/platform` in `MainActivity.kt`).
class AndroidActions {
  const AndroidActions([this._channel = const MethodChannel('yorin/platform')]);
  final MethodChannel _channel;

  /// Native "Clear WebView data": the WebView's cache, form data, history, SSL choices and storage, and its
  /// `app_webview` folder. False when it failed.
  Future<bool> clearWebViewData() async {
    try {
      return await _channel.invokeMethod<bool>('clearWebViewData') ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// The WebView's own cookies, which the sources' jar shares (native's one jar holds both).
  Future<void> clearWebViewCookies() async {
    try {
      await _channel.invokeMethod<void>('clearWebViewCookies');
    } on PlatformException {
      // The sources' jar is already empty; nothing else to report.
    }
  }

  /// Whether the app may install other apps (extensions): `PackageManager.canRequestPackageInstalls`.
  Future<bool> canInstallPackages() async {
    try {
      return await _channel.invokeMethod<bool>('canRequestPackageInstalls') ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// The system page where the user allows this app to install apps (`ACTION_MANAGE_UNKNOWN_APP_SOURCES`).
  Future<bool> openInstallSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openInstallSettings') ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Whether battery optimisation already leaves this app alone.
  Future<bool> ignoringBatteryOptimizations() async {
    try {
      return await _channel.invokeMethod<bool>('ignoringBatteryOptimizations') ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// The system's prompt to leave this app out of battery optimisation.
  Future<bool> requestIgnoreBatteryOptimizations() async {
    try {
      return await _channel.invokeMethod<bool>('requestIgnoreBatteryOptimizations') ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Native "Manage notifications": the system's notification settings of this app. False when none opens.
  Future<bool> openNotificationSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openNotificationSettings') ?? false;
    } on PlatformException {
      return false;
    }
  }
}

final androidActionsProvider = Provider<AndroidActions>((ref) => const AndroidActions());

/// Native "Clear cookies": every cookie of the sources' jar, the WebView's included.
final clearCookiesProvider = Provider<Future<void> Function()>((ref) => () async {
      (await ref.read(cookieStoreProvider.future)).removeAll();
      await ref.read(androidActionsProvider).clearWebViewCookies();
    });

/// Native "Reindex downloads" (`DownloadCache.invalidateCache`): looks at the disk again for every library series and
/// refreshes the Downloads screen. Returns how many series it looked at.
final reindexDownloadsProvider = Provider<Future<int> Function()>((ref) => () async {
      final manager = ref.read(chapterDownloadManagerProvider);
      final chapters = ref.read(chapterRepositoryProvider);
      final series = ref.read(mangaRepositoryProvider).favorites();
      for (final manga in series) {
        final id = manga.id;
        if (id == null) continue;
        await manager.scan(chapters.chaptersOf(id), manga, downloadSourceName(ref, manga.source));
      }
      ref.invalidate(downloadedLibraryProvider);
      return series.length;
    });

/// Native "Reset per-series reader settings" (`ResetViewerFlags`): every series follows the app's reader settings
/// again. False when the database refused.
final resetViewerFlagsProvider = Provider<Future<bool> Function()>((ref) => () async {
      try {
        ref.read(mangaRepositoryProvider).resetViewerFlags();
        return true;
      } on Object {
        return false;
      }
    });
