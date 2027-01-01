/// Modern Browse's Anime sections (iOS `ModernAnimeBrowseView.section`): AniList's rows, "Because you watched", the
/// Schedule shelf and each source's latest as `ModernShelf`s in Customize Browse's card style and cover size, under
/// `ModernSectionHeader`s; Genres under the same header. Continue watching is Discover's row in its Modern dress.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/media_records.dart' show MediaKind;
import '../../browse/modern_shelves.dart';
import '../../library/anchored_menu.dart';
import '../../library/library_modes.dart';
import '../../media_library/media_source_screen.dart' show MediaSourceRowScreen;
import '../../settings/browse_layout.dart';
import '../../sources/source_widgets.dart' show SourceIconView;
import '../../../domain/manga.dart' show SourceManga;
import '../catalog/catalog_models.dart';
import '../catalog/catalog_providers.dart';
import '../detail/media_detail_screen.dart' show pushDiscoverGrid, pushSchedule, pushTitle;
import '../media_target.dart';
import '../media_widgets.dart';
import 'catalog_actions.dart';
import 'discover_layout.dart';
import 'discover_model.dart';
import 'discover_screen.dart' show AniListGenres, MediaItemCaption;
import 'schedule_model.dart';
import 'see_all/see_all_feed.dart';
import '../../../design/widgets/yorin_page_route.dart';
import '../../sources/source_group_rows.dart';
import '../../../l10n/l10n.dart';

/// The section ids [ModernAnimeSection] draws.
abstract final class ModernAnimeSections {
  static bool handles(String id) =>
      id == BrowseSection.schedule ||
      id == DiscoverRow.because.rawValue ||
      id == DiscoverRow.genres.rawValue ||
      DiscoverRow.catalogRows.any((r) => r.rawValue == id) ||
      DiscoverLayout.sourceIdOf(id) != null;

  /// A catalog title as a shelf card (iOS `ModernAnimeBrowseView.item`): AniList id as the key, banner as the art.
  static ShelfItem item(CatalogMedia media, {String? caption, bool inLibrary = false, String? badge, bool live = false}) =>
      ShelfItem(
        sourceId: 0,
        manga: SourceManga(url: '${media.id}', title: media.title, thumbnailUrl: media.cover),
        subtitle: caption ?? media.posterCaption,
        art: media.banner,
        inLibrary: inLibrary,
        badge: badge,
        badgeIsLive: live,
      );

  /// iOS catalog item menu: Watch, Info and Plan to watch, with their symbols.
  static List<MenuEntry> itemMenu(CatalogActions actions, CatalogMedia media, [L10n? l10n]) => [
        MenuAction(label: (l10n ?? currentL10n()).mediaWatch, icon: CupertinoIcons.play_fill, symbol: 'play.fill', onTap: () => actions.open(media)),
        MenuAction(label: (l10n ?? currentL10n()).mediaInfo, icon: CupertinoIcons.info_circle, symbol: 'info.circle', onTap: () => actions.info(media)),
        MenuAction(label: (l10n ?? currentL10n()).mediaPlanToWatch, icon: CupertinoIcons.plus, symbol: 'plus', onTap: () => actions.addToPlan(media)),
      ];
}

/// One Anime section of Modern Browse; it adds the page's section spacing above itself and leaves itself out (with
/// no gap) when there is nothing to show.
class ModernAnimeSection extends ConsumerWidget {
  const ModernAnimeSection({super.key, required this.id});
  final String id;

  static Widget _spaced(Widget child) =>
      Padding(padding: const EdgeInsets.only(top: ModernMetrics.sectionSpacing), child: child);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(browseLayoutProvider(LibraryMode.anime));
    final state = ref.watch(discoverModelProvider);
    final model = ref.read(discoverModelProvider.notifier);
    final inLibrary = ref.watch(catalogLibraryProvider).links.inLibrary.keys.toSet();
    final actions = CatalogActions.of(context);

    Widget? catalogShelf({
      required String title,
      String? caption,
      required Loadable<List<CatalogMedia>> state,
      required VoidCallback retry,
      VoidCallback? seeAll,
    }) {
      final items = switch (state) {
        LoadReady<List<CatalogMedia>>(:final value) => value,
        _ => const <CatalogMedia>[],
      };
      if (state is LoadReady<List<CatalogMedia>> && items.isEmpty) return null;
      CatalogMedia? find(ShelfItem shelf) => items.where((m) => '${m.id}' == shelf.manga.url).firstOrNull;
      return ModernShelf(
        title: title,
        header: ModernSectionHeader(title: title, caption: caption, onSeeAll: seeAll),
        items: [for (final m in items) ModernAnimeSections.item(m, inLibrary: inLibrary.contains(m.id))],
        style: layout.cardStyle,
        size: layout.coverSize,
        loading: state is LoadPending<List<CatalogMedia>>,
        error: state is LoadFailed<List<CatalogMedia>> ? state.message : null,
        onRetry: retry,
        onOpen: (shelf) {
          final media = find(shelf);
          if (media != null) actions.open(media);
        },
        onLongPress: (anchor, shelf) {
          final media = find(shelf);
          if (media != null) showAnchoredMenu(anchor, ModernAnimeSections.itemMenu(actions, media, context.l10n));
        },
      );
    }

    if (id == BrowseSection.schedule) {
      return _spaced(_ScheduleShelf(style: layout.cardStyle, size: layout.coverSize, inLibrary: inLibrary));
    }
    if (id == DiscoverRow.because.rawValue) {
      final shelves = [
        for (final row in state.because)
          ?catalogShelf(
            title: context.l10n.mediaBecauseYouWatched(row.seed.title),
            state: row.state,
            retry: () => model.loadBecause(row.seed),
            seeAll: () => pushDiscoverGrid(
                context, BecauseFeed(context.l10n.mediaBecauseYouWatched(row.seed.title), row.seed.anilistId)),
          ),
      ];
      if (shelves.isEmpty) return const SizedBox.shrink();
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final s in shelves) _spaced(s)]);
    }
    if (id == DiscoverRow.genres.rawValue) {
      return _spaced(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ModernSectionHeader(title: context.l10n.mediaGenres),
        GenreChips(
          genres: AniListGenres.all,
          onPick: (genre) => pushDiscoverGrid(context, AniListFeed(genre, model.query(DiscoverRow.popular).copyWith(genre: genre))),
        ),
      ]));
    }
    final row = DiscoverRow.parse(id);
    if (row != null && DiscoverRow.catalogRows.contains(row)) {
      final shelf = catalogShelf(
        title: row.title,
        caption: row == DiscoverRow.season ? state.seasonCaption : null,
        state: state.rows[row] ?? const LoadPending(),
        retry: () => model.loadRow(row),
        seeAll: () => pushDiscoverGrid(context, AniListFeed(row.title, model.query(row))),
      );
      return shelf == null ? const SizedBox.shrink() : _spaced(shelf);
    }
    final sourceId = DiscoverLayout.sourceIdOf(id);
    if (sourceId != null) return _sourceShelf(context, ref, sourceId, layout, state, model);
    return const SizedBox.shrink();
  }

  /// iOS `sourceShelf`: the source's latest, its icon, the row's name as the caption ("Latest" without one), See all
  /// when the source names the row; no item menu.
  Widget _sourceShelf(
    BuildContext context,
    WidgetRef ref,
    int sourceId,
    BrowseLayout layout,
    DiscoverState state,
    DiscoverModel model,
  ) {
    // The shelf is stored under one of the source's languages; show the one it opens in.
    final row = ref.watch(animeSourceRowsProvider).where((r) => r.contains(sourceId)).firstOrNull;
    final shelfId = sourceId;
    sourceId = row?.openId ?? shelfId;
    final s = state.sources[sourceId];
    if (s == null) return const SizedBox.shrink();
    final info = ref.watch(browseMediaPinSourcesProvider(LibraryMode.anime)).where((p) => p.id == '$sourceId').firstOrNull;
    final name = info?.name ?? context.l10n.mediaSourceFallback;
    final latest = s is LoadReady<SourceLatest> ? s.value : null;
    if (latest != null && latest.items.isEmpty) return const SizedBox.shrink();
    final items = latest?.items ?? const [];
    final rowId = latest?.rowId;
    return _spaced(ModernShelf(
      title: name,
      header: ModernSectionHeader(
        title: name,
        caption: (latest?.title.isNotEmpty ?? false) ? latest!.title : context.l10n.mediaLatest,
        icon: SourceIconView(name: name, url: info?.iconUrl, size: 30),
        trailing: row == null ? null : tileLanguageMenu<BrowseAnimeSource>(context, row, id: sourceId, idOf: (s) => s.id, langOf: (s) => s.lang),
        onSeeAll: rowId == null
            ? null
            : () => Navigator.of(context).push(YorinPageRoute<void>(
                  builder: (_) => MediaSourceRowScreen(sourceId: sourceId, rowId: rowId, title: latest?.title ?? name),
                )),
      ),
      items: [
        for (final (i, m) in items.indexed)
          ShelfItem(
            sourceId: sourceId,
            manga: SourceManga(url: '$i', title: m.title, thumbnailUrl: m.cover),
            subtitle: MediaItemCaption.text(m),
          ),
      ],
      style: layout.cardStyle,
      size: layout.coverSize,
      loading: s is LoadPending<SourceLatest>,
      error: s is LoadFailed<SourceLatest> ? s.message : null,
      onRetry: () => model.loadSource(sourceId),
      onOpen: (shelf) {
        final index = int.tryParse(shelf.manga.url);
        if (index == null || index >= items.length) return;
        final m = items[index];
        pushTitle(
          context,
          MediaTarget(sourceId: sourceId, url: m.url, title: m.title, coverUrl: m.cover, kind: MediaKind.anime),
        );
      },
    ));
  }
}

/// Anime's Schedule shelf (iOS `ModernScheduleShelf`): what airs today, then the rest of the week, with a time badge
/// on each cover; a tap opens the title through the matcher, See all opens the full Schedule.
class _ScheduleShelf extends ConsumerWidget {
  const _ScheduleShelf({required this.style, required this.size, required this.inLibrary});
  final BrowseCardStyle style;
  final BrowseCoverSize size;
  final Set<int> inLibrary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(modernScheduleProvider);
    final actions = CatalogActions.of(context);
    final slots = BrowseScheduleLogic.slots(state.value ?? const [], DateTime.now());
    CatalogMedia? find(ShelfItem shelf) => slots.where((s) => '${s.entry.id}' == shelf.manga.url).firstOrNull?.entry.media;
    return Semantics(
      identifier: 'browse.modern.schedule',
      child: ModernShelf(
        title: context.l10n.mediaSchedule,
        header: ModernSectionHeader(
          title: context.l10n.mediaSchedule,
          caption: context.l10n.mediaScheduleCaption,
          onSeeAll: () => pushSchedule(context),
        ),
        emptyText: context.l10n.mediaNothingAirsThisWeek,
        items: [
          for (final slot in slots)
            ShelfItem(
              sourceId: 0,
              manga: SourceManga(url: '${slot.entry.id}', title: slot.entry.media.title, thumbnailUrl: slot.entry.media.cover),
              subtitle: context.l10n.mediaEpisodeNumber('${slot.entry.episode}'),
              art: slot.entry.media.banner,
              inLibrary: inLibrary.contains(slot.entry.media.id),
              badge: slot.badge,
              badgeIsLive: slot.isLive,
            ),
        ],
        style: style,
        size: size,
        loading: state.isLoading && !state.hasValue,
        error: state.hasValue ? null : state.error,
        onRetry: () => ref.invalidate(modernScheduleProvider),
        onOpen: (shelf) {
          final media = find(shelf);
          if (media != null) actions.open(media);
        },
        onLongPress: (anchor, shelf) {
          final media = find(shelf);
          if (media != null) showAnchoredMenu(anchor, ModernAnimeSections.itemMenu(actions, media, context.l10n));
        },
      ),
    );
  }
}
