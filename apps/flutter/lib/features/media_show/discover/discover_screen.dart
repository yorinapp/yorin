/// The Anime Discover page (port of `DiscoverView`): featured, continue watching, catalog rows, airing today,
/// "Because you watched", genres and each source's latest. Browse lays it under its Discover | Sources control.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/media_records.dart';
import '../../../data/db/providers.dart';
import '../../../data/db/repositories/media_repository.dart' show MediaHistoryItem;
import '../../../domain/media/player_policies.dart' show ContinueWatchingHides;
import '../../media_library/media_source_screen.dart' show MediaSourceRowScreen;
import '../../media_tracking/media_track_toasts.dart' show MediaTrackToastStyle;
import '../../media_tracking/media_tracking_providers.dart' show mediaTrackingManagerProvider;
import '../../tv/tv_state.dart' show continueWatchingHiddenProvider;
import '../../../design/theme.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../sources/media/media_models.dart';
import '../catalog/catalog_models.dart';
import '../catalog/catalog_providers.dart';
import '../detail/media_detail_screen.dart' show pushDiscoverGrid, pushSchedule, pushTitle;
import '../detail/media_playback.dart';
import '../media_target.dart';
import '../media_widgets.dart';
import 'catalog_actions.dart';
import '../../../design/widgets/gap_column.dart';
import 'discover_hero.dart';
import 'discover_layout.dart';
import 'discover_model.dart';
import 'edit_discover_sheet.dart';
import 'modern_anime_sections.dart';
import 'schedule_model.dart';
import 'see_all/see_all_feed.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../browse/modern_shelves.dart' show ModernMetrics, ModernSectionHeader;
import '../../settings/browse_layout.dart' show BrowseSection;
import '../../../design/widgets/yorin_menu.dart';
import '../../../design/widgets/yorin_page_route.dart';
import '../../../l10n/l10n.dart';

/// One Anime section of Modern Browse (iOS `ModernAnimeBrowseView.section`): AniList's rows, Schedule, "Because you
/// watched", Genres and each source's latest as Modern shelves ([ModernAnimeSection]), and Continue watching. It
/// spaces itself from the section above. [forId] returns null for an id it has no section for.
class DiscoverSection extends ConsumerWidget {
  const DiscoverSection._(this.id);
  final String id;

  static Widget? forId(String id) {
    final mapped = BrowseSection.renamed[id] ?? id;
    if (mapped == DiscoverRow.continueWatching.rawValue || ModernAnimeSections.handles(mapped)) {
      return DiscoverSection._(mapped);
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (id == DiscoverRow.continueWatching.rawValue) return const _ContinueRow(modern: true);
    return ModernAnimeSection(id: id);
  }
}

class DiscoverScreen extends ConsumerWidget {
  const DiscoverScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(discoverModelProvider);
    final model = ref.read(discoverModelProvider.notifier);
    ref.watch(discoverPrefsProvider.select((p) => Object.hashAll([...p.order, ...p.hidden.toList()..sort()])));
    final order = model.order;
    final installed = ref.watch(animeSourcesProvider); // rebuild when sources change
    final links = ref.watch(catalogLibraryProvider).links;
    return CatalogOpener(
      child: CustomScrollView(
        slivers: [
          CupertinoSliverRefreshControl(onRefresh: model.reload),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 24),
              // `LazyVStack(spacing: 26)`: a row that renders nothing adds no gap.
              child: GapColumn(
                spacing: 26,
                children: [
                  for (final id in order)
                    if (DiscoverRow.parse(id) == DiscoverRow.because)
                      for (final b in state.because)
                        _catalogRow(
                          title: context.l10n.mediaBecauseYouWatched(b.seed.title),
                          state: b.state,
                          retry: () => model.loadBecause(b.seed),
                          links: links,
                          seeAll: () => pushDiscoverGrid(
                              context, BecauseFeed(context.l10n.mediaBecauseYouWatched(b.seed.title), b.seed.anilistId)),
                        )
                    else
                      _row(context, ref, id, state, model, links, installed),
                  Center(
                    child: CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: () => showEditDiscoverSheet(context),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(CupertinoIcons.slider_horizontal_3, size: 17),
                        const SizedBox(width: 6),
                        Text(context.l10n.mediaEditDiscover, style: IosType.subheadline.semibold),
                      ]),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SliverBottomInset(),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, WidgetRef ref, String id, DiscoverState state, DiscoverModel model,
      LibraryLinks links, List<dynamic> installed) {
    final row = DiscoverRow.parse(id);
    switch (row) {
      case DiscoverRow.featured:
        return switch (state.featured) {
          LoadReady<List<CatalogMedia>>(:final value) when value.isNotEmpty => DiscoverHero(items: value),
          LoadPending<List<CatalogMedia>>() => const DiscoverHeroSkeleton(),
          _ => const SizedBox.shrink(),
        };
      case DiscoverRow.continueWatching:
        return const _ContinueRow();
      case DiscoverRow.airingToday:
        return _AiringToday(state: state.airingToday, retry: model.loadAiringToday);
      case DiscoverRow.because:
        return const SizedBox.shrink(); // Spread row by row in [build].
      case DiscoverRow.genres:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DiscoverHeader(title: model.title(id)),
          const SizedBox(height: 10),
          GenreChips(
            genres: AniListGenres.all,
            onPick: (genre) => pushDiscoverGrid(context, AniListFeed(genre, model.query(DiscoverRow.popular).copyWith(genre: genre))),
          ),
        ]);
      case DiscoverRow.trending || DiscoverRow.season || DiscoverRow.popular || DiscoverRow.topRated:
        return _catalogRow(
          title: row!.title,
          caption: row == DiscoverRow.season ? state.seasonCaption : null,
          state: state.rows[row] ?? const LoadPending(),
          retry: () => model.loadRow(row),
          links: links,
          seeAll: () => pushDiscoverGrid(context, AniListFeed(row.title, model.query(row))),
        );
      case null:
        final sourceId = DiscoverLayout.sourceIdOf(id);
        return sourceId == null ? const SizedBox.shrink() : _sourceRow(context, sourceId, model.title(id), state, model);
    }
  }

  Widget _catalogRow({
    required String title,
    String? caption,
    required Loadable<List<CatalogMedia>> state,
    required VoidCallback retry,
    required LibraryLinks links,
    VoidCallback? seeAll,
  }) =>
      switch (state) {
        LoadReady<List<CatalogMedia>>(:final value) when value.isEmpty => const SizedBox.shrink(),
        LoadReady<List<CatalogMedia>>(:final value) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DiscoverHeader(title: title, caption: caption, onSeeAll: seeAll),
            const SizedBox(height: 10),
            CatalogPosterRow(items: value, inLibrary: links.inLibrary.keys.toSet()),
          ]),
        LoadPending<List<CatalogMedia>>() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DiscoverHeader(title: title, caption: caption),
            const SizedBox(height: 10),
            const PosterRowSkeleton(),
          ]),
        LoadFailed<List<CatalogMedia>>() => RowFailedLine(title: title, onRetry: retry),
      };

  Widget _sourceRow(BuildContext context, int sourceId, String title, DiscoverState state, DiscoverModel model) {
    final s = state.sources[sourceId];
    return switch (s) {
      null => const SizedBox.shrink(),
      LoadPending<SourceLatest>() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DiscoverHeader(title: title),
          const SizedBox(height: 10),
          const PosterRowSkeleton(),
        ]),
      LoadFailed<SourceLatest>() => RowFailedLine(title: title, onRetry: () => model.loadSource(sourceId)),
      LoadReady<SourceLatest>(:final value) when value.items.isEmpty => const SizedBox.shrink(),
      LoadReady<SourceLatest>(:final value) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DiscoverHeader(
            title: title,
            caption: value.title,
            // iOS `Route.mediaSourceRow(sourceID:rowID:title:)`: that source's row on its own page.
            onSeeAll: value.rowId == null
                ? null
                : () => Navigator.of(context).push(YorinPageRoute<void>(
                      builder: (_) => MediaSourceRowScreen(sourceId: sourceId, rowId: value.rowId!, title: value.title),
                    )),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 118 / (2 / 3) + 54,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: value.items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, i) {
                final item = value.items[i];
                return SizedBox(
                  width: DiscoverMetrics.posterWidth,
                  child: MediaPosterCell(
                    title: item.title,
                    coverUrl: item.cover,
                    subtitle: MediaItemCaption.text(item),
                    onTap: () => pushTitle(
                      context,
                      MediaTarget(
                        sourceId: sourceId,
                        url: item.url,
                        title: item.title,
                        coverUrl: item.cover,
                        kind: MediaKind.anime,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ]),
    };
  }
}

/// A source item's caption (`MediaItemCaption`): the type and the year, or the sub and dub counts.
abstract final class MediaItemCaption {
  static String? text(MediaItem item) {
    final facts = [?item.type, ?item.year];
    return facts.isEmpty ? null : facts.join(' · ');
  }
}

/// The genre names, in the order Discover's chips show them.
abstract final class AniListGenres {
  static const all = [
    'Action', 'Adventure', 'Comedy', 'Drama', 'Fantasy', 'Romance', 'Sci-Fi', 'Slice of Life', 'Mystery', //
    'Supernatural', 'Sports', 'Psychological', 'Thriller', 'Horror', 'Mecha', 'Music', 'Mahou Shoujo',
  ];
}

/// Continue watching (iOS `continueRow`): the anime whose latest episode is started and not seen
/// (`continueWatching(limit: 20, kinds: [.anime])`), less the ones removed here. Removing only hides the card
/// (`ContinueWatchingStore`): history, progress and the library stay, Undo brings it back, and so does watching it.
class _ContinueRow extends ConsumerWidget {
  const _ContinueRow({this.modern = false});

  /// Modern Browse's dress (iOS `ModernContinueWatching`): the Modern header, and the section spacing above.
  final bool modern;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(discoverContinueWatchingProvider).value ?? const <MediaHistoryItem>[];
    final hides = ref.watch(continueWatchingHiddenProvider);
    final items = ContinueWatchingRow.visible(history, hides);
    if (items.isEmpty) return const SizedBox.shrink();
    final row = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (modern)
        ModernSectionHeader(title: context.l10n.mediaContinueWatching)
      else ...[
        DiscoverHeader(title: context.l10n.mediaContinueWatching),
        const SizedBox(height: 10),
      ],
      SizedBox(
        height: 260 * 9 / 16 + 56,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(width: 14),
          itemBuilder: (context, i) {
            final item = items[i];
            return GestureDetector(
              onTap: () => MediaPlayback.resume(context, ref, item),
              onLongPress: () {
                HapticFeedback.mediumImpact();
                showYorinMenu(context, [
                  YorinMenuAction(
                    label: context.l10n.mediaTabDetails,
                    icon: CupertinoIcons.info_circle,
                    onTap: () => pushTitle(context, _target(item.media)),
                  ),
                  YorinMenuAction(
                    label: context.l10n.mediaRemoveFromContinueWatching,
                    icon: CupertinoIcons.xmark_circle,
                    destructive: true,
                    onTap: () => ContinueWatchingRow.remove(ref, item),
                  ),
                ]);
              },
              child: Stack(children: [
                ContinueWatchingCard(item: item),
                Positioned(top: 0, right: 0, child: ContinueWatchingRemoveX(item: item)),
              ]),
            );
          },
        ),
      ),
    ]);
    return modern ? Padding(padding: const EdgeInsets.only(top: ModernMetrics.sectionSpacing), child: row) : row;
  }

  static MediaTarget _target(MediaRecord m) =>
      MediaTarget(sourceId: m.sourceId, url: m.url, title: m.title, coverUrl: m.thumbnailUrl, kind: m.kind);
}

/// Discover's Continue watching, live: anime only, at most 20 (iOS `DiscoverModel.continueWatching`).
final discoverContinueWatchingProvider = StreamProvider<List<MediaHistoryItem>>(
  (ref) => ref.watch(mediaRepositoryProvider).watchContinueWatching(limit: 20, kinds: const {MediaKind.anime}),
);

/// The rules of Continue watching's removals (iOS `ContinueWatchingStore`).
abstract final class ContinueWatchingRow {
  /// The cards still shown, in order.
  static List<MediaHistoryItem> visible(List<MediaHistoryItem> items, ContinueWatchingHides hides) =>
      hides.visible(items, (i) => i.media.id ?? 0, (i) => i.history.lastSeen);

  /// When a removal hides the card from: its last watch or now, whichever is later, so a later watch brings it back.
  static int hiddenAt(MediaHistoryItem item, int nowMs) => item.history.lastSeen > nowMs ? item.history.lastSeen : nowMs;

  /// Hides the card and offers Undo in the app's toast.
  static void remove(WidgetRef ref, MediaHistoryItem item) {
    final id = item.media.id;
    if (id == null) return;
    HapticFeedback.selectionClick();
    final hides = ref.read(continueWatchingHiddenProvider.notifier);
    hides.hide(id, nowMs: hiddenAt(item, DateTime.now().millisecondsSinceEpoch));
    ref.read(mediaTrackingManagerProvider)?.toasts.show(
      currentL10n().mediaRemovedFromContinueWatching(item.media.title),
      style: MediaTrackToastStyle.success,
      actionTitle: currentL10n().mediaUndo,
      action: () async => hides.unhide(id),
    );
  }
}

/// The small X in a Continue watching card's corner (iOS `ContinueWatchingRemoveX`): 26-point glass circle, 6 in.
class ContinueWatchingRemoveX extends ConsumerWidget {
  const ContinueWatchingRemoveX({super.key, required this.item});
  final MediaHistoryItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Semantics(
        button: true,
        label: context.l10n.mediaRemoveTitleFromContinueWatching(item.media.title),
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => ContinueWatchingRow.remove(ref, item),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Container(
              width: 26,
              height: 26,
              decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
              child: const Icon(CupertinoIcons.xmark, size: 11, weight: 700, color: Color(0xFFFFFFFF)),
            ),
          ),
        ),
      );
}

class _AiringToday extends StatefulWidget {
  const _AiringToday({required this.state, required this.retry});
  final Loadable<List<AiringEntry>> state;
  final VoidCallback retry;

  @override
  State<_AiringToday> createState() => _AiringTodayState();
}

class _AiringTodayState extends State<_AiringToday> {
  Timer? _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => setState(() => _now = DateTime.now()));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = context.l10n.mediaRowAiringToday;
    return switch (widget.state) {
      LoadPending<List<AiringEntry>>() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DiscoverHeader(title: title),
          SizedBox(height: 10),
          PosterRowSkeleton(),
        ]),
      LoadFailed<List<AiringEntry>>() => RowFailedLine(title: title, onRetry: widget.retry),
      LoadReady<List<AiringEntry>>(:final value) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DiscoverHeader(title: title, onSeeAll: () => pushSchedule(context)),
          const SizedBox(height: 10),
          Builder(builder: (context) {
            final ordered = ScheduleModel.todayOrder(value, _now);
            if (ordered.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(context.l10n.mediaNothingAirsToday,
                    style: IosType.subheadline.copyWith(color: context.palette.secondaryText)),
              );
            }
            return SizedBox(
              height: 118 / (2 / 3) + 54,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: ordered.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, i) => SizedBox(
                  width: DiscoverMetrics.posterWidth,
                  child: CatalogPosterButton(
                    media: ordered[i].media,
                    caption: ScheduleModel.posterCaption(ordered[i], _now),
                  ),
                ),
              ),
            );
          }),
        ]),
    };
  }
}
