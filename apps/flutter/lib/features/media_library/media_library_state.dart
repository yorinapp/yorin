/// State of the Anime and Movies & TV library (iOS `MediaLibraryModel`, the `@AppStorage` keys of `MediaLibraryView`):
/// the display settings, the tabs of a mode, the selection and the hidden Continue watching cards.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/media_records.dart';
import '../../data/db/providers.dart';
import '../../data/db/records.dart' show nowMillis;
import '../../data/db/repositories/media_repository.dart';
import '../../data/settings/setting_keys.dart';
import '../../domain/library_pins.dart';
import '../../data/settings/setting_value.dart';
import '../browse/browse_prefs.dart';
import '../library/library_modes.dart';
import '../library/library_pinning.dart' show pinClockNow;
import '../library/library_settings.dart' show LibraryLayout;
import '../../data/downloads/download_providers.dart' show mediaDownloadItemsProvider;
import '../../data/downloads/media_download_models.dart' show MediaDownloadItem, MediaDownloadPhase;
import '../media_show/catalog/media_store.dart' show MediaExternalProvider;
import '../media_show/detail/anime_season_row.dart' show AnimeSeasonsStore, animeSeasonsStoreProvider;
import '../servers/library_servers.dart';
import '../settings/settings_providers.dart';
import 'media_library_logic.dart';

/// The Display sheet's settings, per device (`UserDefaults` on iOS).
abstract final class MediaLibraryKeys {
  static const sort = StringKey('pref_media_library_sort', SettingKind.string, 'lastWatched', synced: false);
  static const reversed = BoolKey('pref_media_library_sort_reversed', SettingKind.bool, false, synced: false);
  static const continueWatching = BoolKey('pref_media_library_continue', SettingKind.bool, true, synced: false);
  static const counts = BoolKey('pref_media_library_counts', SettingKind.bool, true, synced: false);

  /// Anime only: one card per franchise (iOS `AnimeSeasonGrouping.key`).
  static const groupSeasons = BoolKey(AnimeSeasonGrouping.key, SettingKind.bool, false, synced: false);

  /// Titles hidden from Continue watching (`ContinueWatchingHides` as JSON).
  static const continueHidden = StringKey('media_continue_hidden', SettingKind.string, '', synced: false);

  static final _sources = {
    for (final m in LibraryMode.values) m: StringKey('pref_media_library_source_${m.rawValue}', SettingKind.string, 'all', synced: false),
  };

  /// Library's Source filter (`LibrarySourceFilter.rawValue`), one per mode.
  static StringKey source(LibraryMode mode) => _sources[mode]!;

  // The Library options sheet's Display tab, mirroring Manga's (`LibraryOptionsSheet`).
  /// `LibraryLayout.rawValue`: 0 list, 1 compact, 2 comfortable (the native media look), 3 cover only.
  static const layout = IntKey('pref_media_library_layout', SettingKind.int, 2, synced: false);
  static const gridSize = DoubleKey('pref_media_library_grid_size', SettingKind.double, 1, synced: false);

  /// The new-episodes badge: 0 hidden, 1 dot, 2 count.
  static const newBadge = IntKey('pref_media_library_new_badge', SettingKind.int, 2, synced: false);
  static const downloadBadge = BoolKey('pref_media_library_download_badge', SettingKind.bool, false, synced: false);
  static const trackerBadge = BoolKey('pref_media_library_tracker_badge', SettingKind.bool, true, synced: false);

  /// `MediaCategoryLayout.index`; Tabs (the native media look) by default.
  static const categoryLayout = IntKey('pref_media_library_category_layout', SettingKind.int, 1, synced: false);
  static const stickyHeaders = BoolKey('pref_media_library_sticky_headers', SettingKind.bool, true, synced: false);

  /// Collapsed section headers (category ids), and each category's own sort ([MediaCategorySorts]).
  static const collapsed = StringKey('pref_media_library_collapsed', SettingKind.string, '', synced: false);
  static const categorySorts = StringKey('pref_media_library_category_sorts', SettingKind.string, '', synced: false);

  static final _filters = {
    for (final m in LibraryMode.values) m: StringKey('pref_media_library_filters_${m.rawValue}', SettingKind.string, '', synced: false),
  };

  /// The Filter tab's values ([MediaLibraryFilters.encode]), one per mode.
  static StringKey filters(LibraryMode mode) => _filters[mode]!;
}

/// The kinds a mode's library holds.
/// The media category section a mode's library shows (its own and the shared categories); null for modes without
/// media categories (iOS `MediaMode.categorySection`).
MediaCategorySection? mediaSectionOf(LibraryMode mode) => switch (mode) {
  LibraryMode.anime => MediaCategorySection.anime,
  LibraryMode.moviesTV => MediaCategorySection.movies,
  _ => null,
};

/// The library a title of this kind lives in: anime in Anime, movies, series and the rest in Movies & TV (iOS
/// `MediaMode.categorySection(for:)`).
MediaCategorySection mediaSectionOfKind(MediaKind kind) =>
    kind == MediaKind.anime ? MediaCategorySection.anime : MediaCategorySection.movies;

/// The categories one library lists, in order; null lists them all (iOS `MediaCategorySections.shown`).
List<MediaCategoryRecord> mediaCategoriesShownIn(List<MediaCategoryRecord> categories, MediaCategorySection? section) =>
    section == null
        ? categories
        : MediaCategorySection.categoriesIn(categories, section, (c) => MediaCategorySection.stored(c.section));

Set<MediaKind> mediaKindsOf(LibraryMode mode) => switch (mode) {
  LibraryMode.anime => const {MediaKind.anime},
  LibraryMode.moviesTV => const {MediaKind.tv, MediaKind.movie},
  _ => const {},
};

/// What the library of one mode shows: the titles, the tabs and Continue watching. `loaded` is false until the
/// database has answered.
class MediaLibraryData {
  const MediaLibraryData({
    required this.loaded,
    this.items = const [],
    this.tabs = const [],
    this.continueWatching = const [],
  });

  final bool loaded;
  final List<MediaLibraryItem> items;
  final List<MediaLibraryTab> tabs;
  final List<MediaHistoryItem> continueWatching;
}

/// Continue watching of one mode, live (iOS `AppDatabase.continueWatching(limit: 20, kinds:)`).
final mediaContinueWatchingProvider = StreamProvider.family<List<MediaHistoryItem>, LibraryMode>(
  (ref, mode) => ref.watch(mediaRepositoryProvider).watchContinueWatching(kinds: mediaKindsOf(mode)),
);

final mediaLibraryDataProvider = Provider.family<MediaLibraryData, LibraryMode>((ref, mode) {
  final kinds = mediaKindsOf(mode);
  final all = ref.watch(mediaLibraryProvider);
  final categories = ref.watch(mediaCategoriesProvider);
  if (!all.hasValue || !categories.hasValue) return const MediaLibraryData(loaded: false);
  var items = [
    for (final l in all.requireValue)
      if (kinds.contains(l.media.kind)) MediaLibraryItem.fromLibrary(l),
  ];
  // iOS `MediaLibraryModel.load`: Group anime seasons collapses each franchise into one card, from the season cache,
  // and slowly looks up the franchises not cached yet.
  if (mode == LibraryMode.anime && ref.watch(boolPrefProvider(MediaLibraryKeys.groupSeasons))) {
    ref.watch(animeSeasonCacheVersionProvider);
    final anilistIds = ref.read(mediaRepositoryProvider).externalIdsFor(MediaExternalProvider.anilist);
    final store = ref.read(animeSeasonsStoreProvider);
    items = AnimeSeasonGrouping.group(items, animeSeasonMemberships(anilistIds, store));
    final version = ref.read(animeSeasonCacheVersionProvider.notifier);
    scheduleMicrotask(() async {
      if (await AnimeSeasonFill.fill(anilistIds, store)) version.bump();
    });
  }
  // iOS `continueWatching(limit: 20, kinds:)`: only titles whose latest episode is started and not seen.
  final history = ref.watch(mediaContinueWatchingProvider(mode)).value ?? const <MediaHistoryItem>[];
  return MediaLibraryData(
    loaded: true,
    items: items,
    // Anime and Movies & TV each show their own categories and the shared ones.
    tabs: MediaLibraryGrouping.tabs(mediaCategoriesShownIn(categories.requireValue, mediaSectionOf(mode)), items),
    continueWatching: history,
  );
});

/// Which franchise and season each library entry is, from the season cache (iOS `AnimeSeasonGrouping.memberships`).
Map<int, AnimeSeasonMembership> animeSeasonMemberships(Map<int, String> anilistIds, AnimeSeasonsStore store) {
  final result = <int, AnimeSeasonMembership>{};
  anilistIds.forEach((mediaId, value) {
    final id = int.tryParse(value);
    final list = id == null ? null : store.cached(id);
    final key = list?.key;
    final season = id == null ? null : list?.season(id);
    if (key != null && season != null) result[mediaId] = AnimeSeasonMembership(franchise: key, label: season.label);
  });
  return result;
}

/// Bumped when the season fill cached new franchises, so the grouped library groups them (iOS `libraryChanged()`).
class AnimeSeasonCacheVersion extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final animeSeasonCacheVersionProvider = NotifierProvider<AnimeSeasonCacheVersion, int>(AnimeSeasonCacheVersion.new);

/// iOS `AnimeSeasonGrouping.fill`: looks up, slowly and at most [AnimeSeasonGrouping.fillLimit] per app run, the
/// franchises of library entries not cached yet; true when anything new was cached.
abstract final class AnimeSeasonFill {
  static var _filling = false;
  static var _budget = AnimeSeasonGrouping.fillLimit;

  static Future<bool> fill(Map<int, String> anilistIds, AnimeSeasonsStore store, {Duration pause = AnimeSeasonGrouping.fillPause}) async {
    if (_filling) return false;
    _filling = true;
    try {
      final missing = {for (final v in anilistIds.values) ?int.tryParse(v)}.where((id) => store.cached(id) == null).toList()..sort();
      var added = false;
      for (final id in missing) {
        if (_budget <= 0) break;
        if (store.cached(id) != null) continue;
        _budget--;
        if (await store.seasons(id) != null) added = true;
        await Future<void>.delayed(pause);
      }
      return added;
    } finally {
      _filling = false;
    }
  }
}

/// First visit: the five status categories, in order, when none of the existing categories is one of them.
final mediaStatusCategoriesProvider = Provider<void>((ref) {
  final categories = ref.watch(mediaCategoriesProvider).value;
  if (categories == null) return;
  final missing = MediaLibraryGrouping.missingDefaults(categories);
  if (missing.isEmpty || !categories.every((c) => MediaStatus.byTitle(c.name) == null)) return;
  final repo = ref.read(mediaRepositoryProvider);
  scheduleMicrotask(() {
    for (final status in missing) {
      repo.createCategory(status.title);
    }
  });
});

/// The selected tab per mode (a category id, 0 until one is picked).
class SelectedTabNotifier extends Notifier<int> {
  SelectedTabNotifier(this.mode);
  final LibraryMode mode;

  @override
  int build() => 0;

  void select(int id) => state = id;
}

final mediaSelectedTabProvider = NotifierProvider.family<SelectedTabNotifier, int, LibraryMode>(SelectedTabNotifier.new);

class ShelfNotifier extends Notifier<MediaShelf> {
  @override
  MediaShelf build() => MediaShelf.all;

  void select(MediaShelf shelf) => state = shelf;
}

/// Movies & TV's All / Shows / Movies chip.
final mediaShelfProvider = NotifierProvider<ShelfNotifier, MediaShelf>(ShelfNotifier.new);

/// Multi-select (a long press starts it): the selected ids; null while not selecting.
class MediaSelectionNotifier extends Notifier<Set<int>?> {
  /// Ends with a mode switch: iOS rebuilds the media library per mode, so an Anime selection never reaches Movies &
  /// TV.
  @override
  Set<int>? build() {
    ref.watch(modeProvider.select((s) => s.mode));
    return null;
  }


  bool get selecting => state != null;

  void begin(int id) => state = {id};

  void toggle(int id) {
    final current = {...?state};
    current.contains(id) ? current.remove(id) : current.add(id);
    state = current.isEmpty ? null : current;
  }

  void addAll(Iterable<int> ids) => state = {...?state, ...ids};

  /// iOS `reload()`: `selection.formIntersection(model.items.map(\.id))`, so titles that left the library drop out.
  void prune(Set<int> ids) {
    final current = state;
    if (current == null || ids.containsAll(current)) return;
    state = current.intersection(ids);
  }

  void end() => state = null;
}

final mediaSelectionProvider = NotifierProvider<MediaSelectionNotifier, Set<int>?>(MediaSelectionNotifier.new);

/// The Display sheet's values as one object.
class MediaLibraryDisplay {
  const MediaLibraryDisplay({
    required this.sort,
    required this.reversed,
    required this.showsContinue,
    required this.showsCounts,
    this.layout = LibraryLayout.comfortableGrid,
    this.gridSize = 1,
    this.newBadge = 2,
    this.downloadBadge = false,
    this.trackerBadge = true,
    this.categoryLayout = MediaCategoryLayout.tabs,
    this.stickyHeaders = true,
    this.collapsed = const {},
    this.categorySorts = const {},
  });

  final MediaLibrarySort sort;
  final bool reversed;
  final bool showsContinue;
  final bool showsCounts;
  final LibraryLayout layout;

  /// 0.6 to 2, as the Manga grid size slider.
  final double gridSize;

  /// 0 hidden, 1 dot, 2 count.
  final int newBadge;
  final bool downloadBadge;
  final bool trackerBadge;
  final MediaCategoryLayout categoryLayout;
  final bool stickyHeaders;
  final Set<int> collapsed;
  final Map<int, (MediaLibrarySort, bool)> categorySorts;

  /// A category's sort and whether it runs reversed: its own when its header picked one, else the library's.
  (MediaLibrarySort, bool) sortOf(int categoryId) => categorySorts[categoryId] ?? (sort, reversed);
}

final mediaLibraryDisplayProvider = Provider<MediaLibraryDisplay>(
  (ref) => MediaLibraryDisplay(
    sort: MediaLibrarySort.fromName(ref.watch(stringSettingProvider(MediaLibraryKeys.sort))),
    reversed: ref.watch(boolPrefProvider(MediaLibraryKeys.reversed)),
    showsContinue: ref.watch(boolPrefProvider(MediaLibraryKeys.continueWatching)),
    showsCounts: ref.watch(boolPrefProvider(MediaLibraryKeys.counts)),
    layout: LibraryLayout.fromRaw(ref.watch(intSettingProvider(MediaLibraryKeys.layout))),
    gridSize: ref.watch(doubleSettingProvider(MediaLibraryKeys.gridSize)),
    newBadge: ref.watch(intSettingProvider(MediaLibraryKeys.newBadge)),
    downloadBadge: ref.watch(boolPrefProvider(MediaLibraryKeys.downloadBadge)),
    trackerBadge: ref.watch(boolPrefProvider(MediaLibraryKeys.trackerBadge)),
    categoryLayout: MediaCategoryLayout.fromIndex(ref.watch(intSettingProvider(MediaLibraryKeys.categoryLayout))),
    stickyHeaders: ref.watch(boolPrefProvider(MediaLibraryKeys.stickyHeaders)),
    collapsed: {for (final p in ref.watch(stringSettingProvider(MediaLibraryKeys.collapsed)).split(',')) ?int.tryParse(p)},
    categorySorts: MediaCategorySorts.decode(ref.watch(stringSettingProvider(MediaLibraryKeys.categorySorts))),
  ),
);

/// The Filter tab of a mode.
final mediaLibraryFiltersProvider = Provider.family<MediaLibraryFilters, LibraryMode>(
  (ref, mode) => MediaLibraryFilters.decode(ref.watch(stringSettingProvider(MediaLibraryKeys.filters(mode)))),
);

/// Media ids with a downloaded episode (the Downloaded filter and the download badge).
final mediaDownloadedIdsProvider = Provider<Set<int>>((ref) {
  final items = ref.watch(mediaDownloadItemsProvider).value ?? const <MediaDownloadItem>[];
  return {for (final i in items) if (i.phase == MediaDownloadPhase.downloaded) i.mediaId};
});

/// The filter bar under the toolbar (J2K's), per mode: it starts open when filters are on (iOS
/// `LibraryView.swift:169-172`), and again after a mode switch.
class MediaFilterBarOpenNotifier extends Notifier<bool> {
  MediaFilterBarOpenNotifier(this.mode);
  final LibraryMode mode;

  @override
  bool build() {
    ref.watch(modeProvider.select((s) => s.mode));
    return ref.read(mediaLibraryFiltersProvider(mode)).activeCount > 0;
  }

  void toggle() => state = !state;
}

final mediaFilterBarOpenProvider = NotifierProvider.family<MediaFilterBarOpenNotifier, bool, LibraryMode>(MediaFilterBarOpenNotifier.new);

/// Writes the Library options of Anime and Movies & TV.
class MediaLibraryOptionsWriter {
  MediaLibraryOptionsWriter(this.ref);
  final Ref ref;

  void setFilters(LibraryMode mode, MediaLibraryFilters filters) =>
      ref.read(stringSettingProvider(MediaLibraryKeys.filters(mode)).notifier).set(filters.encode());

  /// The Sort tab: a new sort, or the current one again to flip its direction; every category sorts by it again.
  void pickSort(MediaLibrarySort sort) {
    final display = ref.read(mediaLibraryDisplayProvider);
    if (display.sort == sort) {
      ref.read(boolPrefProvider(MediaLibraryKeys.reversed).notifier).set(!display.reversed);
    } else {
      ref.read(stringSettingProvider(MediaLibraryKeys.sort).notifier).set(sort.name);
    }
    ref.read(stringSettingProvider(MediaLibraryKeys.categorySorts).notifier).set('');
  }

  /// A category header's sort: a new sort, or the current one again to flip it.
  void pickCategorySort(int categoryId, MediaLibrarySort sort) {
    final display = ref.read(mediaLibraryDisplayProvider);
    final current = display.sortOf(categoryId);
    final next = {...display.categorySorts, categoryId: (sort, current.$1 == sort ? !current.$2 : false)};
    ref.read(stringSettingProvider(MediaLibraryKeys.categorySorts).notifier).set(MediaCategorySorts.encode(next));
  }

  void toggleCollapsed(int categoryId) {
    final collapsed = {...ref.read(mediaLibraryDisplayProvider).collapsed};
    collapsed.contains(categoryId) ? collapsed.remove(categoryId) : collapsed.add(categoryId);
    ref.read(stringSettingProvider(MediaLibraryKeys.collapsed).notifier).set(collapsed.join(','));
  }
}

final mediaLibraryOptionsWriterProvider = Provider((ref) => MediaLibraryOptionsWriter(ref));

/// The Source filter of a mode, resolved against the servers that exist.
final mediaSourceFilterProvider = Provider.family<LibrarySourceFilter, LibraryMode>((ref, mode) {
  final raw = ref.watch(stringSettingProvider(MediaLibraryKeys.source(mode)));
  return LibrarySourceFilter.fromRaw(raw);
});

/// The Continue watching hides of this device.
final continueWatchingHidesProvider = Provider<ContinueWatchingHides>(
  (ref) => ContinueWatchingHides.decode(ref.watch(stringSettingProvider(MediaLibraryKeys.continueHidden))),
);

/// Hides and unhides cards, and the library writes (selection actions, categories).
class MediaLibraryActions {
  MediaLibraryActions(this.ref);
  final Ref ref;

  MediaRepository get _repo => ref.read(mediaRepositoryProvider);

  Future<void> _saveHides(ContinueWatchingHides hides) =>
      ref.read(stringSettingProvider(MediaLibraryKeys.continueHidden).notifier).set(hides.encode());

  /// Hides the title from Continue watching only; history, progress and the library stay.
  Future<void> hideContinue(MediaHistoryItem item) {
    final id = item.media.id;
    if (id == null) return Future.value();
    final at = item.history.lastSeen > nowMillis() ? item.history.lastSeen : nowMillis();
    return _saveHides(ref.read(continueWatchingHidesProvider).hide(id, at: at));
  }

  Future<void> undoHide(int mediaId) => _saveHides(ref.read(continueWatchingHidesProvider).unhide(mediaId));

  /// Marks every episode of these titles watched or unwatched.
  void setAllSeen(Iterable<int> mediaIds, {required bool seen}) {
    for (final id in mediaIds) {
      final episodes = [for (final e in _repo.episodesOf(id)) if (e.seen != seen && e.id != null) e.id!];
      if (episodes.isNotEmpty) _repo.setSeen(episodes, seen);
    }
  }

  /// Pins (or unpins) library titles at the sync clock's time (iOS `AppModel.setPinned(.media)`).
  void setPinned(Iterable<int> mediaIds, bool pinned) =>
      _repo.setPinned(mediaIds, pinned, at: pinClockNow(ref));

  /// Takes the titles out of the library.
  void remove(Iterable<int> mediaIds) {
    for (final id in mediaIds) {
      _repo.setFavorite(id, false);
    }
  }

  /// Applies the categories sheet's result.
  void applyCategories(Map<int, List<int>> changes) {
    changes.forEach(_repo.setCategories);
  }

  /// A new category; null when the name is empty or taken.
  /// [existing] is every media category (names are unique across libraries); a new one joins [section]'s library,
  /// or both when it is null.
  MediaCategoryRecord? createCategory(String name, List<MediaCategoryRecord> existing, {MediaCategorySection? section}) {
    final valid = MediaCategoryNames.validated(name, existing);
    return valid == null ? null : _repo.createCategory(valid, section: section);
  }

  /// Moves a category to one library, or makes it shared by both (null).
  void setCategorySection(int id, MediaCategorySection? section) => _repo.setCategorySection(id, section);

  /// Renames; false when the name is empty or taken.
  bool renameCategory(int id, String name, List<MediaCategoryRecord> existing) {
    final valid = MediaCategoryNames.validated(name, existing, excluding: id);
    if (valid == null) return false;
    _repo.renameCategory(id, valid);
    return true;
  }

  void reorderCategories(List<int> ids) => _repo.reorderCategories(ids);

  void deleteCategory(int id) => _repo.deleteCategory(id);
}

final mediaLibraryActionsProvider = Provider((ref) => MediaLibraryActions(ref));
