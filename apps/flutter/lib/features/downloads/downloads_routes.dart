/// Routes of the downloads package. Wiring: add [downloadsRoutes] to the router (above the tabs) and point the
/// Library's `LibraryHooks.openDownloads` at `context.push(DownloadRoutes.manager)`.
library;

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'download_settings_screen.dart';
import 'downloads_screen.dart';
import 'media_downloads_screen.dart';
import 'media_storage_settings_screen.dart';

abstract final class DownloadRoutes {
  /// The chapter download manager.
  static const manager = '/downloads';

  /// Video downloads.
  static const media = '/downloads/video';

  /// Settings, Downloads.
  static const settings = '/downloads/settings';

  /// Settings, Watching, Downloads and storage.
  static const mediaSettings = '/downloads/video/settings';
}

List<GoRoute> downloadsRoutes(GlobalKey<NavigatorState> rootKey) => [
  GoRoute(path: DownloadRoutes.manager, parentNavigatorKey: rootKey, builder: (context, state) => const DownloadsScreen()),
  GoRoute(path: DownloadRoutes.media, parentNavigatorKey: rootKey, builder: (context, state) => const MediaDownloadsScreen()),
  GoRoute(path: DownloadRoutes.settings, parentNavigatorKey: rootKey, builder: (context, state) => const DownloadSettingsScreen()),
  GoRoute(path: DownloadRoutes.mediaSettings, parentNavigatorKey: rootKey, builder: (context, state) => const MediaStorageSettingsScreen()),
];
