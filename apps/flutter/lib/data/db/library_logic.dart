/// J2K's library rules (`LibraryPresenter`) as iOS `Library/LibraryModel.swift` (`LibraryLogic`) and
/// `LibraryInsights.swift` apply them to [LibraryManga] rows: filters, sorting, category sort codes and grouping by
/// category. Pure functions over the library query, so the Library screen and widgets share them. The search query
/// itself is matched by the caller (iOS uses its fuzzy search), passed in as [LibraryContext.queryMatches].
/// No Flutter imports.
library;

import 'records.dart';
import 'repositories/manga_repository.dart';
import 'repositories/track_repository.dart';

/// The library sort (iOS `LibrarySort`, J2K's `LibrarySort`); [code] is the stored preference value.
enum LibrarySort {
  title(0, 'Title'),
  lastRead(1, 'Last read'),
  latestChapter(2, 'Latest chapter'),
  unread(3, 'Unread'),
  totalChapters(4, 'Total chapters'),
  dateAdded(5, 'Date added'),
  dateFetched(6, 'Date fetched'),
  dragAndDrop(7, 'Drag & drop'),
  personalScore(8, 'Your score');

  const LibrarySort(this.code, this.label);
  final int code;
  final String label;

  static LibrarySort fromCode(int? code) =>
      LibrarySort.values.firstWhere((s) => s.code == code, orElse: () => LibrarySort.title);

  /// J2K reverses these so "descending" means newest first by default.
  bool get hasInvertedSort => const {
        LibrarySort.lastRead,
        LibrarySort.dateAdded,
        LibrarySort.latestChapter,
        LibrarySort.dateFetched,
        LibrarySort.personalScore,
      }.contains(this);

  /// J2K's `LibrarySort.catValue`: the index behind each sort's category code letter.
  int get _categoryIndex => switch (this) {
        LibrarySort.lastRead => 3,
        LibrarySort.latestChapter => 1,
        LibrarySort.unread => 2,
        _ => code,
      };
}

/// A sort and its direction, as the library sort or one category's own.
class LibrarySortMode {
  const LibrarySortMode(this.sort, {this.ascending = true});

  final LibrarySort sort;
  final bool ascending;

  @override
  bool operator ==(Object other) => other is LibrarySortMode && other.sort == sort && other.ascending == ascending;

  @override
  int get hashCode => Object.hash(sort, ascending);

  @override
  String toString() => 'LibrarySortMode($sort, ascending: $ascending)';
}

/// J2K's `Manga.TYPE_*`.
enum SeriesType {
  manga(1, 'Manga'),
  manhwa(2, 'Manhwa'),
  manhua(3, 'Manhua'),
  comic(4, 'Comic'),
  webtoon(5, 'Webtoon');

  const SeriesType(this.code, this.title);
  final int code;
  final String title;

  static SeriesType? fromCode(int code) {
    for (final t in SeriesType.values) {
      if (t.code == code) return t;
    }
    return null;
  }
}

/// Filter values as J2K stores them: 0 off, 1 include, 2 exclude. [unread] also takes J2K's read-progress values,
/// 3 not started and 4 in progress; [mangaType] is a [SeriesType] code.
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

  /// Only stalled series ([LibraryLogic.isStalled]).
  final bool stalled;
  final String query;

  /// How many filters are on, for the toolbar badge (the search query is not one).
  int get activeCount =>
      [unread, completed, tracked, downloaded, bookmarked, mangaType].where((v) => v != 0).length + (stalled ? 1 : 0);
}

/// What the library knows besides the manga rows: tracked and downloaded manga, source names for series types,
/// tracker entries, and the stalled rule.
class LibraryContext {
  const LibraryContext({
    this.trackedIds = const {},
    this.downloadedIds = const {},
    this.sourceNames = const {},
    this.tracks = const {},
    this.englishTitles = const {},
    this.stalledDays,
    this.now = 0,
    this.queryMatches,
  });

  final Set<int> trackedIds;
  final Set<int> downloadedIds;
  final Map<int, String> sourceNames;
  final Map<int, List<LibraryTrack>> tracks;

  /// Cached English titles by manga id, so search finds either name.
  final Map<int, String> englishTitles;

  /// Days unread that make a series stalled; null while stalled series are off.
  final int? stalledDays;
  final Millis now;

  /// Whether a series matches the search query (iOS fuzzy search over title, English title, tracker titles, author,
  /// artist and genres). Null: a plain case-insensitive substring match over those fields.
  final bool Function(LibraryManga item, String query)? queryMatches;
}

/// One library section: a category and its manga.
class LibraryGroup {
  const LibraryGroup(this.category, this.items);

  final CategoryRecord category;
  final List<LibraryManga> items;

  int get id => category.id ?? CategoryRecord.defaultId;
}

abstract final class LibraryLogic {
  /// J2K's local source id: local manga are always on the device.
  static const localSourceId = 0;

  /// J2K's default category, which is not stored.
  static const defaultCategory = CategoryRecord(id: CategoryRecord.defaultId, name: 'Default', order: -1);

  /// J2K's `Manga.seriesType`: from the genre tags first, then hints in the source name.
  static SeriesType seriesType(String? genre, String sourceName) {
    final tags = [
      for (final t in (genre ?? '').split(','))
        if (t.trim().isNotEmpty) t.trim().toLowerCase(),
    ];
    final source = sourceName.toLowerCase();
    bool isManhua(String t) => const ['manhua', 'маньхуа', 'cn', 'hk', 'zh-hans', 'zh-hant'].contains(t) ||
        t.startsWith('chinese');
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
      seriesType(item.manga.genre, context.sourceNames[item.manga.source] ?? '');

  /// The series types present in the library besides manga, for J2K's series type filter.
  static List<SeriesType> presentTypes(List<LibraryManga> items, LibraryContext context) {
    final present = {for (final i in items) seriesTypeOf(i, context)};
    if (present.contains(SeriesType.webtoon)) present.add(SeriesType.manhwa);
    return [SeriesType.manhwa, SeriesType.manhua, SeriesType.comic].where(present.contains).toList();
  }

  /// Unread for at least the given days while it has unread chapters and was read before.
  static bool isStalled(LibraryManga item, int days, Millis now) {
    if (days <= 0 || item.lastRead <= 0 || item.unread <= 0) return false;
    return now - item.lastRead >= days * 86400000;
  }

  /// J2K's `LibraryPresenter.matchesFilters`.
  static List<LibraryManga> filter(
    List<LibraryManga> items,
    LibraryFilters filters, [
    LibraryContext context = const LibraryContext(),
  ]) =>
      [for (final i in items) if (matches(i, filters, context)) i];

  static bool matches(LibraryManga item, LibraryFilters filters, LibraryContext context) {
    switch (filters.unread) {
      case 1 when item.unread == 0:
        return false;
      case 2 when item.unread > 0:
        return false;
      case 3 when !(item.unread > 0 && item.read == 0):
        return false;
      case 4 when !(item.unread > 0 && item.read > 0):
        return false;
    }
    if (!_tri(filters.bookmarked, item.bookmarks > 0)) return false;
    final wanted = SeriesType.fromCode(filters.mangaType);
    if (wanted != null) {
      final type = seriesTypeOf(item, context);
      // Webtoons count as manhwa, as in J2K.
      final accepted = wanted == SeriesType.manhwa ? const [SeriesType.manhwa, SeriesType.webtoon] : [wanted];
      if (!accepted.contains(type)) return false;
    }
    final completed = item.manga.status == 2 || item.manga.status == 4;
    if (!_tri(filters.completed, completed) || !_tri(filters.tracked, context.trackedIds.contains(item.id))) {
      return false;
    }
    final downloaded = item.manga.source == localSourceId || context.downloadedIds.contains(item.id);
    if (!_tri(filters.downloaded, downloaded)) return false;
    if (filters.stalled) {
      final days = context.stalledDays;
      if (days == null || !isStalled(item, days, context.now)) return false;
    }
    return filters.query.isEmpty || matchesQuery(item, filters.query, context);
  }

  /// The search query: the caller's matcher, else a case-insensitive substring of the title, English title, tracker
  /// titles, author, artist or genres.
  static bool matchesQuery(LibraryManga item, String query, LibraryContext context) {
    final matcher = context.queryMatches;
    if (matcher != null) return matcher(item, query);
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final fields = [
      item.manga.title,
      context.englishTitles[item.id] ?? '',
      for (final t in context.tracks[item.id] ?? const <LibraryTrack>[]) t.title,
      item.manga.author ?? '',
      item.manga.artist ?? '',
      item.manga.genre ?? '',
    ];
    return fields.any((f) => f.toLowerCase().contains(q));
  }

  /// A tri-state filter: off passes everything, include needs the property, exclude needs its absence.
  static bool _tri(int state, bool value) => switch (state) {
        1 => value,
        2 => !value,
        _ => true,
      };

  /// Sorts [items]. [scores] holds personal scores by manga id, for the "Your score" sort (unscored last); [titles]
  /// the title shown (the English one where "English titles" puts it). Ties fall back to the title.
  static List<LibraryManga> sort(
    List<LibraryManga> items,
    LibrarySort sort, {
    required bool ascending,
    Map<int, int> scores = const {},
    Map<int, String> titles = const {},
  }) {
    int titleOrder(LibraryManga a, LibraryManga b) =>
        (titles[a.id] ?? a.manga.title).toLowerCase().compareTo((titles[b.id] ?? b.manga.title).toLowerCase());
    int Function(LibraryManga, LibraryManga) by(int Function(LibraryManga) key) => (a, b) {
          final ka = key(a);
          final kb = key(b);
          return ka == kb ? titleOrder(a, b) : ka.compareTo(kb);
        };
    final increasing = switch (sort) {
      LibrarySort.title || LibrarySort.dragAndDrop => titleOrder,
      LibrarySort.lastRead => by((i) => i.lastRead),
      LibrarySort.latestChapter => by((i) => i.manga.lastUpdate),
      LibrarySort.unread => by((i) => i.unread),
      LibrarySort.totalChapters => by((i) => i.totalChapters),
      LibrarySort.dateAdded => by((i) => i.manga.dateAdded),
      LibrarySort.dateFetched => by((i) => i.latestFetch),
      LibrarySort.personalScore => by((i) => scores[i.id] ?? 0),
    };
    final sorted = [...items]..sort(increasing);
    // Date sorts are "inverted" in J2K: ascending means newest (largest) first.
    final largestFirst = sort.hasInvertedSort ? ascending : !ascending;
    return largestFirst ? sorted.reversed.toList() : sorted;
  }

  /// J2K's one-letter category sort code (`categoryValue` / `categoryValueDescending`): 'a' + 2 × index, plus one when
  /// descending; drag and drop is "D".
  static String categorySortCode(LibrarySortMode mode) {
    if (mode.sort == LibrarySort.dragAndDrop) return 'D';
    return String.fromCharCode(97 + mode.sort._categoryIndex * 2 + (mode.ascending ? 0 : 1));
  }

  /// The sort a category's `manga_order` names, or null when it holds a manual order or nothing.
  static LibrarySortMode? categorySort(String code) {
    if (code.length != 1) return null;
    if (code == 'D') return const LibrarySortMode(LibrarySort.dragAndDrop);
    final value = code.codeUnitAt(0) - 97;
    if (value < 0) return null;
    for (final sort in LibrarySort.values) {
      if (sort._categoryIndex == value ~/ 2 && sort != LibrarySort.dragAndDrop) {
        return LibrarySortMode(sort, ascending: value.isEven);
      }
    }
    return null;
  }

  /// A category's own sort, or [fallback] (the library sort). [defaultCode] is the default category's code, which
  /// J2K keeps in preferences.
  static LibrarySortMode sortModeOf(CategoryRecord category, LibrarySortMode fallback, String defaultCode) {
    final code = category.id == CategoryRecord.defaultId ? defaultCode : category.mangaOrder;
    return categorySort(code) ?? fallback;
  }

  /// Each group's manga in the category's own sort, or [fallback] when it has none.
  static List<LibraryGroup> sorted(
    List<LibraryGroup> groups, {
    required LibrarySortMode fallback,
    required String defaultCode,
    Map<int, int> scores = const {},
    Map<int, String> titles = const {},
  }) =>
      [
        for (final g in groups)
          () {
            final mode = sortModeOf(g.category, fallback, defaultCode);
            return LibraryGroup(
              g.category,
              sort(g.items, mode.sort, ascending: mode.ascending, scores: scores, titles: titles),
            );
          }(),
      ];

  /// One group per category in order, plus Default for manga without a category. Empty categories still show, as in
  /// J2K; Default only shows when it has manga or no categories exist.
  static List<LibraryGroup> group(List<LibraryManga> items, List<CategoryRecord> categories) {
    final groups = <LibraryGroup>[];
    final uncategorized = items.where((i) => i.categoryIds.isEmpty).toList();
    if (uncategorized.isNotEmpty || categories.isEmpty) groups.add(LibraryGroup(defaultCategory, uncategorized));
    for (final category in categories) {
      final id = category.id;
      if (id == null) continue;
      groups.add(LibraryGroup(category, items.where((i) => i.categoryIds.contains(id)).toList()));
    }
    return groups;
  }
}
