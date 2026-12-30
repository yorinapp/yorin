/// The counts the Settings root shows after Download manager and Video downloads (iOS `SettingsView`:
/// `app.downloads.queue.count` and `MediaDownloadCenter.shared.active.count`).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/downloads/download_providers.dart';
import '../../data/downloads/media_download_models.dart';

/// Chapters in the download queue.
final settingsDownloadQueueCountProvider = Provider<int>(
  (ref) => ref.watch(chapterDownloadQueueProvider).value?.queue.length ?? 0,
);

/// Video downloads that are not finished yet (as the Video downloads page's active list).
final settingsVideoDownloadCountProvider = Provider<int>((ref) {
  final items = ref.watch(mediaDownloadItemsProvider).value ?? const <MediaDownloadItem>[];
  return items.where((i) => i.phase != MediaDownloadPhase.downloaded).length;
});
