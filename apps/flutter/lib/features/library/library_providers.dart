/// The Library screen's state: search, the filter bar, selection, the visible groups and the batch actions.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../data/db/repositories/manga_repository.dart';
import '../../data/db/repositories/track_repository.dart' show LibraryTrack;
import '../../data/tracking/tracking_manager.dart' show trackingManagerProvider;
import '../../sources/manga_source.dart';
import '../habits/personal_store.dart' show SeriesKey, personalProvider;
import 'library_logic.dart';
import 'library_modes.dart' show modeProvider;
import 'library_pinning.dart';
import 'library_settings.dart';

/// The text in the search field. iOS keeps it in the Library view's `@State`, which `RootView` rebuilds per mode
/// (`.id(mode)`), so a mode switch clears it.
class LibraryQueryNotifier extends Notifier<String> {
  @override
  String build() {
    ref.watch(modeProvider.select((s) => s.mode));
    return '';
  }

  void set(String value) => state = value;
}

final libraryQueryProvider = NotifierProvider<LibraryQueryNotifier, String>(LibraryQueryNotifier.new);

/// J2K's filter bar under the toolbar. It starts open when filters are on, as J2K's does, and again after a mode
/// switch (iOS `showingFilters` is view state, reset by the per-mode rebuild).
class FilterBarOpenNotifier extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(modeProvider.select((s) => s.mode));
    return ref.read(librarySettingsProvider).filters.activeCount > 0;
  }

  void toggle() => state = !state;
}

final libraryFilterBarOpenProvider = NotifierProvider<FilterBarOpenNotifier, bool>(FilterBarOpenNotifier.new);

/// Manga ids that have chapters on disk. Downloads (P8) override this; none until then.
final libraryDownloadedIdsProvider = Provider<Set<int>>((ref) => const {});

/// Every library series' tracker entries, by manga id (iOS `database.libraryTracks()`), for the status badges.
final libraryTracksByIdProvider = Provider<Map<int, List<LibraryTrack>>>(
  (ref) => ref.watch(libraryTracksProvider).value ?? const {},
);

/// Manga ids with a tracker entry (iOS `database.trackedMangaIDs()`), for the Tracked filter and smart rules.
final libraryTrackedIdsProvider = Provider<Set<int>>((ref) => ref.watch(libraryTracksByIdProvider).keys.toSet());

/// Personal scores by manga id, for the "Your score" sort (iOS `PersonalStore.scores(for:)`).
final libraryScoresProvider = Provider<Map<int, int>>((ref) {
  final ratings = ref.watch(personalProvider.select((p) => p.ratings));
  if (ratings.isEmpty) return const {};
  final items = ref.watch(libraryProvider).value ?? const <LibraryManga>[];
  return {
    for (final item in items)
      item.id: ?ratings[SeriesKey.manga(item.manga).rawValue]?.score,
  };
});

/// Titles shown where they differ from the stored one ("English titles"), by manga id. Overridable.
final libraryDisplayTitlesProvider = Provider<Map<int, String>>((ref) => const {});

/// Category ids switched off under "Show in library" (empty = all shown). Overridable.
final libraryHiddenCategoriesProvider = Provider<Set<int>>((ref) => const {});

final libraryContextProvider = Provider<LibraryContext>((ref) {
  final items = ref.watch(libraryProvider).value ?? const <LibraryManga>[];
  final settings = ref.watch(librarySettingsProvider);
  final names = <int, String>{};
  final languages = <int, String>{};
  for (final id in {for (final i in items) i.manga.source}) {
    final source = ref.watch(sourceByIdProvider(id));
    if (source != null) {
      names[id] = source.name;
      languages[id] = source.lang;
    }
  }
  return LibraryContext(
    trackedIds: ref.watch(libraryTrackedIdsProvider),
    downloadedIds: ref.watch(libraryDownloadedIdsProvider),
    sourceNames: names,
    sourceLanguages: languages,
    titles: ref.watch(libraryDisplayTitlesProvider),
    scores: ref.watch(libraryScoresProvider),
    trackTitles: {
      for (final MapEntry(:key, :value) in ref.watch(libraryTracksByIdProvider).entries)
        key: [for (final t in value) if (t.title.isNotEmpty) t.title],
    },
    stalledDays: settings.stalledDays > 0 ? settings.stalledDays : null,
    now: nowMillis(),
  );
});

/// Series types present in the library besides manga, for the filter bar.
final librarySeriesTypesProvider = Provider<List<SeriesType>>((ref) =>
    LibraryLogic.seriesTypes(ref.watch(libraryProvider).value ?? const [], ref.watch(libraryContextProvider)));

/// The smart categories' groups for the filtered, searched [visible] series (negative ids), and the stored groups
/// without Default when they cover it (iOS `LibraryModel.groups`). It runs inside [libraryGroupsProvider], so what
/// it watches through [Ref] rebuilds the groups.
typedef LibraryGroupsDecorator = ({List<LibraryGroup> stored, List<LibraryGroup> smart}) Function(
  Ref ref,
  List<LibraryGroup> stored,
  List<LibraryManga> visible,
);

final libraryGroupsDecoratorProvider = Provider<LibraryGroupsDecorator?>((ref) => null);

/// The categories shown, with the filters and search applied and each sorted (iOS `LibraryModel.groups`): the stored
/// categories then the smart ones, without those switched off under "Show in library" (all of them showing when
/// every one is off), each in its own sort.
final libraryGroupsProvider = Provider<List<LibraryGroup>>((ref) => ref.watch(_libraryGroupsFamily(true)));

/// [libraryGroupsProvider] without "Show in library" applied: a sidebar's single-category page (iOS
/// `hidingCategories: categoryID == nil`).
final libraryGroupsUnhiddenProvider = Provider<List<LibraryGroup>>((ref) => ref.watch(_libraryGroupsFamily(false)));

final _libraryGroupsFamily = Provider.family<List<LibraryGroup>, bool>((ref, hiding) {
  final items = ref.watch(libraryProvider).value ?? const <LibraryManga>[];
  final categories = ref.watch(categoriesProvider).value ?? const <CategoryRecord>[];
  final settings = ref.watch(librarySettingsProvider);
  final query = ref.watch(libraryQueryProvider);
  final context = ref.watch(libraryContextProvider);
  final hidden = hiding ? ref.watch(libraryHiddenCategoriesProvider) : const <int>{};

  final visible = LibraryLogic.filter(items, settings.filters.copyWith(query: query), context);
  var stored = LibraryLogic.group(visible, categories);
  var smart = const <LibraryGroup>[];
  final decorate = ref.watch(libraryGroupsDecoratorProvider);
  if (decorate != null) (:stored, :smart) = decorate(ref, stored, visible);
  final all = [...stored, ...smart];
  final shown = [for (final g in all) if (!hidden.contains(g.id)) g];
  final sorted = LibraryLogic.sorted(
    shown.isEmpty ? all : shown,
    fallback: settings.sortMode,
    defaultCode: settings.defaultSort,
    scores: context.scores,
    titles: context.titles,
  );
  return LibraryLogic.pinnedFirst(query.trim().isEmpty ? sorted : LibraryLogic.ranked(sorted, query, context));
});

/// Stores a smart category's own sort code (iOS `SmartCategoryStore.setSort(_:groupID:)`); the smart categories
/// supply it.
final librarySmartSortWriterProvider = Provider<void Function(int groupId, String code)?>((ref) => null);

/// Clears every smart category's own sort, for "reset sorts".
final librarySmartSortResetProvider = Provider<void Function()?>((ref) => null);

/// The category selected in the one-at-a-time layouts (Tabs, Title only); null until picked.
class SingleCategoryNotifier extends Notifier<int?> {
  @override
  int? build() => null;
  void select(int? id) => state = id;
}

final singleCategoryProvider = NotifierProvider<SingleCategoryNotifier, int?>(SingleCategoryNotifier.new);

/// The selected category among [ids] (iOS `LibraryCategoryPaging.selection`): the chosen one while it exists. One
/// that disappeared (hidden, deleted, Default covered by smart categories) moves to the next category in [previous]
/// that is still there, else the one before; no selection, or one never seen, is the first.
int? selectedCategory(int? chosen, List<int> ids, {List<int> previous = const []}) {
  if (ids.isEmpty) return null;
  if (chosen == null) return ids.first;
  if (ids.contains(chosen)) return chosen;
  final old = previous.indexOf(chosen);
  if (old < 0) return ids.first;
  for (final id in previous.skip(old + 1)) {
    if (ids.contains(id)) return id;
  }
  for (final id in previous.take(old).toList().reversed) {
    if (ids.contains(id)) return id;
  }
  return ids.first;
}

/// The category [step] away from [id] in [ids], or null at the ends.
int? neighborCategory(int id, List<int> ids, int step) {
  final i = ids.indexOf(id);
  if (i < 0) return null;
  final j = i + step;
  return j >= 0 && j < ids.length ? ids[j] : null;
}

/// Multi-select mode and its ids.
class LibrarySelection {
  const LibrarySelection({this.active = false, this.ids = const {}});
  final bool active;
  final Set<int> ids;
}

class LibrarySelectionNotifier extends Notifier<LibrarySelection> {
  /// Ends with a mode switch: iOS rebuilds the Library per mode, so its `selecting` state starts over.
  @override
  LibrarySelection build() {
    ref.watch(modeProvider.select((s) => s.mode));
    return const LibrarySelection();
  }


  void begin([int? id]) => state = LibrarySelection(active: true, ids: {?id});
  void end() => state = const LibrarySelection();

  void toggle(int id) {
    final next = {...state.ids};
    next.contains(id) ? next.remove(id) : next.add(id);
    state = LibrarySelection(active: true, ids: next);
  }

  void setAll(Set<int> ids) => state = LibrarySelection(active: true, ids: ids);

  /// Android "Select inverse": what was not selected of [all] becomes the selection.
  void invert(Set<int> all) => state = LibrarySelection(active: true, ids: all.difference(state.ids));
}

final librarySelectionProvider = NotifierProvider<LibrarySelectionNotifier, LibrarySelection>(LibrarySelectionNotifier.new);

/// Batch and single-series actions of the Library, over the repositories.
class LibraryActions {
  LibraryActions(this.ref);
  final Ref ref;

  /// Takes series out of the library; the mode counts follow the library itself.
  void remove(Iterable<int> mangaIds) {
    final repo = ref.read(mangaRepositoryProvider);
    for (final id in mangaIds) {
      repo.setFavorite(id, false);
    }
  }

  /// Marks every chapter of the series read or unread; marking read also tells the trackers (iOS
  /// `markSelection(read:)` with `tracking.chaptersMarkedRead`).
  void setRead(Iterable<int> mangaIds, bool read) {
    final chapters = ref.read(chapterRepositoryProvider);
    final byManga = chapters.chaptersOfMany(mangaIds.toList());
    final ids = [for (final list in byManga.values) for (final c in list) ?c.id];
    if (ids.isNotEmpty) chapters.setRead(ids, read);
    if (read) {
      final all = [for (final list in byManga.values) ...list];
      if (all.isNotEmpty) ref.read(trackingManagerProvider.notifier).chaptersMarkedRead(all);
    }
  }

  /// Pins (or unpins) library series at the sync clock's time: device time plus the server offset when signed in
  /// (iOS `AppModel.setPinned`).
  void setPinned(Iterable<int> mangaIds, bool pinned) {
    ref.read(mangaRepositoryProvider).setPinned(mangaIds, pinned, at: pinClockNow(ref));
  }

  void move(Iterable<int> mangaIds, List<int> categoryIds) =>
      ref.read(categoryRepositoryProvider).setCategories(mangaIds.toList(), categoryIds);

  /// A category's own sort, picked from its header: picking the current sort flips the direction. The default
  /// category's code is not stored in the database, so it goes to the settings.
  void setCategorySort(CategoryRecord category, LibrarySort sort) {
    final settings = ref.read(librarySettingsProvider);
    final current = LibraryLogic.sortModeOf(category, fallback: settings.sortMode, defaultCode: settings.defaultSort);
    final code = LibraryLogic.categorySortCode(SortMode(sort, current.sort == sort ? !current.ascending : true));
    final id = category.id ?? CategoryRecord.defaultId;
    if (id < 0) {
      ref.read(librarySmartSortWriterProvider)?.call(id, code);
    } else if (id == CategoryRecord.defaultId) {
      ref.read(librarySettingsProvider.notifier).setDefaultSort(code);
    } else {
      ref.read(categoryRepositoryProvider).setSort(id, code);
    }
  }

  /// The library sort applies to every category again (J2K sorting "all" categories).
  void resetCategorySorts() {
    ref.read(librarySettingsProvider.notifier).setDefaultSort('');
    ref.read(librarySmartSortResetProvider)?.call();
    ref.read(categoryRepositoryProvider).clearSorts();
  }
}

final libraryActionsProvider = Provider((ref) => LibraryActions(ref));
