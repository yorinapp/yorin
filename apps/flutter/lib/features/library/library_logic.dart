/// J2K's library rules, ported from iOS `LibraryModel.swift` (`LibraryLogic`): filters, sorting and grouping by
/// category, the one-letter category sort codes and the summary line. Pure logic; only the titles' strings come
/// from Flutter's localizations.
library;

import '../../data/db/records.dart';
import '../../domain/library_pins.dart';
import '../../data/db/repositories/manga_repository.dart';
import '../../l10n/l10n.dart';
import 'fuzzy_search.dart';

/// J2K's library sorts; the raw values are the stored `library_sorting_mode`.
enum LibrarySort {
  byTitle(0),
  lastRead(1),
  latestChapter(2),
  unread(3),
  totalChapters(4),
  dateAdded(5),
  dateFetched(6),
  dragAndDrop(7),
  personalScore(8);

  const LibrarySort(this.rawValue);

  final int rawValue;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        byTitle => l10n.librarySortByTitle,
        lastRead => l10n.librarySortLastRead,
        latestChapter => l10n.librarySortLatestChapter,
        unread => l10n.librarySortUnread,
        totalChapters => l10n.librarySortTotalChapters,
        dateAdded => l10n.librarySortDateAdded,
        dateFetched => l10n.librarySortDateFetched,
        dragAndDrop => l10n.librarySortDragAndDrop,
        personalScore => l10n.librarySortPersonalScore,
      };

  /// [label] in the device's language, for code without a [BuildContext]; widgets use `label(context.l10n)`.
  String get title => label(currentL10n());

  static LibrarySort fromRaw(int raw) =>
      LibrarySort.values.firstWhere((s) => s.rawValue == raw, orElse: () => LibrarySort.byTitle);

  /// J2K reverses these so "descending" means newest first by default.
  bool get hasInvertedSort => const {lastRead, dateAdded, latestChapter, dateFetched, personalScore}.contains(this);

  /// The sorts the sort menus offer.
  static List<LibrarySort> get selectable => [for (final s in values) if (s != dragAndDrop) s];
}

/// A sort and its direction, as the library sort or one category's own.
class SortMode {
  const SortMode(this.sort, this.ascending);
  final LibrarySort sort;
  final bool ascending;

  @override
  bool operator ==(Object other) => other is SortMode && other.sort == sort && other.ascending == ascending;
  @override
  int get hashCode => Object.hash(sort, ascending);
}

/// J2K's `Manga.TYPE_*`.
enum SeriesType {
  manga(1),
  manhwa(2),
  manhua(3),
  comic(4),
  webtoon(5);

  const SeriesType(this.rawValue);
  final int rawValue;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        manga => l10n.librarySeriesTypeManga,
        manhwa => l10n.librarySeriesTypeManhwa,
        manhua => l10n.librarySeriesTypeManhua,
        comic => l10n.librarySeriesTypeComic,
        webtoon => l10n.librarySeriesTypeWebtoon,
      };

  /// [label] in the device's language, for code without a [BuildContext]; widgets use `label(context.l10n)`.
  String get title => label(currentL10n());

  static SeriesType? fromRaw(int raw) {
    for (final t in values) {
      if (t.rawValue == raw) return t;
    }
    return null;
  }
}

/// Filter values as J2K stores them: 0 off, 1 include, 2 exclude. [unread] also takes J2K's read-progress values,
/// 3 not started and 4 in progress; [mangaType] is a [SeriesType] raw value.
class LibraryFilters {
  const LibraryFilters({
    this.unread = 0,
    this.completed = 0,
    this.tracked = 0,
    this.downloaded = 0,
    this.bookmarked = 0,
    this.mangaType = 0,
    this.stalled = false,
    this.query = '',
  });

  final int unread;
  final int completed;
  final int tracked;
  final int downloaded;
  final int bookmarked;
  final int mangaType;

  /// Only stalled series.
  final bool stalled;
  final String query;

  /// How many filters are on, for the toolbar badge (the search query is not one).
  int get activeCount =>
      [unread, completed, tracked, downloaded, bookmarked, mangaType].where((v) => v != 0).length + (stalled ? 1 : 0);

  LibraryFilters copyWith({
    int? unread,
    int? completed,
    int? tracked,
    int? downloaded,
    int? bookmarked,
    int? mangaType,
    bool? stalled,
    String? query,
  }) =>
      LibraryFilters(
        unread: unread ?? this.unread,
        completed: completed ?? this.completed,
        tracked: tracked ?? this.tracked,
        downloaded: downloaded ?? this.downloaded,
        bookmarked: bookmarked ?? this.bookmarked,
        mangaType: mangaType ?? this.mangaType,
        stalled: stalled ?? this.stalled,
        query: query ?? this.query,
      );
}

/// What the library knows besides the manga rows.
class LibraryContext {
  const LibraryContext({
    this.trackedIds = const {},
    this.downloadedIds = const {},
    this.sourceNames = const {},
    this.sourceLanguages = const {},
    this.titles = const {},
    this.scores = const {},
    this.englishTitles = const {},
    this.trackTitles = const {},
    this.stalledDays,
    this.now = 0,
  });

  final Set<int> trackedIds;
  final Set<int> downloadedIds;

  /// Source names by source id, for the series type.
  final Map<int, String> sourceNames;

  /// Source language codes by source id, for Android's language badge.
  final Map<int, String> sourceLanguages;

  /// Titles shown where they differ from the stored one ("English titles"), by manga id.
  final Map<int, String> titles;

  /// Personal scores by manga id, for the "Your score" sort.
  final Map<int, int> scores;

  /// The cached English titles, whatever the switch, by manga id: search matches them (iOS `englishTitles`).
  final Map<int, String> englishTitles;

  /// The titles of each series' tracker entries, by manga id: search matches them (iOS `context.tracks`).
  final Map<int, List<String>> trackTitles;

  /// Days unread that make a series stalled; null while stalled series are off.
  final int? stalledDays;
  final Millis now;
}

/// The local source's id, whose manga are always on the device (`LocalSource.sourceID`).
const localSourceId = 0;

/// A category and the series in it.
class LibraryGroup {
  const LibraryGroup(this.category, this.items);
  final CategoryRecord category;
  final List<LibraryManga> items;

  int get id => category.id ?? CategoryRecord.defaultId;
}

abstract final class LibraryLogic {
  /// J2K's default category, which is not stored.
  static const defaultCategory = CategoryRecord(id: CategoryRecord.defaultId, name: 'Default', order: -1);

  /// A category's shown name: [defaultCategory]'s in the app's language, the others as the user named them.
  static String categoryName(CategoryRecord category, {L10n? l10n}) =>
      category.id == CategoryRecord.defaultId && category.name == defaultCategory.name
          ? (l10n ?? currentL10n()).libraryDefaultCategory
          : category.name;

  /// J2K's `Manga.seriesType`: from the genre tags first, then hints in the source name.
  static SeriesType seriesType({String? genre, String sourceName = ''}) {
    final tags = [
      for (final t in (genre ?? '').split(','))
        if (t.trim().isNotEmpty) t.trim().toLowerCase(),
    ];
    final source = sourceName.toLowerCase();
    bool isManhua(String t) => const ['manhua', 'маньхуа', 'cn', 'hk', 'zh-hans', 'zh-hant'].contains(t) || t.startsWith('chinese');
    bool isManhwa(String t) => const ['long strip', 'manhwa', 'манхва', 'kr'].contains(t) || t.startsWith('korean');
    const comicSources = [
      'gunnerkrigg', 'dilbert', 'cyanide', 'xkcd', 'tapas', 'comicextra', 'read comics online', 'readcomiconline', //
    ];
    if (tags.any((t) => const ['manga', 'манга', 'jp'].contains(t) || t.startsWith('japanese'))) {
      return SeriesType.manga;
    }
    if (tags.any((t) => const ['comic', 'комикс', 'en', 'gb'].contains(t) || t.startsWith('english')) ||
        comicSources.any(source.contains)) {
      return SeriesType.comic;
    }
    if (tags.any((t) => t.startsWith('webtoon')) ||
        (source.contains('webtoon') && !tags.any(isManhua) && !tags.any(isManhwa))) {
      return SeriesType.webtoon;
    }
    if (tags.any(isManhua) || source.contains('manhua')) return SeriesType.manhua;
    if (tags.any(isManhwa) || const ['webtoon', 'manhwa', 'toonily'].any(source.contains)) return SeriesType.manhwa;
    return SeriesType.manga;
  }

  static SeriesType seriesTypeOf(LibraryManga item, LibraryContext context) =>
      seriesType(genre: item.manga.genre, sourceName: context.sourceNames[item.manga.source] ?? '');

  /// J2K's `LibraryPresenter.matchesFilters`.
  static List<LibraryManga> filter(List<LibraryManga> items, LibraryFilters filters, [LibraryContext context = const LibraryContext()]) =>
      [for (final item in items) if (matches(item, filters, context)) item];

  static bool matches(LibraryManga item, LibraryFilters filters, LibraryContext context) {
    switch (filters.unread) {
      case 1 when item.unread == 0:
      case 2 when item.unread > 0:
      case 3 when !(item.unread > 0 && item.read == 0):
      case 4 when !(item.unread > 0 && item.read > 0):
        return false;
    }
    if (!_tri(filters.bookmarked, item.bookmarks > 0)) return false;
    final wanted = SeriesType.fromRaw(filters.mangaType);
    if (wanted != null) {
      final type = seriesTypeOf(item, context);
      // Webtoons count as manhwa, as in J2K.
      final accepted = wanted == SeriesType.manhwa ? [SeriesType.manhwa, SeriesType.webtoon] : [wanted];
      if (!accepted.contains(type)) return false;
    }
    final completed = item.manga.status == 2 || item.manga.status == 4;
    if (!_tri(filters.completed, completed) || !_tri(filters.tracked, context.trackedIds.contains(item.id))) {
      return false;
    }
    // Local manga are always on the device.
    final downloaded = item.manga.source == localSourceId || context.downloadedIds.contains(item.id);
    if (!_tri(filters.downloaded, downloaded)) return false;
    return _matchesStalledAndQuery(item, filters, context);
  }

  /// A tri-state filter: off passes everything, include needs the property, exclude needs its absence.
  static bool _tri(int state, bool value) => switch (state) {
        1 => value,
        2 => !value,
        _ => true,
      };

  static bool isStalled(LibraryManga item, {required int days, required Millis now}) {
    if (days <= 0 || item.lastRead <= 0 || item.unread <= 0) return false;
    return now - item.lastRead >= days * 86400000;
  }

  static bool _matchesStalledAndQuery(LibraryManga item, LibraryFilters filters, LibraryContext context) {
    if (filters.stalled) {
      final days = context.stalledDays;
      if (days == null || !isStalled(item, days: days, now: context.now)) return false;
    }
    return filters.query.trim().isEmpty || searchScore(item, filters.query, context) != null;
  }

  /// What a series is searched by (iOS `searchFields`): its title, its English title and alias, its tracker entries'
  /// titles (often another language's name for it), author, artist and genres.
  static List<FuzzyField> searchFields(LibraryManga item, LibraryContext context) {
    final fields = [FuzzyField(item.manga.title, 1)];
    final seen = {FuzzySearch.normalize(item.manga.title)};
    for (final english in [context.englishTitles[item.id], context.titles[item.id]]) {
      if (english != null && seen.add(FuzzySearch.normalize(english))) fields.add(FuzzyField(english, 1));
    }
    for (final track in context.trackTitles[item.id] ?? const <String>[]) {
      if (seen.add(FuzzySearch.normalize(track))) fields.add(FuzzyField(track, 0.95));
    }
    for (final person in [item.manga.author, item.manga.artist]) {
      if (person != null) fields.add(FuzzyField(person, 0.7));
    }
    final genre = item.manga.genre;
    if (genre != null) fields.add(FuzzyField(genre, 0.5, allowsTypos: false));
    return fields;
  }

  /// How well [query] matches [item] (iOS `searchScore`, typo-tolerant), or null when it doesn't.
  static double? searchScore(LibraryManga item, String query, LibraryContext context) =>
      FuzzySearch.score(FuzzyQuery(query), searchFields(item, context));

  /// While searching, each group's matches best first; equal scores keep the group's sort.
  static List<LibraryGroup> ranked(List<LibraryGroup> groups, String query, LibraryContext context) {
    final parsed = FuzzyQuery(query);
    if (parsed.words.isEmpty) return groups;
    return [
      for (final group in groups)
        LibraryGroup(group.category, () {
          final scored = [
            for (var i = 0; i < group.items.length; i++)
              (group.items[i], FuzzySearch.score(parsed, searchFields(group.items[i], context)) ?? 0, i),
          ]..sort((a, b) => a.$2 != b.$2 ? b.$2.compareTo(a.$2) : a.$3.compareTo(b.$3));
          return [for (final s in scored) s.$1];
        }()),
    ];
  }

  /// `scores` holds personal scores by manga id, for the "Your score" sort (unscored last).
  static List<LibraryManga> sort(
    List<LibraryManga> items,
    LibrarySort sort,
    bool ascending, {
    Map<int, int> scores = const {},
    Map<int, String> titles = const {},
  }) {
    String title(LibraryManga m) => (titles[m.id] ?? m.manga.title).toLowerCase();
    int byTitle(LibraryManga a, LibraryManga b) => title(a).compareTo(title(b));
    int Function(LibraryManga, LibraryManga) comparing(num Function(LibraryManga) key) =>
        (a, b) => key(a) == key(b) ? byTitle(a, b) : key(a).compareTo(key(b));
    final increasing = switch (sort) {
      LibrarySort.byTitle || LibrarySort.dragAndDrop => byTitle,
      LibrarySort.lastRead => comparing((m) => m.lastRead),
      LibrarySort.latestChapter => comparing((m) => m.manga.lastUpdate),
      LibrarySort.unread => comparing((m) => m.unread),
      LibrarySort.totalChapters => comparing((m) => m.totalChapters),
      LibrarySort.dateAdded => comparing((m) => m.manga.dateAdded),
      LibrarySort.dateFetched => comparing((m) => m.latestFetch),
      LibrarySort.personalScore => comparing((m) => scores[m.id] ?? 0),
    };
    final sorted = [...items]..sort(increasing);
    // Date sorts are "inverted" in J2K: ascending means newest (largest) first.
    final largestFirst = sort.hasInvertedSort ? ascending : !ascending;
    return largestFirst ? sorted.reversed.toList() : sorted;
  }

  /// J2K's `LibrarySort.catValue`: the index behind each sort's category code letter.
  static int _categoryIndex(LibrarySort sort) => switch (sort) {
        LibrarySort.lastRead => 3,
        LibrarySort.latestChapter => 1,
        LibrarySort.unread => 2,
        _ => sort.rawValue,
      };

  /// J2K's one-letter category sort code: 'a' + 2 x index, plus one when descending; drag and drop is "D".
  static String categorySortCode(SortMode mode) {
    if (mode.sort == LibrarySort.dragAndDrop) return 'D';
    return String.fromCharCode(97 + _categoryIndex(mode.sort) * 2 + (mode.ascending ? 0 : 1));
  }

  /// The sort a category's `manga_order` names, or null when it holds a manual order or nothing.
  static SortMode? categorySort(String code) {
    if (code.length != 1) return null;
    if (code == 'D') return const SortMode(LibrarySort.dragAndDrop, true);
    final value = code.codeUnitAt(0) - 97;
    if (value < 0) return null;
    for (final sort in LibrarySort.values) {
      if (sort != LibrarySort.dragAndDrop && _categoryIndex(sort) == value ~/ 2) {
        return SortMode(sort, value % 2 == 0);
      }
    }
    return null;
  }

  static SortMode sortModeOf(CategoryRecord category, {required SortMode fallback, required String defaultCode}) {
    final code = (category.id ?? CategoryRecord.defaultId) == CategoryRecord.defaultId ? defaultCode : category.mangaOrder;
    return categorySort(code) ?? fallback;
  }

  /// Each group's manga in the category's own sort, or [fallback] (the library sort) when it has none.
  static List<LibraryGroup> sorted(
    List<LibraryGroup> groups, {
    required SortMode fallback,
    required String defaultCode,
    Map<int, int> scores = const {},
    Map<int, String> titles = const {},
  }) =>
      [
        for (final group in groups)
          () {
            final mode = sortModeOf(group.category, fallback: fallback, defaultCode: defaultCode);
            return LibraryGroup(group.category, sort(group.items, mode.sort, mode.ascending, scores: scores, titles: titles));
          }(),
      ];

  /// Every group with its pinned titles first (most recently pinned first), whatever the sort; unpinned titles keep
  /// the active order. Runs after the sort, the filters and the search (iOS `LibraryLogic.pinnedFirst`).
  static List<LibraryGroup> pinnedFirst(List<LibraryGroup> groups) => [
        for (final group in groups)
          LibraryGroup(group.category, LibraryPins.pinnedFirst(group.items, (i) => i.pinnedAt)),
      ];

  /// One group per category in order, plus Default for manga without a category. Empty categories still show, as
  /// in J2K; Default only shows when it has manga or no categories exist.
  static List<LibraryGroup> group(List<LibraryManga> items, List<CategoryRecord> categories) {
    final uncategorized = [for (final i in items) if (i.categoryIds.isEmpty) i];
    return [
      if (uncategorized.isNotEmpty || categories.isEmpty) LibraryGroup(defaultCategory, uncategorized),
      for (final category in categories)
        if (category.id != null)
          LibraryGroup(category, [for (final i in items) if (i.categoryIds.contains(category.id)) i]),
    ];
  }

  /// The series types present in the library besides manga, for J2K's series type filter.
  static List<SeriesType> seriesTypes(List<LibraryManga> items, LibraryContext context) {
    final present = {
      for (final item in items)
        () {
          final type = seriesTypeOf(item, context);
          return type == SeriesType.webtoon ? SeriesType.manhwa : type;
        }(),
    };
    return [for (final t in [SeriesType.manhwa, SeriesType.manhua, SeriesType.comic]) if (present.contains(t)) t];
  }

  /// Started manga with chapters left, most recently read first.
  static List<LibraryManga> reading(List<LibraryManga> items, {int limit = 12}) =>
      ([for (final i in items) if (i.lastRead > 0 && i.unread > 0) i]..sort((a, b) => b.lastRead.compareTo(a.lastRead)))
          .take(limit)
          .toList();

  /// "35 series · 11 unread".
  static String summary(List<LibraryManga> items, {L10n? l10n}) {
    final s = l10n ?? currentL10n();
    final unread = items.fold<int>(0, (sum, i) => sum + i.unread);
    return unread == 0 ? s.librarySummaryCaughtUp(items.length) : s.librarySummaryUnread(items.length, unread);
  }

  /// "1 chapter left".
  static String chaptersLeft(int unread, {L10n? l10n}) => (l10n ?? currentL10n()).libraryChaptersLeft(unread);
}

extension LibraryMangaFraction on LibraryManga {
  /// How much of the manga has been read, 0 to 1.
  double get readFraction => totalChapters > 0 ? read / totalChapters : 0;
}

/// A tracker status as a cover badge, the same across trackers (iOS `TrackStatusBadge`). The order ranks which wins
/// when trackers disagree: the more settled status.
enum TrackStatusBadge {
  planToRead,
  reading,
  onHold,
  dropped,
  completed;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        planToRead => l10n.libraryTrackStatusPlanToRead,
        reading => l10n.libraryTrackStatusReading,
        onHold => l10n.libraryTrackStatusOnHold,
        dropped => l10n.libraryTrackStatusDropped,
        completed => l10n.libraryTrackStatusCompleted,
      };

  /// [label] in the device's language, for code without a [BuildContext]; widgets use `label(context.l10n)`.
  String get title => label(currentL10n());

  /// Reading is what a library mostly is; marking it on every cover would be noise.
  bool get isShownOnCovers => this != reading;

  /// A tracker's stored status as a badge; each tracker numbers its statuses its own way (MangaUpdates 7,
  /// MyAnimeList 1, Kitsu 3; the others share AniList's numbering).
  static TrackStatusBadge? from({required int syncId, required int status}) => switch (syncId) {
        7 => const {0: reading, 1: planToRead, 2: completed, 3: dropped, 4: onHold}[status],
        1 => const {1: reading, 2: completed, 3: onHold, 4: dropped, 6: planToRead, 7: reading}[status],
        3 => const {1: reading, 2: completed, 3: onHold, 4: dropped, 5: planToRead}[status],
        _ => const {1: reading, 2: completed, 3: onHold, 4: dropped, 5: planToRead, 6: reading}[status],
      };

  /// The badge for a series' tracker entries, as `(syncId, status)` pairs: the most settled status among them.
  static TrackStatusBadge? summary(Iterable<(int, int)> tracks) {
    TrackStatusBadge? best;
    for (final (syncId, status) in tracks) {
      final badge = from(syncId: syncId, status: status);
      if (badge != null && (best == null || badge.index > best.index)) best = badge;
    }
    return best;
  }
}
