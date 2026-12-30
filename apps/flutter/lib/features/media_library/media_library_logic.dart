/// The pure rules of the Anime and Movies & TV library (iOS `MediaLibraryLogic.swift`, `MediaLibraryCategories.swift`):
/// what a cell needs, the status categories, the tabs, the sorts, the three-state category sheet and the hides of
/// Continue watching. No Flutter, so the rules are unit tested.
library;

import 'dart:convert';

import '../../data/db/media_records.dart';
import '../../data/db/repositories/media_repository.dart';
import '../library/library_filter_groups.dart' show FilterGroup;
import '../../l10n/l10n.dart';

/// What a media library cell needs, mapped from [LibraryMedia] so grouping is testable without a database.
class MediaLibraryItem {
  const MediaLibraryItem({
    required this.id,
    required this.title,
    this.kind = MediaKind.anime,
    this.sourceId = 1,
    this.url = '',
    this.coverUrl,
    this.seen = 0,
    this.unseen = 0,
    this.total = 0,
    this.lastSeen = 0,
    this.latestFetch = 0,
    this.dateAdded = 0,
    this.categoryIds = const [],
    this.newEpisodes = 0,
    this.seasonBadge,
    this.groupedIds = const [],
    this.status = 0,
    this.pinnedAt = 0,
  });

  factory MediaLibraryItem.fromLibrary(LibraryMedia entry) => MediaLibraryItem(
    id: entry.media.id ?? 0,
    title: entry.media.title,
    kind: entry.media.kind,
    sourceId: entry.media.sourceId,
    url: entry.media.url,
    coverUrl: entry.media.thumbnailUrl,
    seen: entry.seen,
    unseen: entry.unseen,
    total: entry.totalEpisodes,
    lastSeen: entry.lastSeen,
    latestFetch: entry.latestFetch,
    dateAdded: entry.media.dateAdded,
    categoryIds: entry.categoryIds,
    newEpisodes: entry.newEpisodes,
    status: entry.media.status,
    pinnedAt: entry.pinnedAt,
  );

  final int id;
  final String title;
  final MediaKind kind;
  final int sourceId;
  final String url;
  final String? coverUrl;
  final int seen;
  final int unseen;
  final int total;
  final int lastSeen;
  final int latestFetch;
  final int dateAdded;
  final List<int> categoryIds;

  /// Unseen episodes fetched after the last watch and after adding (never a first sync): the "new" badge.
  final int newEpisodes;

  /// "Continue S2 · E5" on a franchise card (Group anime seasons).
  final String? seasonBadge;

  /// The library entries a franchise card stands for, itself included; empty when not grouped.
  final List<int> groupedIds;

  /// The publishing status, as manga's (Mihon `SManga`): 1 ongoing, 2 completed, 4 publishing finished.
  final int status;

  /// When it was pinned to the top of the library, in ms; 0 = not pinned. A franchise card takes its newest member's.
  final int pinnedAt;

  /// The library rows a pin on this card changes: the franchise's members, or the title itself.
  List<int> get pinIds => groupedIds.isEmpty ? [id] : groupedIds;

  /// Finished airing (the Completed filter).
  bool get isCompleted => status == 2 || status == 4;

  /// This entry as a franchise card: the summed new-episode count, the members and the season badge.
  MediaLibraryItem asFranchiseCard({
    required int newEpisodes,
    required List<int> groupedIds,
    String? seasonBadge,
    int? pinnedAt,
  }) => MediaLibraryItem(
    id: id,
    title: title,
    kind: kind,
    sourceId: sourceId,
    url: url,
    coverUrl: coverUrl,
    seen: seen,
    unseen: unseen,
    total: total,
    lastSeen: lastSeen,
    latestFetch: latestFetch,
    dateAdded: dateAdded,
    categoryIds: categoryIds,
    newEpisodes: newEpisodes,
    seasonBadge: seasonBadge ?? this.seasonBadge,
    groupedIds: groupedIds,
    status: status,
    pinnedAt: pinnedAt ?? this.pinnedAt,
  );

  /// This entry under another title (the one "English titles" picks, iOS `currentItems`).
  MediaLibraryItem withTitle(String title) => title == this.title
      ? this
      : MediaLibraryItem(
          id: id,
          title: title,
          kind: kind,
          sourceId: sourceId,
          url: url,
          coverUrl: coverUrl,
          seen: seen,
          unseen: unseen,
          total: total,
          lastSeen: lastSeen,
          latestFetch: latestFetch,
          dateAdded: dateAdded,
          categoryIds: categoryIds,
          newEpisodes: newEpisodes,
          seasonBadge: seasonBadge,
          groupedIds: groupedIds,
          status: status,
          pinnedAt: pinnedAt,
        );

  /// 0...1 of the episodes seen.
  double get progress => total > 0 ? (seen / total).clamp(0.0, 1.0) : 0;
}

/// The default status categories, created once in `media_category`; users add their own beside them.
enum MediaStatus {
  watching('Watching'),
  planToWatch('Plan to watch'),
  completed('Completed'),
  onHold('On hold'),
  dropped('Dropped');

  const MediaStatus(this.title);
  final String title;

  static MediaStatus? byTitle(String name) {
    for (final s in values) {
      if (s.title == name) return s;
    }
    return null;
  }

  /// Where an entry with no category of its own goes: by what was watched.
  static MediaStatus derived({required int seen, required int total, required int lastSeen}) {
    if (total > 0 && seen >= total) return completed;
    return seen > 0 || lastSeen > 0 ? watching : planToWatch;
  }
}

/// One capsule tab of the library.
class MediaLibraryTab {
  const MediaLibraryTab({required this.id, required this.name, this.status, this.items = const []});
  final int id;
  final String name;
  final MediaStatus? status;
  final List<MediaLibraryItem> items;
}

/// Movies & TV's All / Shows / Movies chip.
enum MediaShelf {
  all('All'),
  shows('Shows'),
  movies('Movies');

  const MediaShelf(this.englishTitle);
  final String englishTitle;

  String get title => switch (this) {
        all => currentL10n().mediaShelfAll,
        shows => currentL10n().mediaShelfShows,
        movies => currentL10n().mediaShelfMovies,
      };

  bool includes(MediaKind kind) => switch (this) {
    all => true,
    shows => kind == MediaKind.tv,
    movies => kind == MediaKind.movie,
  };

  static MediaShelf fromName(String? name) => values.firstWhere((s) => s.name == name, orElse: () => all);
}

abstract final class MediaLibraryGrouping {
  /// Categories as tabs, in their order. Entries in a category show there; entries in none are placed in the default
  /// status category that matches what was watched. Empty custom categories still show (so a new one can be seen).
  static List<MediaLibraryTab> tabs(List<MediaCategoryRecord> categories, List<MediaLibraryItem> items) {
    final byStatus = <MediaStatus, int>{};
    for (final c in categories) {
      final id = c.id;
      final status = MediaStatus.byTitle(c.name);
      if (id != null && status != null) byStatus.putIfAbsent(status, () => id);
    }
    final known = {for (final c in categories) ?c.id};
    final sorted = [...categories]..sort((a, b) => a.order.compareTo(b.order));
    final tabs = <MediaLibraryTab>[];
    for (final category in sorted) {
      final id = category.id;
      if (id == null) continue;
      final status = MediaStatus.byTitle(category.name);
      final members = [
        for (final item in items)
          if (item.categoryIds.contains(id) ||
              (status != null &&
                  item.categoryIds.every((c) => !known.contains(c)) &&
                  MediaStatus.derived(seen: item.seen, total: item.total, lastSeen: item.lastSeen) == status &&
                  byStatus[status] == id))
            item,
      ];
      tabs.add(MediaLibraryTab(id: id, name: category.name, status: status, items: sortedByRecency(members)));
    }
    return tabs;
  }

  /// Recently watched first, then recently added, then by title.
  static List<MediaLibraryItem> sortedByRecency(List<MediaLibraryItem> items) => [...items]..sort((a, b) {
    if (a.lastSeen != b.lastSeen) return b.lastSeen.compareTo(a.lastSeen);
    if (a.dateAdded != b.dateAdded) return b.dateAdded.compareTo(a.dateAdded);
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  });

  /// The status categories that are missing, to create (in order) before the library first shows.
  static List<MediaStatus> missingDefaults(List<MediaCategoryRecord> categories) {
    final names = {for (final c in categories) c.name};
    return [for (final s in MediaStatus.values) if (!names.contains(s.title)) s];
  }
}

/// The library's sort (the Display sheet).
enum MediaLibrarySort {
  title('Title'),
  lastWatched('Last watched'),
  dateAdded('Date added'),
  newEpisodes('New episodes');

  const MediaLibrarySort(this.englishLabel);
  final String englishLabel;

  String get label => switch (this) {
        title => currentL10n().mediaSortTitle,
        lastWatched => currentL10n().mediaSortLastWatched,
        dateAdded => currentL10n().mediaSortDateAdded,
        newEpisodes => currentL10n().mediaSortNewEpisodes,
      };

  static MediaLibrarySort fromName(String? name) => values.firstWhere((s) => s.name == name, orElse: () => lastWatched);

  /// Whether the sort runs A to Z / lowest first unreversed (only Title); the others put the newest or most first.
  bool get ascendingByDefault => this == title;

  /// The direction arrow of the Sort tab and the header chips: up when the order runs ascending.
  bool ascending({required bool reversed}) => ascendingByDefault != reversed;

  /// Titles A-Z, most recently watched, most recently added, or most new episodes first; [reversed] flips it.
  List<MediaLibraryItem> sorted(List<MediaLibraryItem> items, {bool reversed = false}) {
    int byTitle(MediaLibraryItem a, MediaLibraryItem b) => a.title.toLowerCase().compareTo(b.title.toLowerCase());
    final ordered = [...items]..sort((a, b) {
      switch (this) {
        case title:
          return byTitle(a, b);
        case lastWatched:
          return a.lastSeen != b.lastSeen ? b.lastSeen.compareTo(a.lastSeen) : byTitle(a, b);
        case dateAdded:
          return a.dateAdded != b.dateAdded ? b.dateAdded.compareTo(a.dateAdded) : byTitle(a, b);
        case newEpisodes:
          return a.newEpisodes != b.newEpisodes ? b.newEpisodes.compareTo(a.newEpisodes) : byTitle(a, b);
      }
    });
    return reversed ? ordered.reversed.toList() : ordered;
  }
}

/// A category's check in the categories sheet for the selected titles.
enum MediaCategoryCheck {
  on,
  off,

  /// Some of the titles have it; left alone unless tapped.
  mixed;

  /// A tap sets a dash or off on, and on off.
  MediaCategoryCheck get tapped => this == on ? off : on;
}

/// The three-state categories sheet: what each category shows for the selected titles, and the titles' new categories
/// once it closes.
abstract final class MediaCategorySelection {
  static Map<int, MediaCategoryCheck> checks(List<int> categories, List<MediaLibraryItem> items) => {
    for (final category in categories)
      category: () {
        final having = items.where((i) => i.categoryIds.contains(category)).length;
        return having == 0
            ? MediaCategoryCheck.off
            : having == items.length
            ? MediaCategoryCheck.on
            : MediaCategoryCheck.mixed;
      }(),
  };

  /// Each title's categories after the sheet: checked ones added, unchecked removed, dashes left as they were. Only
  /// titles whose categories change are returned.
  static Map<int, List<int>> apply(Map<int, MediaCategoryCheck> checks, List<MediaLibraryItem> items) {
    final result = <int, List<int>>{};
    final ordered = checks.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    for (final item in items) {
      final categories = [...item.categoryIds];
      for (final MapEntry(key: category, value: check) in ordered) {
        if (check == MediaCategoryCheck.on && !categories.contains(category)) {
          categories.add(category);
        } else if (check == MediaCategoryCheck.off) {
          categories.removeWhere((c) => c == category);
        }
      }
      if (categories.toSet().length != item.categoryIds.toSet().length || !categories.toSet().containsAll(item.categoryIds)) {
        result[item.id] = categories;
      }
    }
    return result;
  }
}

abstract final class MediaCategoryNames {
  /// The trimmed name, or null when it is empty or another category already has it (ignoring case).
  static String? validated(String name, List<MediaCategoryRecord> existing, {int? excluding}) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final taken = existing.any((c) => c.id != excluding && c.name.toLowerCase() == trimmed.toLowerCase());
    return taken ? null : trimmed;
  }
}

/// Titles removed from Continue watching: hidden there only, with history, progress and the library untouched, and
/// back as soon as the title is watched again (iOS `ContinueWatchingHides`).
class ContinueWatchingHides {
  const ContinueWatchingHides([this.hiddenAt = const {}]);

  /// Media id to when it was hidden (ms since 1970).
  final Map<int, int> hiddenAt;

  /// At most this many are kept; the oldest go first.
  static const limit = 500;

  ContinueWatchingHides hide(int mediaId, {required int at}) {
    final next = {...hiddenAt, mediaId: at};
    if (next.length > limit) {
      final oldest = next.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
      for (final e in oldest.take(next.length - limit)) {
        next.remove(e.key);
      }
    }
    return ContinueWatchingHides(next);
  }

  ContinueWatchingHides unhide(int mediaId) => ContinueWatchingHides({...hiddenAt}..remove(mediaId));

  bool isHidden(int mediaId, {required int lastWatched}) {
    final at = hiddenAt[mediaId];
    return at != null && lastWatched <= at;
  }

  List<T> visible<T>(List<T> items, {required int Function(T) mediaId, required int Function(T) lastWatched}) => [
    for (final item in items)
      if (!isHidden(mediaId(item), lastWatched: lastWatched(item))) item,
  ];

  /// Forgets hides for titles watched since.
  ContinueWatchingHides prune(Map<int, int> lastWatched) => ContinueWatchingHides({
    for (final e in hiddenAt.entries)
      if ((lastWatched[e.key] ?? 0) <= e.value) e.key: e.value,
  });

  String encode() => jsonEncode({'hiddenAt': {for (final e in hiddenAt.entries) '${e.key}': e.value}});

  static ContinueWatchingHides decode(String json) {
    if (json.isEmpty) return const ContinueWatchingHides();
    try {
      final value = jsonDecode(json);
      final map = value is Map ? value['hiddenAt'] : null;
      if (map is! Map) return const ContinueWatchingHides();
      return ContinueWatchingHides({
        for (final e in map.entries)
          if (int.tryParse('${e.key}') != null && e.value is num) int.parse('${e.key}'): (e.value as num).toInt(),
      });
    } on FormatException {
      return const ContinueWatchingHides();
    }
  }
}

/// The Continue watching caption: "S1·E5 · 12m left", "Movie · 1h 2m left".
abstract final class MediaLibraryText {
  /// "1h 2m", "12m", "40s".
  static String duration(int ms) {
    final t = currentL10n();
    final seconds = ms ~/ 1000;
    if (seconds >= 3600) return t.mediaDurationHoursMinutes(seconds ~/ 3600, '${(seconds % 3600) ~/ 60}');
    if (seconds >= 60) return t.mediaDurationMinutes(seconds ~/ 60);
    return t.mediaDurationSeconds(seconds);
  }

  static String? left(int remainingMs) => remainingMs > 0 ? currentL10n().mediaTimeLeft(duration(remainingMs)) : null;

  static String number(double value) => value == value.roundToDouble() ? '${value.toInt()}' : '$value';

  static String episodeLabel({required double number, double? season}) {
    final episode = 'E${MediaLibraryText.number(number)}';
    if (season == null || season <= 0) return episode;
    return 'S${MediaLibraryText.number(season)}·$episode';
  }

  static String caption({required MediaKind kind, required double number, double? season, required int remainingMs}) {
    final head = kind == MediaKind.movie ? currentL10n().mediaMovie : episodeLabel(number: number, season: season);
    return [head, ?left(remainingMs)].join(' · ');
  }
}

/// The anime library's "Group anime seasons" (iOS `AnimeSeasonGrouping`, docs/anime-seasons.md section 5): one card
/// per franchise, the season watched last, "Continue S2 · E5". Off by default; off changes nothing.
abstract final class AnimeSeasonGrouping {
  static const key = 'anime.seasons.groupLibrary';

  /// What one app run may ask AniList for, and the pause between lookups.
  static const fillLimit = 30;
  static const fillPause = Duration(seconds: 2);

  /// Collapses the members of each franchise into the one watched last (else added last); the others drop out. The
  /// card shows the franchise's summed new-episode count and its season badge.
  static List<MediaLibraryItem> group(List<MediaLibraryItem> items, Map<int, AnimeSeasonMembership> memberships) {
    final byFranchise = <int, List<MediaLibraryItem>>{};
    for (final item in items) {
      final membership = memberships[item.id];
      if (membership != null) (byFranchise[membership.franchise] ??= []).add(item);
    }
    final cards = <int, MediaLibraryItem>{};
    byFranchise.forEach((franchise, members) {
      var lead = members.first;
      for (final m in members.skip(1)) {
        final c = m.lastSeen.compareTo(lead.lastSeen);
        final later = c > 0 || (c == 0 && (m.dateAdded > lead.dateAdded || (m.dateAdded == lead.dateAdded && m.id > lead.id)));
        if (later) lead = m;
      }
      final label = memberships[lead.id]?.label;
      cards[franchise] = lead.asFranchiseCard(
        newEpisodes: members.fold(0, (sum, m) => sum + m.newEpisodes),
        groupedIds: [for (final m in members) m.id]..sort(),
        pinnedAt: members.fold<int>(0, (newest, m) => m.pinnedAt > newest ? m.pinnedAt : newest),
        seasonBadge: label == null ? null : badge(label: label, seen: lead.seen, total: lead.total),
      );
    });
    final placed = <int>{};
    final result = <MediaLibraryItem>[];
    for (final item in items) {
      final membership = memberships[item.id];
      if (membership == null) {
        result.add(item);
      } else if (placed.add(membership.franchise)) {
        result.add(cards[membership.franchise]!);
      }
    }
    return result;
  }

  /// "Continue S2 · E5", "S2 · Watched", "Start S2".
  static String badge({required String label, required int seen, required int total}) {
    final t = currentL10n();
    if (total > 0 && seen >= total) return t.mediaBadgeWatched(label);
    if (seen == 0) return t.mediaBadgeStart(label);
    return t.mediaBadgeContinue(label, seen + 1);
  }
}

/// Which franchise a library entry belongs to (its smallest main-season AniList id) and its season's chip label.
class AnimeSeasonMembership {
  const AnimeSeasonMembership({required this.franchise, required this.label});
  final int franchise;
  final String label;

  @override
  bool operator ==(Object other) => other is AnimeSeasonMembership && other.franchise == franchise && other.label == label;

  @override
  int get hashCode => Object.hash(franchise, label);
}

/// The Anime and Movies & TV filters, mirroring the Manga library's (iOS `LibraryOptionsSheet.filterSection`) with
/// media terms. Values as J2K stores them: 0 off, 1 include, 2 exclude; [watched] also takes 3 not started and 4 in
/// progress, and [kind] is 1 series, 2 movies (Movies & TV only).
class MediaLibraryFilters {
  const MediaLibraryFilters({this.watched = 0, this.downloaded = 0, this.completed = 0, this.kind = 0, this.tracked = 0});

  /// Stored as "watched,downloaded,completed,kind,tracked".
  factory MediaLibraryFilters.decode(String raw) {
    final v = [for (final p in raw.split(',')) int.tryParse(p.trim()) ?? 0];
    int at(int i, int max) => i < v.length && v[i] >= 0 && v[i] <= max ? v[i] : 0;
    return MediaLibraryFilters(watched: at(0, 4), downloaded: at(1, 2), completed: at(2, 2), kind: at(3, 2), tracked: at(4, 2));
  }

  final int watched;
  final int downloaded;
  final int completed;
  final int kind;
  final int tracked;

  String encode() => '$watched,$downloaded,$completed,$kind,$tracked';

  /// How many filters are on, for the toolbar badge.
  int get activeCount => [watched, downloaded, completed, kind, tracked].where((v) => v != 0).length;

  MediaLibraryFilters copyWith({int? watched, int? downloaded, int? completed, int? kind, int? tracked}) => MediaLibraryFilters(
    watched: watched ?? this.watched,
    downloaded: downloaded ?? this.downloaded,
    completed: completed ?? this.completed,
    kind: kind ?? this.kind,
    tracked: tracked ?? this.tracked,
  );

  /// J2K's `matchesFilters` for a title: [downloadedIds] have an episode on the device, [trackedIds] a tracker entry.
  bool matches(MediaLibraryItem item, {Set<int> downloadedIds = const {}, Set<int> trackedIds = const {}}) {
    final ids = item.groupedIds.isEmpty ? [item.id] : item.groupedIds;
    switch (watched) {
      case 1 when item.unseen == 0:
      case 2 when item.unseen > 0:
      case 3 when !(item.unseen > 0 && item.seen == 0):
      case 4 when !(item.unseen > 0 && item.seen > 0):
        return false;
    }
    if (!_tri(downloaded, ids.any(downloadedIds.contains))) return false;
    if (!_tri(completed, item.isCompleted)) return false;
    if (!_tri(tracked, ids.any(trackedIds.contains))) return false;
    if (kind == 1 && item.kind == MediaKind.movie) return false;
    if (kind == 2 && item.kind != MediaKind.movie) return false;
    return true;
  }

  List<MediaLibraryItem> apply(List<MediaLibraryItem> items, {Set<int> downloadedIds = const {}, Set<int> trackedIds = const {}}) =>
      activeCount == 0 ? items : [for (final i in items) if (matches(i, downloadedIds: downloadedIds, trackedIds: trackedIds)) i];

  static bool _tri(int state, bool value) => switch (state) {
    1 => value,
    2 => !value,
    _ => true,
  };

  @override
  bool operator ==(Object other) => other is MediaLibraryFilters && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;
}

/// The filter bar's groups for a mode (J2K's order: progress, watched, downloaded, completed, kind, tracked), the
/// active ones first.
List<FilterGroup> mediaFilterGroups(MediaLibraryFilters f, {required bool movies, required bool hasTracking}) {
  int? tri(int v) => v >= 1 && v <= 2 ? v - 1 : null;
  final t = currentL10n();
  final groups = <FilterGroup>[
    FilterGroup('u', [t.mediaFilterNotStarted, t.mediaFilterInProgress], f.watched >= 3 ? f.watched - 3 : null),
    FilterGroup('r', [t.mediaUnwatched, t.mediaWatched], f.watched <= 2 ? tri(f.watched) : null),
    FilterGroup('d', [t.mediaFilterDownloaded, t.mediaFilterNotDownloaded], tri(f.downloaded)),
    FilterGroup('c', [t.mediaFilterCompleted, t.mediaFilterOngoing], tri(f.completed)),
    if (movies || f.kind != 0) FilterGroup('m', [t.mediaFilterSeries, t.mediaFilterMovies], tri(f.kind)),
    if (hasTracking || f.tracked != 0) FilterGroup('t', [t.mediaTracked, t.mediaFilterNotTracked], tri(f.tracked)),
  ];
  return [...groups.where((g) => g.selected != null), ...groups.where((g) => g.selected == null)];
}

/// The filters after a tap on a bar group: [index] is the chosen option, null when it was turned off.
MediaLibraryFilters applyMediaFilterGroup(String key, int? index, MediaLibraryFilters f) {
  final value = index == null ? 0 : index + 1;
  return switch (key) {
    'u' => f.copyWith(watched: index == null ? 0 : index + 3),
    'r' => f.copyWith(watched: value),
    'd' => f.copyWith(downloaded: value),
    'c' => f.copyWith(completed: value),
    'm' => f.copyWith(kind: value),
    't' => f.copyWith(tracked: value),
    _ => f,
  };
}

/// How the categories show: Sections (every category in one list under its header), Tabs (the capsule tabs, as
/// native media) or Title only (one category under its header).
enum MediaCategoryLayout {
  sections('Sections'),
  tabs('Tabs'),
  titleOnly('Title only');

  const MediaCategoryLayout(this.englishTitle);
  final String englishTitle;

  String get title => switch (this) {
        sections => currentL10n().mediaLayoutSections,
        tabs => currentL10n().mediaLayoutTabs,
        titleOnly => currentL10n().mediaLayoutTitleOnly,
      };

  static MediaCategoryLayout fromIndex(int i) => i >= 0 && i < values.length ? values[i] : tabs;
}

/// A category's own sort, as the category header picks it: "name" or "name:r" (reversed), by category id.
abstract final class MediaCategorySorts {
  static Map<int, (MediaLibrarySort, bool)> decode(String raw) {
    if (raw.isEmpty) return const {};
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return const {};
      final result = <int, (MediaLibrarySort, bool)>{};
      map.forEach((k, v) {
        final id = int.tryParse('$k');
        if (id == null || v is! String) return;
        final parts = v.split(':');
        result[id] = (MediaLibrarySort.fromName(parts.first), parts.length > 1 && parts[1] == 'r');
      });
      return result;
    } on FormatException {
      return const {};
    }
  }

  static String encode(Map<int, (MediaLibrarySort, bool)> sorts) =>
      sorts.isEmpty ? '' : jsonEncode({for (final e in sorts.entries) '${e.key}': '${e.value.$1.name}${e.value.$2 ? ':r' : ''}'});
}
