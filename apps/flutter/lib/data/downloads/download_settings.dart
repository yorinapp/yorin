/// The download settings, with the keys and defaults of iOS (`DownloadOptions`, `QueueDownloadOptions`,
/// `MediaDownloadSettings`), stored in the shared settings store. `download_as_cbz` and the per-source limits are new
/// on this platform. None of them are in `SettingKeys.all`, so they stay on the device (iOS keeps them in
/// `UserDefaults` too).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/setting_keys.dart';
import '../settings/setting_value.dart';
import '../settings/settings_providers.dart';
import '../settings/settings_store.dart';
import '../../l10n/l10n.dart';

abstract final class DownloadKeys {
  // Chapters (iOS `DownloadOptions.Keys`).
  /// Unread chapters after the one being read to download ahead; 0 is off.
  static const downloadAhead = IntKey('auto_download_while_reading', SettingKind.int, 1, synced: false);
  static const downloadAheadOnlyOnWifi = BoolKey('auto_download_while_reading_wifi', SettingKind.bool, true, synced: false);

  /// Category ids (as strings, 0 the default category) whose new chapters download; empty means all.
  static const newChapterCategories = StringsKey('download_new_categories', SettingKind.strings, [], synced: false);
  static const newChapterExcluded = StringsKey('download_new_categories_exclude', SettingKind.strings, [], synced: false);
  static const newChaptersOnlyOnWifi = BoolKey('download_new_wifi', SettingKind.bool, true, synced: false);

  /// Native `download_new_unread_chapters_only`: new chapters whose number is already read (another scanlator's copy)
  /// are not downloaded.
  static const newChaptersUnreadOnly = BoolKey('download_new_unread_chapters_only', SettingKind.bool, false, synced: false);

  /// Android "Excluded categories" (`remove_exclude_categories`): titles in these categories keep their read chapters
  /// when "Delete after reading" runs. Kept by category name (the default category is the empty name), as the library
  /// update's pickers are: row ids differ between devices and between the old app and this one.
  static const removeExcludeCategoryNames = StringsKey('remove_exclude_category_names', SettingKind.strings, [], synced: false);

  /// Days after reading that downloaded chapters are deleted; 0 is off.
  static const deleteAfterDays = IntKey('download_delete_after_days', SettingKind.int, 0, synced: false);
  static const cleanupKeepsBookmarked = BoolKey('download_cleanup_keep_bookmarked', SettingKind.bool, true, synced: false);
  static const cleanupLastRun = DoubleKey('download_cleanup_last_run', SettingKind.double, 0, synced: false);

  /// New here: save a chapter as one `.cbz` instead of a folder of images.
  static const saveAsCbz = BoolKey('download_as_cbz', SettingKind.bool, false, synced: false);

  /// New here: sources downloading at once (one chapter at a time per source) and pages at once per chapter.
  static const parallelSources = IntKey('download_parallel_sources', SettingKind.int, 3, synced: false);
  static const parallelPages = IntKey('download_parallel_pages', SettingKind.int, 3, synced: false);

  /// The chapter download queue as JSON, so it survives a restart (native Android's `active_downloads`).
  static const queue = StringKey('download_queue', SettingKind.string, '', synced: false);

  // Up next queue (iOS `QueueDownloadOptions.Keys`).
  static const queueEnabled = BoolKey('queue_download_ahead', SettingKind.bool, false, synced: false);
  static const queueCount = IntKey('queue_download_ahead_count', SettingKind.int, 2, synced: false);
  static const queueOnlyOnWifi = BoolKey('queue_download_ahead_wifi', SettingKind.bool, true, synced: false);
  static const queueOnlyWhileCharging = BoolKey('queue_download_ahead_charging', SettingKind.bool, false, synced: false);

  /// The download manager's sort: `size`, `title` or `chapters`.
  static const downloadsSort = StringKey('downloads_sort', SettingKind.string, 'size', synced: false);

  // Video downloads (iOS `MediaDownloadSettings.Keys`, the names Android uses).
  static const mediaWifiOnly = BoolKey('media_download_wifi_only', SettingKind.bool, true, synced: false);
  static const mediaConcurrent = IntKey('media_download_concurrent', SettingKind.int, 2, synced: false);

  /// Download quality as a height; 0 is "Best available".
  static const mediaQuality = IntKey('media_download_quality', SettingKind.int, 720, synced: false);
  static const mediaSubtitles = BoolKey('media_download_subtitles', SettingKind.bool, true, synced: false);
  static const mediaDeleteAfterWatching = BoolKey('media_download_delete_after_watching', SettingKind.bool, false, synced: false);
  static const mediaImageCacheMb = IntKey('media_cache_images_mb', SettingKind.int, 250, synced: false);
  static const mediaInfoCacheMb = IntKey('media_cache_info_mb', SettingKind.int, 50, synced: false);
  static const mediaStremioCacheMb = IntKey('media_cache_stremio_mb', SettingKind.int, 25, synced: false);

  static const queueCountChoices = [2, 5, 10];
  static const cleanupDayChoices = [0, 1, 3, 7, 30];
  static const mediaConcurrentChoices = [1, 2, 3];

  /// `null` is "Best available".
  static const mediaQualityChoices = <int?>[null, 1080, 720, 480, 360];
  static const mediaSubtitleLimit = 12;
  static const imageCacheChoices = [100, 250, 500, 1000];
  static const infoCacheChoices = [25, 50, 100, 200];
  static const stremioCacheChoices = [10, 25, 50, 100];
}

/// Titles of the cleanup choices ("Off", "1 day", "7 days").
String cleanupTitle(int days) => days == 0 ? currentL10n().commonOff : currentL10n().coreDays(days);

/// The settings read at the moment of use, from the store (so a restore or sync is seen at once).
class DownloadSettings {
  const DownloadSettings(this.store);

  /// Null before the store is open: every getter then returns its default.
  final SettingsStore? store;

  T _get<T extends Object>(SettingKey<T> key) => store?.get(key) ?? key.defaultValue;

  int get downloadAhead => _get(DownloadKeys.downloadAhead);
  bool get downloadAheadOnlyOnWifi => _get(DownloadKeys.downloadAheadOnlyOnWifi);
  Set<String> get newChapterCategories => _get(DownloadKeys.newChapterCategories).toSet();
  Set<String> get newChapterExcluded => _get(DownloadKeys.newChapterExcluded).toSet();
  Set<String> get removeExcludeCategoryNames => _get(DownloadKeys.removeExcludeCategoryNames).toSet();
  bool get newChaptersOnlyOnWifi => _get(DownloadKeys.newChaptersOnlyOnWifi);
  bool get newChaptersUnreadOnly => _get(DownloadKeys.newChaptersUnreadOnly);
  int get deleteAfterDays => _get(DownloadKeys.deleteAfterDays);
  bool get cleanupKeepsBookmarked => _get(DownloadKeys.cleanupKeepsBookmarked);
  bool get saveAsCbz => _get(DownloadKeys.saveAsCbz);
  int get parallelSources => _get(DownloadKeys.parallelSources).clamp(1, 6);
  int get parallelPages => _get(DownloadKeys.parallelPages).clamp(1, 8);

  bool get downloadNewChapters => _get(SettingKeys.downloadNewChapters);
  int get removeAfterReadSlots => _get(SettingKeys.removeAfterReadSlots);
  bool get removeAfterMarkedAsRead => _get(SettingKeys.removeAfterMarkedAsRead);

  bool get queueEnabled => _get(DownloadKeys.queueEnabled);
  int get queueCount => _get(DownloadKeys.queueCount);
  bool get queueOnlyOnWifi => _get(DownloadKeys.queueOnlyOnWifi);
  bool get queueOnlyWhileCharging => _get(DownloadKeys.queueOnlyWhileCharging);

  bool get mediaWifiOnly => _get(DownloadKeys.mediaWifiOnly);
  int get mediaConcurrent {
    final value = _get(DownloadKeys.mediaConcurrent);
    return DownloadKeys.mediaConcurrentChoices.contains(value) ? value : 2;
  }

  /// A height, or null for "Best available".
  int? get mediaQuality {
    final value = _get(DownloadKeys.mediaQuality);
    return value > 0 ? value : null;
  }

  bool get mediaSubtitles => _get(DownloadKeys.mediaSubtitles);
  bool get mediaDeleteAfterWatching => _get(DownloadKeys.mediaDeleteAfterWatching);
}

/// The current [DownloadSettings]; rebuilt when the store opens. Read it where the value is used, not cached.
final downloadSettingsProvider = Provider<DownloadSettings>((ref) => DownloadSettings(ref.watch(settingsStoreProvider).value));

/// An int setting that follows the store; [set] writes it.
final intSettingProvider = NotifierProvider.family<IntSettingNotifier, int, SettingKey<int>>(IntSettingNotifier.new);

class IntSettingNotifier extends Notifier<int> {
  IntSettingNotifier(this.key);
  final SettingKey<int> key;

  @override
  int build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return key.defaultValue;
    final subscription = store.changes.where((name) => name == key.name).listen((_) => state = store.get(key));
    ref.onDispose(subscription.cancel);
    return store.get(key);
  }

  Future<void> set(int value) async => ref.read(settingsStoreProvider).value?.set(key, value);
}

/// A list-of-strings setting that follows the store.
final stringsSettingProvider = NotifierProvider.family<StringsSettingNotifier, List<String>, SettingKey<List<String>>>(
  StringsSettingNotifier.new,
);

class StringsSettingNotifier extends Notifier<List<String>> {
  StringsSettingNotifier(this.key);
  final SettingKey<List<String>> key;

  @override
  List<String> build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return key.defaultValue;
    final subscription = store.changes.where((name) => name == key.name).listen((_) => state = store.get(key));
    ref.onDispose(subscription.cancel);
    return store.get(key);
  }

  Future<void> set(List<String> value) async => ref.read(settingsStoreProvider).value?.set(key, value);
}
