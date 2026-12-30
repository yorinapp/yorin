/// The Library's settings as one observable value, over the settings store (iOS `AppPreferences` library keys).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../../data/settings/setting_value.dart';
import '../../l10n/l10n.dart';
import '../settings/settings_keys.dart';
import '../habits/habit_settings.dart' show HabitKeys;
import 'library_logic.dart';

/// Library keys that are not in `SettingKeys` yet; their names match iOS.
abstract final class LibrarySettingKeys {
  /// The default category's own sort code (J2K's `default_manga_order`).
  static const defaultSort = StringKey('default_manga_order', SettingKind.string, '', synced: false);

  /// J2K's `filter_order`: the order of the filter bar's groups, by letter.
  static const filterOrder = StringKey('filter_order', SettingKind.string, 'urdcmbt', synced: false);

  /// iOS `LibraryInsightsSettings` (synced): stalled series on, after how many days, the quick filter, and tracker
  /// status badges on covers.
  static const stalledEnabled = HabitKeys.stalledEnabled;
  static const stalledDays = HabitKeys.stalledDays;
  static const stalledFilter = HabitKeys.stalledFilter;
  static const statusBadges = HabitKeys.statusBadges;

  /// Android's cover options (Mihon `display_language_badge`, `display_continue_reading_button`): the source language
  /// on a cover and a play button that opens the next unread chapter. Android only, so they stay on the device.
  static const languageBadge = BoolKey('display_language_badge', SettingKind.bool, false, synced: false);
  static const continueButton = BoolKey('display_continue_reading_button', SettingKind.bool, false, synced: false);

  /// The day counts Settings offers; anything else reads as 30 (iOS `LibraryInsightsSettings.dayChoices`).
  static const stalledDayChoices = [14, 30, 60, 90];
}

enum LibraryLayout {
  list(0),
  compactGrid(1),
  comfortableGrid(2),
  coverOnlyGrid(3);

  const LibraryLayout(this.rawValue);
  final int rawValue;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        list => l10n.libraryLayoutList,
        compactGrid => l10n.libraryLayoutCompactGrid,
        comfortableGrid => l10n.libraryLayoutComfortableGrid,
        coverOnlyGrid => l10n.libraryLayoutCoverOnlyGrid,
      };

  /// [label] in the device's language, for code without a [BuildContext]; widgets use `label(context.l10n)`.
  String get title => label(currentL10n());

  static LibraryLayout fromRaw(int raw) =>
      values.firstWhere((l) => l.rawValue == raw, orElse: () => LibraryLayout.comfortableGrid);
}

/// Sections (every category in one list), Tabs (one at a time under a row of capsules) or Title only (one at a time).
enum CategoryLayout {
  sections,
  tabs,
  titleOnly;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        sections => l10n.libraryCategoryLayoutSections,
        tabs => l10n.libraryCategoryLayoutTabs,
        titleOnly => l10n.libraryCategoryLayoutTitleOnly,
      };

  /// [label] in the device's language, for code without a [BuildContext]; widgets use `label(context.l10n)`.
  String get title => label(currentL10n());
}

@immutable
class LibrarySettings {
  const LibrarySettings({
    this.layout = LibraryLayout.comfortableGrid,
    this.gridSize = 1,
    this.unreadBadge = 2,
    this.downloadBadge = false,
    this.showAllCategories = true,
    this.categoryTitleOnly = false,
    this.stickyHeaders = true,
    this.collapsed = const {},
    this.itemCounts = true,
    this.sort = LibrarySort.byTitle,
    this.ascending = true,
    this.filters = const LibraryFilters(),
    this.defaultSort = '',
    this.filterOrder = 'urdcmbt',
    this.stalledDays = 30,
    this.statusBadges = true,
    this.languageBadge = false,
    this.continueButton = false,
  });

  final LibraryLayout layout;

  /// 0.6 to 2, as the iOS grid size slider.
  final double gridSize;

  /// 0 hidden, 1 dot, 2 count.
  final int unreadBadge;
  final bool downloadBadge;
  final bool showAllCategories;
  final bool categoryTitleOnly;
  final bool stickyHeaders;
  final Set<String> collapsed;
  final bool itemCounts;
  final LibrarySort sort;
  final bool ascending;

  /// The filters of the store (the search query is not stored).
  final LibraryFilters filters;
  final String defaultSort;
  final String filterOrder;

  /// Days unread that make a series stalled, 0 while stalled series are off (iOS `activeStalledDays`).
  final int stalledDays;

  /// Tracker status badges on covers (iOS `LibraryInsightsSettings.statusBadges`).
  final bool statusBadges;

  /// Android: the source language on covers, and the play button that opens the next unread chapter.
  final bool languageBadge;
  final bool continueButton;

  CategoryLayout get categoryLayout => showAllCategories
      ? CategoryLayout.sections
      : (categoryTitleOnly ? CategoryLayout.titleOnly : CategoryLayout.tabs);

  SortMode get sortMode => SortMode(sort, ascending);
}

class LibrarySettingsNotifier extends Notifier<LibrarySettings> {
  static final _names = <String>{
    SettingKeys.libraryLayout.name,
    SettingKeys.gridSize.name,
    SettingKeys.unreadBadge.name,
    SettingKeys.downloadBadge.name,
    SettingKeys.showAllCategories.name,
    SettingKeys.categoryTitleOnly.name,
    SettingKeys.categoryHeader.name,
    SettingKeys.collapsedCategories.name,
    SettingKeys.categoryItemCounts.name,
    SettingKeys.librarySort.name,
    SettingKeys.librarySortAscending.name,
    SettingKeys.filterUnread.name,
    SettingKeys.filterDownloaded.name,
    AppSettingKeys.downloadedOnly.name,
    SettingKeys.filterCompleted.name,
    SettingKeys.filterTracked.name,
    SettingKeys.filterBookmarked.name,
    SettingKeys.filterMangaType.name,
    LibrarySettingKeys.defaultSort.name,
    LibrarySettingKeys.filterOrder.name,
    LibrarySettingKeys.stalledEnabled.name,
    LibrarySettingKeys.stalledDays.name,
    LibrarySettingKeys.stalledFilter.name,
    LibrarySettingKeys.statusBadges.name,
    LibrarySettingKeys.languageBadge.name,
    LibrarySettingKeys.continueButton.name,
  };

  /// iOS `LibraryInsightsSettings.activeStalledDays`: the threshold while stalled series are on, else 0.
  static int activeStalledDays({required bool enabled, required int days}) {
    if (!enabled) return 0;
    return LibrarySettingKeys.stalledDayChoices.contains(days) ? days : 30;
  }

  @override
  LibrarySettings build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return const LibrarySettings();
    final subscription = store.changes.listen((name) {
      if (_names.contains(name)) state = _load();
    });
    ref.onDispose(subscription.cancel);
    return _load();
  }

  LibrarySettings _load() {
    final s = ref.read(settingsStoreProvider).value!;
    // Settings > Library writes 0 days when stalled series are turned off.
    final stalled = activeStalledDays(
      enabled: s.get(LibrarySettingKeys.stalledEnabled) && s.get(LibrarySettingKeys.stalledDays) != 0,
      days: s.get(LibrarySettingKeys.stalledDays),
    );
    return LibrarySettings(
      layout: LibraryLayout.fromRaw(s.get(SettingKeys.libraryLayout)),
      gridSize: s.get(SettingKeys.gridSize).clamp(0.6, 2.0),
      unreadBadge: s.get(SettingKeys.unreadBadge),
      downloadBadge: s.get(SettingKeys.downloadBadge),
      showAllCategories: s.get(SettingKeys.showAllCategories),
      categoryTitleOnly: s.get(SettingKeys.categoryTitleOnly),
      stickyHeaders: stickyCategoryHeaders(s.get(SettingKeys.categoryHeader)),
      collapsed: s.get(SettingKeys.collapsedCategories).toSet(),
      itemCounts: s.get(SettingKeys.categoryItemCounts),
      sort: LibrarySort.fromRaw(s.get(SettingKeys.librarySort)),
      ascending: s.get(SettingKeys.librarySortAscending),
      filters: LibraryFilters(
        unread: s.get(SettingKeys.filterUnread),
        completed: s.get(SettingKeys.filterCompleted),
        tracked: s.get(SettingKeys.filterTracked),
        // Android's Downloaded only (`globalFilterDownloaded`): include-downloaded wins over the saved filter.
        downloaded: s.get(AppSettingKeys.downloadedOnly) ? 1 : s.get(SettingKeys.filterDownloaded),
        bookmarked: s.get(SettingKeys.filterBookmarked),
        mangaType: s.get(SettingKeys.filterMangaType),
        stalled: s.get(LibrarySettingKeys.stalledFilter) && stalled > 0,
      ),
      defaultSort: s.get(LibrarySettingKeys.defaultSort),
      filterOrder: s.get(LibrarySettingKeys.filterOrder),
      stalledDays: stalled,
      statusBadges: s.get(LibrarySettingKeys.statusBadges),
      languageBadge: s.get(LibrarySettingKeys.languageBadge),
      continueButton: s.get(LibrarySettingKeys.continueButton),
    );
  }

  Future<void> _set<T extends Object>(SettingKey<T> key, T value) async {
    await ref.read(settingsStoreProvider).value?.set(key, value);
  }

  void setLayout(LibraryLayout v) => unawaited(_set(SettingKeys.libraryLayout, v.rawValue));
  void setGridSize(double v) => unawaited(_set(SettingKeys.gridSize, v));
  void setUnreadBadge(int v) => unawaited(_set(SettingKeys.unreadBadge, v));
  void setDownloadBadge(bool v) => unawaited(_set(SettingKeys.downloadBadge, v));
  void setItemCounts(bool v) => unawaited(_set(SettingKeys.categoryItemCounts, v));
  void setStickyHeaders(bool v) => unawaited(_set(SettingKeys.categoryHeader, v ? 'stick' : 'scrollAway'));
  void setStatusBadges(bool v) => unawaited(_set(LibrarySettingKeys.statusBadges, v));
  void setLanguageBadge(bool v) => unawaited(_set(LibrarySettingKeys.languageBadge, v));
  void setContinueButton(bool v) => unawaited(_set(LibrarySettingKeys.continueButton, v));
  void setDefaultSort(String code) => unawaited(_set(LibrarySettingKeys.defaultSort, code));

  void setCategoryLayout(CategoryLayout v) {
    unawaited(_set(SettingKeys.showAllCategories, v == CategoryLayout.sections));
    unawaited(_set(SettingKeys.categoryTitleOnly, v == CategoryLayout.titleOnly));
  }

  /// Picking the current sort again flips its direction.
  void pickSort(LibrarySort sort) {
    if (state.sort == sort) {
      unawaited(_set(SettingKeys.librarySortAscending, !state.ascending));
    } else {
      unawaited(_set(SettingKeys.librarySort, sort.rawValue));
    }
  }

  void toggleCollapsed(int categoryId) {
    final next = {...state.collapsed};
    final key = '$categoryId';
    next.contains(key) ? next.remove(key) : next.add(key);
    unawaited(_set(SettingKeys.collapsedCategories, next.toList()..sort()));
  }

  void setFilters(LibraryFilters f) {
    final old = state.filters;
    if (f.unread != old.unread) unawaited(_set(SettingKeys.filterUnread, f.unread));
    // Downloaded only forces the filter on and the sheet's row is disabled, so nothing is saved meanwhile.
    final forced = ref.read(settingsStoreProvider).value?.get(AppSettingKeys.downloadedOnly) ?? false;
    if (!forced && f.downloaded != old.downloaded) unawaited(_set(SettingKeys.filterDownloaded, f.downloaded));
    if (f.completed != old.completed) unawaited(_set(SettingKeys.filterCompleted, f.completed));
    if (f.tracked != old.tracked) unawaited(_set(SettingKeys.filterTracked, f.tracked));
    if (f.bookmarked != old.bookmarked) unawaited(_set(SettingKeys.filterBookmarked, f.bookmarked));
    if (f.mangaType != old.mangaType) unawaited(_set(SettingKeys.filterMangaType, f.mangaType));
    if (f.stalled != old.stalled) unawaited(_set(LibrarySettingKeys.stalledFilter, f.stalled));
  }

  /// J2K's "Clear filters".
  void clearFilters() => setFilters(const LibraryFilters());
}

final librarySettingsProvider = NotifierProvider<LibrarySettingsNotifier, LibrarySettings>(LibrarySettingsNotifier.new);

/// iOS `LibraryCategoryHeaderBehaviour(stored:)`: "stick" and the earlier "glass" stick, "scrollAway" and the earlier
/// "hideOnScroll" scroll away; anything else is the default, Stick.
bool stickyCategoryHeaders(String? stored) => switch (stored) {
  'scrollAway' || 'hideOnScroll' => false,
  _ => true,
};
