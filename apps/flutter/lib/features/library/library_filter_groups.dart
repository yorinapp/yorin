/// J2K's library filter bar groups (`FilterBottomSheet`), ported from iOS `LibraryFilterBar`: each group is a pill of
/// options where tapping one includes it (the first option) or excludes it (the second).
library;

import '../../l10n/l10n.dart';
import 'library_logic.dart';

/// J2K's `FilterBottomSheet.Filters.DEFAULT_ORDER`.
const defaultFilterOrder = 'urdcmbt';

class FilterGroup {
  const FilterGroup(this.key, this.options, this.selected);

  /// u not started / in progress, r unread / read, d downloaded, c completed, m series type, b bookmarked, t tracked.
  final String key;
  final List<String> options;
  final int? selected;

  @override
  bool operator ==(Object other) =>
      other is FilterGroup &&
      other.key == key &&
      other.selected == selected &&
      other.options.length == options.length &&
      [for (var i = 0; i < options.length; i++) options[i] == other.options[i]].every((b) => b);

  @override
  int get hashCode => Object.hash(key, selected, options.length);
}

/// Manga, then the types found in the library, keeping a chosen type even if none are left.
List<SeriesType> _typeOptions(List<SeriesType> seriesTypes, int selected) {
  final types = [SeriesType.manga, ...seriesTypes.where((t) => t != SeriesType.manga)];
  final chosen = SeriesType.fromRaw(selected);
  if (chosen != null && !types.contains(chosen)) types.add(chosen);
  return types;
}

FilterGroup _tri(String key, List<String> options, int state) =>
    FilterGroup(key, options, state >= 1 && state <= 2 ? state - 1 : null);

/// The groups to show, in [order] with active groups moved to the front, as J2K's `reSortViews`.
List<FilterGroup> filterGroups(
  LibraryFilters filters, {
  required List<SeriesType> seriesTypes,
  required bool hasTracking,
  String order = defaultFilterOrder,
  L10n? l10n,
}) {
  final s = l10n ?? currentL10n();
  final keys = <String>[];
  for (final c in (order + defaultFilterOrder).split('')) {
    if (!keys.contains(c) && defaultFilterOrder.contains(c)) keys.add(c);
  }
  final groups = <FilterGroup>[];
  for (final key in keys) {
    switch (key) {
      case 'u':
        groups.add(FilterGroup(
          key,
          [s.libraryFilterNotStarted, s.libraryFilterInProgress],
          filters.unread >= 3 ? filters.unread - 3 : null,
        ));
      case 'm':
        final types = _typeOptions(seriesTypes, filters.mangaType);
        if (types.length > 1 || filters.mangaType != 0) {
          groups.add(FilterGroup(
            key,
            [for (final t in types) t.label(s)],
            () {
              final i = types.indexWhere((t) => t.rawValue == filters.mangaType);
              return i < 0 ? null : i;
            }(),
          ));
        }
      case 't':
        if (hasTracking || filters.tracked != 0) groups.add(_tri(key, [s.libraryFilterTracked, s.libraryFilterNotTracked], filters.tracked));
      case 'r':
        groups.add(_tri(key, [s.libraryFilterUnread, s.libraryFilterRead], filters.unread <= 2 ? filters.unread : 0));
      case 'd':
        groups.add(_tri(key, [s.libraryFilterDownloaded, s.libraryFilterNotDownloaded], filters.downloaded));
      case 'c':
        groups.add(_tri(key, [s.libraryFilterCompleted, s.libraryFilterOngoing], filters.completed));
      case 'b':
        groups.add(_tri(key, [s.libraryFilterBookmarked, s.libraryFilterNotBookmarked], filters.bookmarked));
    }
  }
  return [...groups.where((g) => g.selected != null), ...groups.where((g) => g.selected == null)];
}

/// The filters after a tap on a group: [index] is the chosen option, null when it was turned off.
LibraryFilters applyFilterGroup(String key, int? index, LibraryFilters filters, List<SeriesType> seriesTypes) {
  final value = index == null ? 0 : index + 1;
  switch (key) {
    // Read progress and unread share J2K's `filterUnread`; choosing one resets the other.
    case 'u':
      return filters.copyWith(unread: index == null ? 0 : index + 3);
    case 'r':
      return filters.copyWith(unread: value);
    case 'd':
      return filters.copyWith(downloaded: value);
    case 'c':
      return filters.copyWith(completed: value);
    case 'b':
      return filters.copyWith(bookmarked: value);
    case 't':
      return filters.copyWith(tracked: value);
    case 'm':
      final types = _typeOptions(seriesTypes, filters.mangaType);
      return filters.copyWith(mangaType: index != null && index < types.length ? types[index].rawValue : 0);
  }
  return filters;
}
