/// Recents in a media mode (iOS `MediaRecentsView`, `MediaUpdatesPage`, `MediaUpcoming`): History is a Continue
/// watching hero, then watch history by day (16:9 still, progress, time left); Updates is "Upcoming" countdowns from
/// AniList, then the new episodes a library refresh found, by day.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/settings_providers.dart' show boolSettingProvider;
import 'recents_options.dart' show RecentsOptionKeys;
import 'recently_added_row.dart';
import '../../data/db/media_records.dart';
import '../../data/db/providers.dart';
import '../../data/db/records.dart' show Millis;
import '../../data/db/repositories/media_repository.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/yorin_menu.dart';
import '../library/library_headers.dart' show LibraryUnavailableView;
import '../../l10n/l10n.dart';
import '../library/library_modes.dart';
import '../library/title_aliases.dart' show TitleKind, titleAliasesProvider;
import '../media_library/media_library_logic.dart' show MediaLibraryText;
import '../media_show/catalog/catalog_providers.dart' show aniListClientProvider;
import '../media_show/catalog/media_store.dart' show MediaExternalProvider;
import '../media_show/detail/media_detail_screen.dart' show pushTitle;
import '../media_show/detail/media_playback.dart';
import '../media_show/library/media_library_slivers.dart' show mediaKindsOf, mediaTargetOf;
import '../media_show/media_target.dart';
import '../media_show/media_widgets.dart';
import 'capsule_segments.dart';
import 'recents_logic.dart' show RecentsLogic;

/// The title of the alert when a row fails to start playing (iOS `MediaRecentsView`'s `.alert("Couldn't play")`).
String mediaRecentsPlayError(BuildContext context) => context.l10n.recentsCouldNotPlay;

/// The two pages of media Recents.
enum MediaRecentsPage {
  history,
  updates;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        history => l10n.recentsMediaPageHistory,
        updates => l10n.recentsMediaPageUpdates,
      };
}

// MARK: Data

/// Watch history of [LibraryMode]'s kinds, newest first (iOS `recentMediaHistory(limit: 100, kinds:)`).
final mediaRecentsHistoryProvider = StreamProvider.family<List<MediaHistoryItem>, LibraryMode>(
  (ref, mode) => ref.watch(mediaRepositoryProvider).watchRecentHistory(limit: 100, kinds: mediaKindsOf(mode)),
);

/// New episodes of the last [MediaUpdateDays.windowDays] days (iOS `mediaEpisodeUpdates(since:kinds:)`).
final mediaRecentsUpdatesProvider = StreamProvider.family<List<MediaUpdateItem>, LibraryMode>((ref, mode) {
  final repo = ref.watch(mediaRepositoryProvider);
  return repo.db.watch({
    'media',
    'media_episode',
  }, () => repo.episodeUpdates(since: MediaUpdateDays.since(), kinds: mediaKindsOf(mode)));
});

/// The AniList airing schedule, kept for an hour (iOS `MediaUpcomingStore.schedule`): asked again once the hour is
/// up or when the library has titles it did not ask about; a failed fetch keeps what it had.
class MediaUpcomingStore {
  MediaUpcomingStore(this._fetch);

  static const cacheLifetime = Duration(hours: 1);

  final Future<Map<int, ({int episode, DateTime airingAt})>> Function(List<int> ids) _fetch;
  Map<int, ({int episode, DateTime airingAt})> _cache = const {};
  Set<int> _cachedIds = const {};
  DateTime? _cachedAt;

  Future<Map<int, ({int episode, DateTime airingAt})>> schedule(Set<int> ids, {DateTime? now}) async {
    final at = now ?? DateTime.now();
    final cachedAt = _cachedAt;
    if (cachedAt != null && at.difference(cachedAt) < cacheLifetime && _cachedIds.containsAll(ids)) return _cache;
    try {
      _cache = await _fetch(ids.toList()..sort());
      _cachedIds = {...ids};
      _cachedAt = at;
    } on Object {
      // iOS: `try? ... else { return cache }`.
    }
    return _cache;
  }
}

final mediaUpcomingStoreProvider =
    Provider<MediaUpcomingStore>((ref) => MediaUpcomingStore(ref.read(aniListClientProvider).nextAiring));

/// The next episode of a library title, from AniList's airing schedule (iOS `MediaAiring`).
class MediaAiring {
  const MediaAiring({required this.media, required this.episode, required this.airingAt});
  final MediaRecord media;
  final int episode;
  final DateTime airingAt;
}

/// What airs next for the mode's library titles with an AniList id, soonest first; titles more than half an hour
/// past their next episode drop out (iOS `MediaUpcomingStore.upcoming`). Fetching fails quietly to an empty row.
final mediaRecentsUpcomingProvider = FutureProvider.family<List<MediaAiring>, LibraryMode>((ref, mode) async {
  final kinds = mediaKindsOf(mode);
  final library = await ref.watch(mediaLibraryProvider.future);
  final repo = ref.read(mediaRepositoryProvider);
  final anilistOf = repo.externalIdsFor(MediaExternalProvider.anilist);
  final byAniList = <int, MediaRecord>{};
  for (final entry in library) {
    if (!kinds.contains(entry.media.kind)) continue;
    final id = int.tryParse(anilistOf[entry.media.id] ?? '');
    if (id != null) byAniList[id] = entry.media;
  }
  if (byAniList.isEmpty) return const [];
  final now = DateTime.now();
  final schedule = await ref.read(mediaUpcomingStoreProvider).schedule(byAniList.keys.toSet(), now: now);
  final cutoff = now.subtract(const Duration(minutes: 30));
  return [
    for (final e in schedule.entries)
      if (byAniList[e.key] != null && e.value.airingAt.isAfter(cutoff))
        MediaAiring(media: byAniList[e.key]!, episode: e.value.episode, airingAt: e.value.airingAt),
  ]..sort((a, b) => a.airingAt.compareTo(b.airingAt));
});

// MARK: Grouping

/// Watch history grouped by calendar day, newest first (iOS `MediaHistoryDays`).
abstract final class MediaHistoryDays {
  static DateTime _day(Millis ms) {
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    return DateTime(t.year, t.month, t.day);
  }

  static List<({DateTime day, List<MediaHistoryItem> items})> group(List<MediaHistoryItem> items) {
    final grouped = <DateTime, List<MediaHistoryItem>>{};
    for (final item in items) {
      grouped.putIfAbsent(_day(item.history.lastSeen), () => []).add(item);
    }
    final days = grouped.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final day in days)
        (day: day, items: grouped[day]!..sort((a, b) => b.history.lastSeen.compareTo(a.history.lastSeen))),
    ];
  }

  /// ICU select keys, Monday first as [DateTime.weekday].
  static const _weekdays = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];
  static const _months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];

  /// "Today", "Yesterday", else the weekday with the day and month ("Saturday, 12 Dec"; "Saturday, Dec 12" in the
  /// US, as `.dateTime.weekday(.wide).month().day()` formats it).
  static String title(DateTime day, {DateTime? now, bool? monthFirst, L10n? l10n}) {
    final s = l10n ?? currentL10n();
    final today = _day((now ?? DateTime.now()).millisecondsSinceEpoch);
    if (day == today) return s.recentsToday;
    if (day == DateTime(today.year, today.month, today.day - 1)) return s.recentsYesterday;
    final month = s.libraryMonthShort(_months[day.month - 1]);
    final weekday = s.libraryWeekday(_weekdays[day.weekday - 1]);
    final first = monthFirst ?? RecentsLogic.deviceWritesMonthFirst;
    return first ? s.recentsDateMonthFirst(weekday, month, day.day) : s.recentsDateDayFirst(weekday, month, day.day);
  }
}

/// New episodes by when a refresh found them: Today, Yesterday, This week, Earlier (iOS `MediaUpdateDays`). The
/// sections are keys; [sectionTitle] is what the list shows.
abstract final class MediaUpdateDays {
  static const windowDays = 14;
  static const sections = ['today', 'yesterday', 'thisWeek', 'earlier'];

  /// The header of [section], one of [sections].
  static String sectionTitle(L10n l10n, String section) => switch (section) {
        'today' => l10n.recentsToday,
        'yesterday' => l10n.recentsYesterday,
        'thisWeek' => l10n.recentsThisWeek,
        _ => l10n.recentsEarlier,
      };

  static Millis since({DateTime? now}) {
    final n = now ?? DateTime.now();
    return DateTime(n.year, n.month, n.day - windowDays).millisecondsSinceEpoch;
  }

  static String section(Millis fetched, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final f = DateTime.fromMillisecondsSinceEpoch(fetched);
    final days = DateTime.utc(n.year, n.month, n.day).difference(DateTime.utc(f.year, f.month, f.day)).inDays;
    if (days <= 0) return 'today';
    if (days == 1) return 'yesterday';
    if (days <= 6) return 'thisWeek';
    return 'earlier';
  }

  static List<({String section, List<MediaUpdateItem> items})> group(List<MediaUpdateItem> items, {DateTime? now}) {
    final grouped = <String, List<MediaUpdateItem>>{};
    for (final item in items) {
      grouped.putIfAbsent(section(item.episode.dateFetch, now: now), () => []).add(item);
    }
    return [
      for (final s in sections)
        if (grouped[s]?.isNotEmpty ?? false)
          (
            section: s,
            items: grouped[s]!
              ..sort(
                (a, b) => a.episode.dateFetch != b.episode.dateFetch
                    ? b.episode.dateFetch.compareTo(a.episode.dateFetch)
                    : b.episode.episodeNumber.compareTo(a.episode.episodeNumber),
              ),
          ),
    ];
  }
}

/// `Text(date, style: .time)`: "23:36" on a 24-hour clock, else "11:36 PM".
String mediaRecentsTime(BuildContext context, DateTime t) {
  final minutes = t.minute.toString().padLeft(2, '0');
  if (MediaQuery.alwaysUse24HourFormatOf(context)) return '${t.hour.toString().padLeft(2, '0')}:$minutes';
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:$minutes ${t.hour < 12 ? 'AM' : 'PM'}';
}

// MARK: Slivers

/// The media Recents body under the large title: the History | Updates picker and the page.
List<Widget> mediaRecentsSlivers(
  BuildContext context,
  WidgetRef ref, {
  required LibraryMode mode,
  required MediaRecentsPage page,
  required ValueChanged<MediaRecentsPage> onPage,
}) {
  // iOS: a ScrollView VStack(spacing: 18) with 12 points above and below; the picker sits 8 under the large title.
  Widget gap(double h) => SliverToBoxAdapter(child: SizedBox(height: h));
  final picker = SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.l, 8, Spacing.l, 0),
      child: CapsuleSegments<MediaRecentsPage>(
        values: MediaRecentsPage.values,
        selected: page,
        titleOf: (p) => p.label(context.l10n),
        onChanged: onPage,
      ),
    ),
  );
  final body = <Widget>[];
  if (page == MediaRecentsPage.updates) {
    final updates = ref.watch(mediaRecentsUpdatesProvider(mode));
    final upcoming = ref.watch(mediaRecentsUpcomingProvider(mode)).value ?? const <MediaAiring>[];
    final items = updates.value ?? const <MediaUpdateItem>[];
    if (upcoming.isNotEmpty) body.add(SliverToBoxAdapter(child: _UpcomingSection(upcoming: upcoming)));
    if (updates.hasValue && items.isEmpty) {
      body.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(top: upcoming.isEmpty ? 40 : 8),
            child: LibraryUnavailableView(
              icon: CupertinoIcons.tv,
              // SF `sparkles.tv`, which CupertinoIcons lacks.
              iconWidget: SymbolWithBadge(
                base: CupertinoIcons.tv,
                badge: CupertinoIcons.sparkles,
                size: 42,
                color: context.palette.secondaryText,
              ),
              iconGap: 20,
              title: context.l10n.recentsNoNewEpisodes,
              message: context.l10n.recentsNoNewEpisodesMessage,
            ),
          ),
        ),
      );
    } else if (items.isNotEmpty) {
      body.add(
        SliverToBoxAdapter(
          child: _SectionHeader(title: context.l10n.recentsNewEpisodes, icon: CupertinoIcons.tv, badge: CupertinoIcons.sparkles),
        ),
      );
      for (final group in MediaUpdateDays.group(items)) {
        body.add(
          SliverToBoxAdapter(
            child: _DayGroup(
              title: MediaUpdateDays.sectionTitle(context.l10n, group.section),
              rows: [for (final item in group.items) _UpdateRow(item: item)],
            ),
          ),
        );
      }
    }
  } else {
    final history = ref.watch(mediaRecentsHistoryProvider(mode));
    final items = history.value ?? const <MediaHistoryItem>[];
    if (history.hasValue && items.isEmpty) {
      body.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 40),
            child: LibraryUnavailableView(
              icon: CupertinoIcons.clock,
              iconGap: 20,
              title: context.l10n.recentsNothingWatched,
              message: context.l10n.recentsNothingWatchedMessage,
            ),
          ),
        ),
      );
    } else {
      final hero = items.where((h) => h.remainingMs > 0).firstOrNull;
      if (hero != null) body.add(SliverToBoxAdapter(child: _HeroCard(item: hero)));
      // The device region, as iOS formats dates (the app's `Localizations` is always en_US).
      final monthFirst = RecentsLogic.writesMonthFirst(View.of(context).platformDispatcher.locale.countryCode);
      for (final group in MediaHistoryDays.group(items)) {
        body.add(
          SliverToBoxAdapter(
            child: _DayGroup(
              title: MediaHistoryDays.title(group.day, monthFirst: monthFirst, l10n: context.l10n),
              rows: [for (final item in group.items) _HistoryRow(item: item)],
            ),
          ),
        );
      }
    }
  }
  final showRecentlyAdded = ref.watch(boolSettingProvider(RecentsOptionKeys.showRecentlyAdded));
  return [
    // iOS `RecentlyAddedRow` heads the page, above the picker.
    if (showRecentlyAdded)
      SliverToBoxAdapter(
        child: RecentlyAddedRow(mode: mode, entries: ref.watch(recentlyAddedProvider(mode)).value ?? const []),
      ),
    picker,
    for (final sliver in body) ...[gap(18), sliver],
    gap(12),
  ];
}

// MARK: Pieces

/// `MediaSectionHeader(title:systemImage:)`: a secondary symbol and a bold title 3.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.icon, this.badge});
  final String title;
  final IconData icon;

  /// A small symbol at the icon's corner, for the SF Symbols CupertinoIcons lacks (`sparkles.tv`,
  /// `calendar.badge.clock`).
  final IconData? badge;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          if (badge case final badge?)
            SymbolWithBadge(base: icon, badge: badge, size: 20, color: palette.secondaryText)
          else
            Icon(icon, size: 20, color: palette.secondaryText),
          const SizedBox(width: 8),
          Semantics(
            header: true,
            child: Text(title, style: IosType.title3.bold.copyWith(color: palette.onSurface)),
          ),
        ],
      ),
    );
  }
}

/// An SF Symbol CupertinoIcons lacks, drawn as its base glyph with a smaller one at the top trailing corner
/// (`sparkles.tv`) or the bottom trailing one (`calendar.badge.clock`, whose badge is a clock).
class SymbolWithBadge extends StatelessWidget {
  const SymbolWithBadge({super.key, required this.base, required this.badge, required this.size, required this.color});
  final IconData base;
  final IconData badge;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final bottom = badge == CupertinoIcons.clock_fill;
    return SizedBox(
      width: size * 1.15,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(left: 0, top: 0, child: Icon(base, size: size, color: color)),
          Positioned(
            right: 0,
            top: bottom ? null : -size * 0.08,
            bottom: bottom ? -size * 0.04 : null,
            child: Icon(badge, size: size * 0.5, color: color),
          ),
        ],
      ),
    );
  }
}

/// A day's uppercase footnote header over its rows, 8 apart.
class _DayGroup extends StatelessWidget {
  const _DayGroup({required this.title, required this.rows});
  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        child: Semantics(
          header: true,
          child: Text(
            title.toUpperCase(),
            style: IosType.footnote.semibold.copyWith(color: context.palette.secondaryText),
          ),
        ),
      ),
      for (final row in rows) ...[const SizedBox(height: 8), row],
    ],
  );
}

/// "Continue watching" over a full-width Continue watching card; a tap resumes.
class _HeroCard extends ConsumerWidget {
  const _HeroCard({required this.item});
  final MediaHistoryItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => MediaPlayback.resume(context, ref, item, errorTitle: mediaRecentsPlayError(context)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(context.l10n.recentsContinueWatching, style: IosType.title3.bold.copyWith(color: context.palette.onSurface)),
          ),
          const SizedBox(height: 8),
          Semantics(button: true, child: ContinueWatchingCard(item: item, width: null)),
        ],
      ),
    ),
  );
}

/// A 128-point 16:9 still with the placeholder's play glyph while there is no image.
class _Still extends StatelessWidget {
  const _Still({required this.url, required this.seed});
  final String? url;
  final String seed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 128,
    child: AspectRatio(
      aspectRatio: 16 / 9,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: url == null || url!.isEmpty
            ? MediaPlaceholderBox(seed: seed, icon: CupertinoIcons.play_fill)
            : MediaImage(url: url, seed: seed),
      ),
    ),
  );
}

/// The row layout both pages share: still, a title / caption / Watched column, and the time.
class _RowLayout extends StatelessWidget {
  const _RowLayout({
    required this.still,
    required this.title,
    required this.caption,
    required this.seen,
    required this.time,
  });
  final Widget still;
  final String title;
  final String caption;
  final bool seen;
  final DateTime time;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    const green = CupertinoColors.systemGreen;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
      child: Row(
        children: [
          still,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.subheadline.semibold.copyWith(color: palette.onSurface),
                ),
                const SizedBox(height: 3),
                Text(
                  caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.caption.copyWith(color: palette.secondaryText),
                ),
                if (seen) ...[
                  const SizedBox(height: 3),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(CupertinoIcons.checkmark_circle_fill, size: 12, color: green.resolveFrom(context)),
                      const SizedBox(width: 4),
                      Text(context.l10n.recentsWatched, style: IosType.caption2.copyWith(color: green.resolveFrom(context))),
                    ],
                  ),
                ],
              ],
            ),
          ),
          // SwiftUI's `HStack(spacing: 12)` around a `Spacer()` (8 points at least): 32 points before the time.
          const SizedBox(width: 32),
          Text(
            mediaRecentsTime(context, time),
            style: IosType.caption2.copyWith(color: palette.onSurface.withValues(alpha: 0.3)),
          ),
        ],
      ),
    );
  }
}

/// A watch history row; a tap resumes, a long press offers Details and Remove from history.
class _HistoryRow extends ConsumerWidget {
  const _HistoryRow({required this.item});
  final MediaHistoryItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // iOS `item.media.displayTitle`: the English title for anime while "English titles" is on.
    final title = ref.watch(titleAliasesProvider).display(item.media.title, kind: TitleKind.ofMedia(item.media.kind));
    final e = item.episode;
    final caption = MediaLibraryText.caption(
      kind: item.media.kind,
      number: e.episodeNumber,
      season: e.seasonNumber,
      remainingMs: item.remainingMs,
    );
    return Semantics(
      button: true,
      label: '$title, $caption',
      excludeSemantics: true,
      child: YorinContextMenu(
        onTap: () => MediaPlayback.resume(context, ref, item, errorTitle: mediaRecentsPlayError(context)),
        entries: () => [
          YorinMenuAction(
            label: context.l10n.recentsDetails,
            icon: CupertinoIcons.info_circle,
            symbol: 'info.circle',
            onTap: () => pushTitle(context, mediaTargetOf(item.media)),
          ),
          YorinMenuAction(
            label: context.l10n.recentsRemoveFromHistory,
            icon: CupertinoIcons.trash,
            symbol: 'trash',
            destructive: true,
            onTap: () => ref.read(mediaRepositoryProvider).removeHistoryOf(item.media.id ?? 0),
          ),
        ],
        child: _RowLayout(
          still: Stack(
            children: [
              _Still(url: e.previewUrl ?? item.media.thumbnailUrl, seed: item.media.title),
              if (e.durationMs > 0 && !e.seen)
                Positioned(
                  left: 6,
                  right: 6,
                  bottom: 5,
                  child: MediaProgressBar(value: e.positionMs / e.durationMs, tint: context.palette.primary, height: 3),
                ),
            ],
          ),
          title: title,
          caption: caption,
          seen: e.seen,
          time: DateTime.fromMillisecondsSinceEpoch(item.history.lastSeen),
        ),
      ),
    );
  }
}

/// A new episode: its still with NEW while unseen (faded once seen), "E13 · Episode name" and when it was found.
class _UpdateRow extends ConsumerWidget {
  const _UpdateRow({required this.item});
  final MediaUpdateItem item;

  String _caption(L10n l10n) {
    final e = item.episode;
    final label = item.media.kind == MediaKind.movie
        ? l10n.recentsMovie
        : MediaLibraryText.episodeLabel(number: e.episodeNumber, season: e.seasonNumber);
    final name = e.name.trim();
    final parts = label.split('E');
    final repeats = name.isEmpty || name.toLowerCase() == 'episode ${parts.last}';
    return repeats ? label : '$label · $name';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // iOS `item.media.displayTitle`: the English title for anime while "English titles" is on.
    final title = ref.watch(titleAliasesProvider).display(item.media.title, kind: TitleKind.ofMedia(item.media.kind));
    final e = item.episode;
    final palette = context.palette;
    return Semantics(
      button: true,
      label: '$title, ${_caption(context.l10n)}',
      excludeSemantics: true,
      child: YorinContextMenu(
        onTap: () => MediaPlayback.play(context, ref, media: item.media, episode: e, errorTitle: mediaRecentsPlayError(context)),
        entries: () => [
          YorinMenuAction(
            label: context.l10n.recentsDetails,
            icon: CupertinoIcons.info_circle,
            symbol: 'info.circle',
            onTap: () => pushTitle(context, mediaTargetOf(item.media)),
          ),
        ],
        child: _RowLayout(
          still: Opacity(
            opacity: e.seen ? 0.55 : 1,
            child: Stack(
              children: [
                _Still(url: e.previewUrl ?? item.media.thumbnailUrl, seed: item.media.title),
                if (!e.seen)
                  Positioned(
                    left: 5,
                    top: 5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder()),
                      child: Text(
                        context.l10n.recentsNewBadge,
                        style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: Color(0xFFFFFFFF)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          title: title,
          caption: _caption(context.l10n),
          seen: e.seen,
          time: DateTime.fromMillisecondsSinceEpoch(e.dateFetch),
        ),
      ),
    );
  }
}

/// "Upcoming": a horizontal row of countdown cards.
class _UpcomingSection extends StatelessWidget {
  const _UpcomingSection({required this.upcoming});
  final List<MediaAiring> upcoming;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _SectionHeader(title: context.l10n.libraryUpcoming, icon: CupertinoIcons.calendar, badge: CupertinoIcons.clock_fill),
      const SizedBox(height: 10),
      SizedBox(
        height: 84,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
          itemCount: upcoming.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (context, i) => _UpcomingCard(airing: upcoming[i]),
        ),
      ),
    ],
  );
}

/// A poster thumb with "E12 in 2d 4h", updating every minute, and the airing day and time.
class _UpcomingCard extends StatefulWidget {
  const _UpcomingCard({required this.airing});
  final MediaAiring airing;

  @override
  State<_UpcomingCard> createState() => _UpcomingCardState();
}

class _UpcomingCardState extends State<_UpcomingCard> {
  Timer? _timer;
  /// ICU select keys, Monday first as [DateTime.weekday].
  static const _days = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final a = widget.airing;
    final countdown = MediaCountdown.text(episode: a.episode, airingAt: a.airingAt);
    final when = '${context.l10n.recentsWeekdayShort(_days[a.airingAt.weekday - 1])} ${mediaRecentsTime(context, a.airingAt)}';
    return Semantics(
      button: true,
      label: '${a.media.title}, $countdown, $when',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => pushTitle(context, mediaTargetOf(a.media)),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: palette.onSurface.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 44,
                height: 64,
                child: MediaPoster(title: a.media.title, coverUrl: a.media.thumbnailUrl, radius: 6),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 150,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      a.media.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: IosType.subheadline.semibold.copyWith(color: palette.onSurface),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      countdown,
                      style: IosType.caption.semibold.copyWith(
                        color: palette.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(when, style: IosType.caption2.copyWith(color: palette.secondaryText)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
