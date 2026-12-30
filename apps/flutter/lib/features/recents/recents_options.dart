import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../data/settings/settings_providers.dart';
import '../../data/settings/settings_store.dart';
import 'recents_logic.dart';

/// J2K's Recents preference keys (`PreferenceKeys.kt`, `PreferencesHelper.kt`; iOS `RecentsOptionKeys`). They are
/// per device (the iOS app keeps them in `@AppStorage`), so they are not part of the synced settings, except
/// [showRecentlyAdded] (iOS `SyncedSettings` lists it).
abstract final class RecentsOptionKeys {
  static const viewType = IntKey('recents_view_type', SettingKind.int, 0, synced: false);
  static const historyGrouping = StringKey('group_chapters_history_type', SettingKind.string, 'ByDay', synced: false);
  static const updatesGrouping = StringKey('group_chapters_updates_type', SettingKind.string, 'ByDay', synced: false);
  static const collapseHistory = BoolKey('collapse_group_history', SettingKind.bool, true, synced: false);
  static const collapseUpdates = BoolKey('group_chapters_updates', SettingKind.bool, true, synced: false);
  static const showReadInAll = BoolKey('show_read_in_all_recents', SettingKind.bool, false, synced: false);
  static const sortFetchedTime = BoolKey('sort_fetched_time', SettingKind.bool, false, synced: false);
  static const showTitleFirst = BoolKey('show_title_first_in_recents', SettingKind.bool, true, synced: false);
  static const showUpdatedTime = BoolKey('show_updated_time', SettingKind.bool, true, synced: false);
  static const showDownloads = StringKey('show_dls_in_recents', SettingKind.string, 'All', synced: false);
  static const showRemoveHistory = BoolKey('show_rem_history_in_recents', SettingKind.bool, true, synced: false);
  static const showReadingStats = BoolKey('recents_reading_stats', SettingKind.bool, true, synced: false);
  static const showToday = BoolKey('recents_today', SettingKind.bool, true, synced: false);

  /// The "Recently added" row above the list. Off by default; synced, as iOS `RecentsOptionKeys.showRecentlyAdded`
  /// (Android's `show_recently_added` imports into it).
  static const showRecentlyAdded = BoolKey('recents_recently_added', SettingKind.bool, false);

  /// The keys that travel in backups and sync (`SettingKeys.all`); the other Recents options stay on the device.
  static const synced = <SettingKey<Object>>[showRecentlyAdded];

  static const names = {
    'recents_view_type', 'group_chapters_history_type', 'group_chapters_updates_type', 'collapse_group_history',
    'group_chapters_updates', 'show_read_in_all_recents', 'sort_fetched_time', 'show_title_first_in_recents',
    'show_updated_time', 'show_dls_in_recents', 'show_rem_history_in_recents', 'recents_reading_stats', 'recents_today',
    'recents_recently_added',
  };
}

/// The display options of the Recents tab and its sheet.
class RecentsOptions {
  const RecentsOptions({
    this.viewType = RecentsViewType.grouped,
    this.historyGrouping = RecentsHistoryGrouping.byDay,
    this.updatesGrouping = RecentsHistoryGrouping.byDay,
    this.collapseHistory = true,
    this.collapseUpdates = true,
    this.showReadInAll = false,
    this.sortFetchedTime = false,
    this.showTitleFirst = true,
    this.showUpdatedTime = true,
    this.showDownloads = RecentsDownloadButtons.all,
    this.showRemoveHistory = true,
    this.showReadingStats = true,
    this.showToday = true,
    this.showRecentlyAdded = false,
  });

  factory RecentsOptions.read(SettingsStore s) {
    final type = s.get(RecentsOptionKeys.viewType);
    return RecentsOptions(
      viewType: type >= 0 && type < RecentsViewType.values.length ? RecentsViewType.values[type] : RecentsViewType.grouped,
      historyGrouping:
          RecentsHistoryGrouping.fromRaw(s.get(RecentsOptionKeys.historyGrouping), RecentsHistoryGrouping.byDay),
      updatesGrouping:
          RecentsHistoryGrouping.fromRaw(s.get(RecentsOptionKeys.updatesGrouping), RecentsHistoryGrouping.byDay),
      collapseHistory: s.get(RecentsOptionKeys.collapseHistory),
      collapseUpdates: s.get(RecentsOptionKeys.collapseUpdates),
      showReadInAll: s.get(RecentsOptionKeys.showReadInAll),
      sortFetchedTime: s.get(RecentsOptionKeys.sortFetchedTime),
      showTitleFirst: s.get(RecentsOptionKeys.showTitleFirst),
      showUpdatedTime: s.get(RecentsOptionKeys.showUpdatedTime),
      showDownloads: RecentsDownloadButtons.fromRaw(s.get(RecentsOptionKeys.showDownloads)),
      showRemoveHistory: s.get(RecentsOptionKeys.showRemoveHistory),
      showReadingStats: s.get(RecentsOptionKeys.showReadingStats),
      showToday: s.get(RecentsOptionKeys.showToday),
      showRecentlyAdded: s.get(RecentsOptionKeys.showRecentlyAdded),
    );
  }

  final RecentsViewType viewType;
  final RecentsHistoryGrouping historyGrouping;
  final RecentsHistoryGrouping updatesGrouping;
  final bool collapseHistory;
  final bool collapseUpdates;
  final bool showReadInAll;
  final bool sortFetchedTime;
  final bool showTitleFirst;
  final bool showUpdatedTime;
  final RecentsDownloadButtons showDownloads;
  final bool showRemoveHistory;
  final bool showReadingStats;
  final bool showToday;
  final bool showRecentlyAdded;

  RecentsLogicOptions get logic => RecentsLogicOptions(
        historyGrouping: historyGrouping,
        updatesGrouping: updatesGrouping,
        showRead: showReadInAll,
        sortUpdatesByFetched: sortFetchedTime,
        showRecentlyAdded: showRecentlyAdded,
      );

  /// J2K's "collapse grouped chapters": history and updates each have their own default.
  bool get collapsedByDefault => switch (viewType) {
        RecentsViewType.history => collapseHistory,
        RecentsViewType.updates => collapseUpdates,
        _ => true,
      };

  RecentsOptions copyWith({
    RecentsViewType? viewType,
    RecentsHistoryGrouping? historyGrouping,
    RecentsHistoryGrouping? updatesGrouping,
    bool? collapseHistory,
    bool? collapseUpdates,
    bool? showReadInAll,
    bool? sortFetchedTime,
    bool? showTitleFirst,
    bool? showUpdatedTime,
    RecentsDownloadButtons? showDownloads,
    bool? showRemoveHistory,
    bool? showReadingStats,
    bool? showToday,
    bool? showRecentlyAdded,
  }) =>
      RecentsOptions(
        viewType: viewType ?? this.viewType,
        historyGrouping: historyGrouping ?? this.historyGrouping,
        updatesGrouping: updatesGrouping ?? this.updatesGrouping,
        collapseHistory: collapseHistory ?? this.collapseHistory,
        collapseUpdates: collapseUpdates ?? this.collapseUpdates,
        showReadInAll: showReadInAll ?? this.showReadInAll,
        sortFetchedTime: sortFetchedTime ?? this.sortFetchedTime,
        showTitleFirst: showTitleFirst ?? this.showTitleFirst,
        showUpdatedTime: showUpdatedTime ?? this.showUpdatedTime,
        showDownloads: showDownloads ?? this.showDownloads,
        showRemoveHistory: showRemoveHistory ?? this.showRemoveHistory,
        showReadingStats: showReadingStats ?? this.showReadingStats,
        showToday: showToday ?? this.showToday,
        showRecentlyAdded: showRecentlyAdded ?? this.showRecentlyAdded,
      );
}

class RecentsOptionsNotifier extends Notifier<RecentsOptions> {
  SettingsStore? get _store => ref.read(settingsStoreProvider).value;

  @override
  RecentsOptions build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return const RecentsOptions();
    final subscription = store.changes
        .where(RecentsOptionKeys.names.contains)
        .listen((_) => state = RecentsOptions.read(store));
    ref.onDispose(subscription.cancel);
    return RecentsOptions.read(store);
  }

  /// Applies [next] to the state and stores whatever changed.
  Future<void> update(RecentsOptions Function(RecentsOptions) change) async {
    final old = state;
    final next = change(old);
    state = next;
    final store = _store;
    if (store == null) return;
    Future<void> put<T extends Object>(SettingKey<T> key, T a, T b) async {
      if (a != b) await store.set(key, b);
    }

    await put(RecentsOptionKeys.viewType, old.viewType.index, next.viewType.index);
    await put(RecentsOptionKeys.historyGrouping, old.historyGrouping.raw, next.historyGrouping.raw);
    await put(RecentsOptionKeys.updatesGrouping, old.updatesGrouping.raw, next.updatesGrouping.raw);
    await put(RecentsOptionKeys.collapseHistory, old.collapseHistory, next.collapseHistory);
    await put(RecentsOptionKeys.collapseUpdates, old.collapseUpdates, next.collapseUpdates);
    await put(RecentsOptionKeys.showReadInAll, old.showReadInAll, next.showReadInAll);
    await put(RecentsOptionKeys.sortFetchedTime, old.sortFetchedTime, next.sortFetchedTime);
    await put(RecentsOptionKeys.showTitleFirst, old.showTitleFirst, next.showTitleFirst);
    await put(RecentsOptionKeys.showUpdatedTime, old.showUpdatedTime, next.showUpdatedTime);
    await put(RecentsOptionKeys.showDownloads, old.showDownloads.raw, next.showDownloads.raw);
    await put(RecentsOptionKeys.showRemoveHistory, old.showRemoveHistory, next.showRemoveHistory);
    await put(RecentsOptionKeys.showReadingStats, old.showReadingStats, next.showReadingStats);
    await put(RecentsOptionKeys.showToday, old.showToday, next.showToday);
    await put(RecentsOptionKeys.showRecentlyAdded, old.showRecentlyAdded, next.showRecentlyAdded);
  }
}

final recentsOptionsProvider = NotifierProvider<RecentsOptionsNotifier, RecentsOptions>(RecentsOptionsNotifier.new);

/// The tablet sidebar's Updates row asks Recents to show its Updates page: the count goes up for each request, and
/// the Recents screen opens Updates when it sees the count change (Manga's view type and the media pages alike).
final recentsUpdatesRequestProvider = NotifierProvider<RecentsUpdatesRequestNotifier, int>(RecentsUpdatesRequestNotifier.new);

class RecentsUpdatesRequestNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void request() => state++;
}
