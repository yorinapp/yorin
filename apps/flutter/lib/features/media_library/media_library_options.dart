/// The Anime and Movies & TV Library options sheet: Filter, Sort, Display and Categories, the Manga library's sheet
/// (iOS `LibraryOptionsSheet`) with the media settings. It keeps what native media's Display sheet had
/// (`MediaLibrarySheets.swift`: the sort, Continue watching, counts on categories, Group anime seasons).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/media_records.dart';
import '../../data/db/providers.dart';
import '../../domain/library_pins.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../data/settings/setting_keys.dart';
import '../library/library_headers.dart' show FilterBarRow, FilterTagGroup;
import '../media_tracking/media_tracking_providers.dart'
    show mediaTrackBadgesProvider, mediaTrackingManagerProvider, mediaTrackingRevisionProvider;
import '../browse/browse_prefs.dart';
import '../library/library_modes.dart';
import '../library/library_options_sheet.dart';
import '../library/library_settings.dart' show LibraryLayout;
import '../library/library_slider.dart';
import '../settings/settings_providers.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';
import 'media_library_logic.dart';
import 'media_library_state.dart';
import '../../l10n/l10n.dart';

/// Opens the sheet of [mode] (the bar's slider button).
Future<void> showMediaLibraryOptions(BuildContext context, {required LibraryMode mode}) =>
    showLibraryOptionsSheet(context, MediaLibraryOptionsSheet(mode: mode));

class MediaLibraryOptionsSheet extends StatelessWidget {
  const MediaLibraryOptionsSheet({super.key, required this.mode});
  final LibraryMode mode;

  @override
  Widget build(BuildContext context) => LibraryOptionsFrame(
    tabBuilder: (context, tab, push) => switch (tab) {
      LibraryOptionsTab.filter => MediaFilterTab(mode: mode),
      LibraryOptionsTab.sort => const MediaSortTab(),
      LibraryOptionsTab.display => MediaDisplayTab(mode: mode, onOpenSections: () => push(const MediaLibrarySectionsScreen())),
      LibraryOptionsTab.categories => CategoriesEditor(editing: (ref) => mediaCategoryEditing(ref, mode)),
    },
  );
}

/// The media categories for [CategoriesEditor]: names are trimmed and must be free.
///
/// Anime and Movies & TV each list their own categories and the shared ones; a new one joins [mode]'s library, and
/// each row can move to the other library or to both.
CategoryEditing mediaCategoryEditing(WidgetRef ref, LibraryMode mode) {
  final records = ref.watch(mediaCategoriesProvider).value ?? const <MediaCategoryRecord>[];
  final section = mediaSectionOf(mode);
  final shown = mediaCategoriesShownIn(records, section);
  final actions = ref.read(mediaLibraryActionsProvider);
  return CategoryEditing(
    categories: [for (final c in shown) if (c.id != null) (id: c.id!, name: c.name)],
    sectionOf: (id) => records.where((c) => c.id == id).firstOrNull?.section,
    setSection: actions.setCategorySection,
    create: (name) => actions.createCategory(name, records, section: section),
    rename: (category, name) async => actions.renameCategory(category.id, name, records),
    delete: actions.deleteCategory,
    reorder: (ids) => actions.reorderCategories(
      MediaCategorySection.mergedOrder(
        all: [for (final c in records) ?c.id],
        shown: [for (final c in shown) ?c.id],
        reorderedShown: ids,
      ),
    ),
    isTaken: (name, {excluding}) => MediaCategoryNames.validated(name, records, excluding: excluding) == null,
  );
}

/// Whether a media tracker (anime or Movies & TV) is logged in.
final mediaHasTrackingProvider = Provider<bool>((ref) {
  ref.watch(mediaTrackingRevisionProvider);
  return ref.watch(mediaTrackingManagerProvider)?.allLoggedInTrackers.isNotEmpty ?? false;
});

/// The symbol of each sort row (as `LibrarySort.systemImage`), and the glyph drawn while it loads (or off iOS).
(String, IconData) mediaSortSymbol(MediaLibrarySort sort) => switch (sort) {
  MediaLibrarySort.title => ('textformat.abc', CupertinoIcons.textformat_abc),
  MediaLibrarySort.lastWatched => ('play.circle', CupertinoIcons.play_circle),
  MediaLibrarySort.dateAdded => ('heart', CupertinoIcons.heart),
  MediaLibrarySort.newEpisodes => ('sparkles', CupertinoIcons.sparkles),
};

class MediaFilterTab extends ConsumerWidget {
  const MediaFilterTab({super.key, required this.mode});
  final LibraryMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(mediaLibraryFiltersProvider(mode));
    final writer = ref.read(mediaLibraryOptionsWriterProvider);
    void set(MediaLibraryFilters next) => writer.setFilters(mode, next);
    List<(int, String)> tri(String on, String off) => [(0, context.l10n.commonOff), (1, on), (2, off)];
    return OptionsGroup(
      children: [
        PickerRow<int>(
          label: context.l10n.mediaUnwatched,
          value: f.watched,
          options: [(0, context.l10n.commonOff), (1, context.l10n.mediaUnwatched), (2, context.l10n.mediaWatched), (3, context.l10n.mediaFilterNotStarted), (4, context.l10n.mediaFilterInProgress)],
          onChanged: (v) => set(f.copyWith(watched: v)),
        ),
        PickerRow<int>(label: context.l10n.mediaFilterDownloaded, value: f.downloaded, options: tri(context.l10n.mediaFilterDownloaded, context.l10n.mediaFilterNotDownloaded), onChanged: (v) => set(f.copyWith(downloaded: v))),
        PickerRow<int>(label: context.l10n.mediaFilterCompleted, value: f.completed, options: tri(context.l10n.mediaFilterCompleted, context.l10n.mediaFilterOngoing), onChanged: (v) => set(f.copyWith(completed: v))),
        if (mode == LibraryMode.moviesTV)
          PickerRow<int>(label: context.l10n.mediaOptionKind, value: f.kind, options: [(0, context.l10n.commonOff), (1, context.l10n.mediaFilterSeries), (2, context.l10n.mediaFilterMovies)], onChanged: (v) => set(f.copyWith(kind: v))),
        PickerRow<int>(label: context.l10n.mediaTracked, value: f.tracked, options: tri(context.l10n.mediaTracked, context.l10n.mediaFilterNotTracked), onChanged: (v) => set(f.copyWith(tracked: v))),
        if (f.activeCount > 0)
          OptionsRow(
            onTap: () => set(const MediaLibraryFilters()),
            child: Text(context.l10n.mediaClearFilters, style: IosType.body.copyWith(color: const Color(0xFFFF3B30))),
          ),
      ],
    );
  }
}

class MediaSortTab extends ConsumerWidget {
  const MediaSortTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final display = ref.watch(mediaLibraryDisplayProvider);
    return OptionsGroup(
      separatorIndent: 54,
      footer: context.l10n.mediaSortFooter,
      children: [
        for (final sort in MediaLibrarySort.values)
          OptionsRow(
            onTap: () => ref.read(mediaLibraryOptionsWriterProvider).pickSort(sort),
            child: Row(
              children: [
                SortRowIcon(symbol: mediaSortSymbol(sort).$1, fallback: mediaSortSymbol(sort).$2, color: palette.onSurface),
                const SizedBox(width: 10),
                Expanded(child: Text(sort.label, style: IosType.body.copyWith(color: palette.onSurface))),
                if (display.sort == sort)
                  Icon(
                    sort.ascending(reversed: display.reversed) ? CupertinoIcons.arrow_up : CupertinoIcons.arrow_down,
                    size: 16,
                    color: palette.readableAccent(palette.card(dark: context.isDark)),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class MediaDisplayTab extends ConsumerWidget {
  const MediaDisplayTab({super.key, required this.mode, this.onOpenSections});
  final LibraryMode mode;

  /// Pushes "Library sections" inside the sheet, as the Manga sheet's Display tab does.
  final VoidCallback? onOpenSections;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final d = ref.watch(mediaLibraryDisplayProvider);
    void setBool(BoolKey key, bool v) => ref.read(boolPrefProvider(key).notifier).set(v);
    void setInt(IntKey key, int v) => ref.read(intSettingProvider(key).notifier).set(v);
    return Column(
      children: [
        OptionsGroup(
          children: [
            PickerRow<LibraryLayout>(
              label: context.l10n.mediaOptionLayout,
              value: d.layout,
              options: [for (final l in LibraryLayout.values) (l, l.title)],
              onChanged: (l) => setInt(MediaLibraryKeys.layout, l.rawValue),
            ),
            if (d.layout != LibraryLayout.list)
              Padding(
                padding: const EdgeInsets.fromLTRB(Spacing.l, 13, Spacing.l, 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(height: 22, child: Text(context.l10n.mediaGridSize, style: IosType.body.copyWith(color: palette.onSurface))),
                    const SizedBox(height: 8),
                    StepSlider(
                      value: d.gridSize,
                      min: 0.6,
                      max: 2,
                      step: 0.1,
                      semanticLabel: context.l10n.mediaGridSize,
                      minimumLabel: const GridGlyph(columns: 3),
                      maximumLabel: const GridGlyph(columns: 2),
                      onChanged: (v) => ref.read(doubleSettingProvider(MediaLibraryKeys.gridSize).notifier).set(v),
                    ),
                  ],
                ),
              ),
            PickerRow<int>(
              label: context.l10n.mediaNewEpisodesBadge,
              value: d.newBadge,
              options: [(0, context.l10n.mediaBadgeHide), (1, context.l10n.mediaBadgeNewDot), (2, context.l10n.mediaBadgeNewCount)],
              onChanged: (v) => setInt(MediaLibraryKeys.newBadge, v),
            ),
            OptionsSwitchRow(label: context.l10n.mediaDownloadBadge, value: d.downloadBadge, onChanged: (v) => setBool(MediaLibraryKeys.downloadBadge, v)),
            OptionsSwitchRow(label: context.l10n.mediaTrackerStatusBadge, value: d.trackerBadge, onChanged: (v) => setBool(MediaLibraryKeys.trackerBadge, v)),
            // The Manga sheet's `NavigationLink { LibrarySectionsView() } label: { LabeledContent("Library sections",
            // value:) }`: the media library's one overview row, Continue watching, is chosen there.
            OptionsRow(
              onTap: onOpenSections ?? () {},
              child: Row(
                children: [
                  Expanded(child: Text(context.l10n.mediaLibrarySections, style: IosType.body.copyWith(color: palette.onSurface))),
                  Text(mediaSectionsSummary(showsContinue: d.showsContinue, l10n: context.l10n), style: IosType.body.copyWith(color: palette.secondaryText)),
                  const SizedBox(width: 8),
                  Icon(CupertinoIcons.chevron_forward, size: 14, weight: 600, color: palette.secondaryText.withValues(alpha: 0.6)),
                ],
              ),
            ),
          ],
        ),
        OptionsGroup(
          header: context.l10n.mediaCategories,
          children: [
            PickerRow<MediaCategoryLayout>(
              label: context.l10n.mediaCategoryLayout,
              value: d.categoryLayout,
              options: [for (final l in MediaCategoryLayout.values) (l, l.title)],
              onChanged: (l) => setInt(MediaLibraryKeys.categoryLayout, l.index),
            ),
            OptionsSwitchRow(label: context.l10n.mediaShowNumberOfItems, value: d.showsCounts, onChanged: (v) => setBool(MediaLibraryKeys.counts, v)),
            PickerRow<bool>(
              label: context.l10n.mediaCategoryHeader,
              value: d.stickyHeaders,
              options: [(true, context.l10n.mediaHeaderStick), (false, context.l10n.mediaHeaderScrollAway)],
              onChanged: (v) => setBool(MediaLibraryKeys.stickyHeaders, v),
            ),
          ],
        ),
        if (mode == LibraryMode.anime)
          OptionsGroup(
            footer: context.l10n.mediaGroupSeasonsFooter,
            children: [
              OptionsSwitchRow(
                label: context.l10n.mediaGroupAnimeSeasons,
                value: ref.watch(boolPrefProvider(MediaLibraryKeys.groupSeasons)),
                onChanged: (v) => setBool(MediaLibraryKeys.groupSeasons, v),
              ),
            ],
          ),
      ],
    );
  }
}

/// The summary of the media "Library sections" row (as `LibrarySectionsState.summary`).
String mediaSectionsSummary({required bool showsContinue, L10n? l10n}) =>
    showsContinue ? (l10n ?? currentL10n()).mediaSectionsShownOne : (l10n ?? currentL10n()).mediaSectionsNone;

/// The media library's sections page, pushed from the Display tab: the Manga sheet's "Library sections" with the one
/// overview row the Anime and Movies & TV libraries have (native media's `Toggle("Continue watching")`).
class MediaLibrarySectionsScreen extends ConsumerWidget {
  const MediaLibrarySectionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(boolPrefProvider(MediaLibraryKeys.continueWatching));
    return SettingsPage(
      title: context.l10n.mediaLibrarySections,
      children: [
        SettingsGroup(
          header: context.l10n.mediaSectionsHeader,
          footer: context.l10n.mediaContinueWatchingFooter,
          children: [
            SettingsSwitchRow(
              title: context.l10n.mediaContinueWatching,
              value: on,
              onChanged: (v) => ref.read(boolPrefProvider(MediaLibraryKeys.continueWatching).notifier).set(v),
            ),
          ],
        ),
      ],
    );
  }
}

/// J2K's filter bar under the toolbar, for Anime and Movies & TV (iOS `LibraryFilterBar`): a row of tag groups, each
/// a pill of options; tapping one includes it (the first option) or excludes it (the second). Active groups first,
/// then Clear.
class MediaFilterBar extends ConsumerWidget {
  const MediaFilterBar({super.key, required this.mode});
  final LibraryMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final filters = ref.watch(mediaLibraryFiltersProvider(mode));
    final writer = ref.read(mediaLibraryOptionsWriterProvider);
    final groups = mediaFilterGroups(
      filters,
      movies: mode == LibraryMode.moviesTV,
      // iOS: the Tracked group shows once a tracker is logged in (or a title already has a track).
      hasTracking: ref.watch(mediaHasTrackingProvider) || ref.watch(mediaTrackBadgesProvider).isNotEmpty,
    );
    return FilterBarRow(
      background: palette.background,
      pills: [
        for (final g in groups)
          (g.key, FilterTagGroup(key: ValueKey(g.key), group: g, onSelect: (i) => writer.setFilters(mode, applyMediaFilterGroup(g.key, i, filters)))),
      ],
      trigger: Object.hashAll([for (final g in groups) (g.key, g.selected)]),
      clearAccent: filters.activeCount > 0 ? palette.readableAccent(palette.background) : null,
      onClear: () => writer.setFilters(mode, const MediaLibraryFilters()),
    );
  }
}
