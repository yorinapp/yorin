/// Browse > Discover in Movies & TV: the rows in the user's order, then Edit Discover. Loading rows pulse, a failed
/// row is one quiet line with Retry, empty rows are left out (port of `TVDiscoverView.swift`).
library;

import 'package:yorin/design/widgets/glass.dart' show GlassBackdrop;
import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../browse/modern_shelves.dart' show ModernMetrics, ModernSectionHeader;
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/sf_symbol.dart';
import '../../../data/db/repositories/media_repository.dart' show MediaHistoryItem;
import '../../../design/widgets/yorin_menu.dart';
import '../../media_show/detail/media_playback.dart' show MediaPlayback;
import '../../media_show/discover/discover_screen.dart' show ContinueWatchingRemoveX, ContinueWatchingRow;
import '../../media_show/media_target.dart';
import '../../media_show/media_widgets.dart';
import '../../tv/tv_state.dart' show continueWatchingHiddenProvider;
import '../core/stremio_addons.dart';
import '../core/stremio_manifest.dart';
import '../core/stremio_models.dart';
import '../core/tv_discover_rows.dart';
import '../data/anime_detect_store.dart';
import '../data/stremio_hub.dart';
import 'stremio_nav.dart';
import 'tv_discover_model.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../../design/haptics.dart';
import '../../../design/widgets/detent_sheet.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../media_tracking/media_track_toasts.dart' show MediaTrackToastStyle;
import '../../media_tracking/media_tracking_providers.dart' show mediaTrackingManagerProvider;
import '../../../l10n/l10n.dart';

class TvDiscoverScreen extends ConsumerStatefulWidget {
  const TvDiscoverScreen({super.key});

  @override
  ConsumerState<TvDiscoverScreen> createState() => _TvDiscoverScreenState();
}

class _TvDiscoverScreenState extends ConsumerState<TvDiscoverScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(tvDiscoverProvider.notifier).start());
  }

  @override
  Widget build(BuildContext context) {
    final model = ref.watch(tvDiscoverProvider);
    final notifier = ref.read(tvDiscoverProvider.notifier);
    final prefs = ref.watch(tvDiscoverPrefsProvider);
    // Rebuild when the installed add-ons change (a new catalog row, a switched-off add-on).
    ref.listen(stremioHubProvider.select((s) => s.addons.length), (_, _) => notifier.start());
    final palette = context.palette;
    final order = [
      for (final id in notifier.available())
        if (!prefs.hidden.contains(id)) id,
    ];
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        CupertinoSliverRefreshControl(onRefresh: notifier.reload),
        SliverPadding(
          padding: const EdgeInsets.only(top: 6, bottom: 24),
          sliver: SliverList.list(
            children: [
              for (final id in order) ...tvDiscoverRowWidgets(context, id, model, notifier),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Center(
                  child: CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => _edit(context),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(CupertinoIcons.slider_horizontal_3, size: 16, color: palette.primary),
                        const SizedBox(width: 6),
                        Text(context.l10n.browseEditDiscover, style: IosType.subheadline.semibold.copyWith(color: palette.primary)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }


  /// `.presentationDetents([.medium, .large])`: opens at half height and drags to full.
  void _edit(BuildContext context) {
    showDetentSheet<void>(context, builder: (_) => const TvEditDiscoverSheet());
  }
}

/// A horizontal row of add-on posters (118 wide) with `2010 · ★ 8.8` under each.
class TvPosterRow extends ConsumerWidget {
  const TvPosterRow({super.key, required this.items});
  final List<StremioMetaPreview> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(animeDetectStoreProvider);
    return SizedBox(
      height: DiscoverMetrics.posterWidth / coverAspectRatio + 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) => SizedBox(
          width: DiscoverMetrics.posterWidth,
          child: TvPosterButton(item: items[index], isAnime: store.isAnime(items[index].id)),
        ),
      ),
    );
  }
}

class TvPosterButton extends ConsumerWidget {
  const TvPosterButton({super.key, required this.item, this.isAnime = false});
  final StremioMetaPreview item;
  final bool isAnime;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MediaPosterCell(
    title: item.name,
    coverUrl: item.poster,
    subtitle: TvDiscoverText.caption(item, isAnime: isAnime),
    onTap: () => ref.read(stremioOpenTitleProvider)(context, TvDiscoverNotifier.target(item)),
  );
}

/// iOS `TVDiscoverView.continueRow`: the cards [ContinueWatchingRow.visible] keeps (removed ones stay hidden), each
/// with the corner X and a menu with Details and "Remove from Continue watching". A tap resumes; when that fails the
/// title page opens. Draws nothing (and no spacing) when every card is hidden.
class TvContinueRow extends ConsumerWidget {
  const TvContinueRow({super.key, required this.items, this.bottomSpacing = 26, this.modern = false});
  final List<MediaHistoryItem> items;
  final double bottomSpacing;

  /// Modern Browse's dress (iOS `ModernContinueWatching`): the Modern header, the section spacing above, none below.
  final bool modern;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible = ContinueWatchingRow.visible(items, ref.watch(continueWatchingHiddenProvider));
    if (visible.isEmpty) return const SizedBox.shrink();
    final notifier = ref.read(tvDiscoverProvider.notifier);
    void details(MediaHistoryItem item) => ref.read(stremioOpenTitleProvider)(context, _target(item));
    Future<void> resume(MediaHistoryItem item) async {
      try {
        await MediaPlayback.resume(context, ref, item);
      } catch (_) {
        if (context.mounted) details(item);
      }
    }

    return Padding(
      padding: modern ? const EdgeInsets.only(top: ModernMetrics.sectionSpacing) : EdgeInsets.only(bottom: bottomSpacing),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (modern)
            ModernSectionHeader(title: context.l10n.browseRowContinueWatching)
          else ...[
            DiscoverHeader(title: notifier.title(TvDiscoverRows.continueWatching)),
            const SizedBox(height: 10),
          ],
          SizedBox(
            height: 260 / 1.6 + 60,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: visible.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, index) {
                final item = visible[index];
                return YorinContextMenu(
                  onTap: () => resume(item),
                  entries: () => [
                    YorinMenuAction(
                      label: context.l10n.browseDetails,
                      icon: CupertinoIcons.info_circle,
                      symbol: 'info.circle',
                      onTap: () => details(item),
                    ),
                    YorinMenuAction(
                      label: context.l10n.browseRemoveFromContinue,
                      icon: CupertinoIcons.xmark_circle,
                      symbol: 'xmark.circle',
                      destructive: true,
                      onTap: () => ContinueWatchingRow.remove(ref, item),
                    ),
                  ],
                  child: Stack(children: [
                    ContinueWatchingCard(item: item),
                    Positioned(top: 0, right: 0, child: ContinueWatchingRemoveX(item: item)),
                  ]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  static MediaTarget _target(MediaHistoryItem item) => MediaTarget(
        sourceId: item.media.sourceId,
        url: item.media.url,
        title: item.media.title,
        coverUrl: item.media.thumbnailUrl,
        kind: item.media.kind,
      );
}

class _HeroSkeleton extends StatelessWidget {
  const _HeroSkeleton();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(horizontal: 16),
    child: AspectRatio(aspectRatio: 16 / 10, child: SkeletonShape(radius: 18)),
  );
}

/// The hero: up to six top rated movies with a background, 16:10 cards with the neighbours peeking. Facts line (two
/// genres, year), a white Watch capsule (opens the page) and a round + (adds to the library). A tap on the card opens
/// the page. It turns by itself every 7 seconds unless the user is dragging.
class TvDiscoverHero extends StatefulWidget {
  const TvDiscoverHero({super.key, required this.items});
  final List<StremioMetaPreview> items;

  @override
  State<TvDiscoverHero> createState() => _TvDiscoverHeroState();
}

class _TvDiscoverHeroState extends State<TvDiscoverHero> {
  final _controller = PageController(viewportFraction: 0.92);
  Timer? _timer;
  var _page = 0;
  var _dragging = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 7), (_) => _advance());
  }

  void _advance() {
    if (!mounted || _dragging || widget.items.length < 2 || !_controller.hasClients) return;
    final next = (_page + 1) % widget.items.length;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _controller.jumpToPage(next);
    } else {
      _controller.animateToPage(next, duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final width = MediaQuery.sizeOf(context).width;
    final cardWidth = (width * 0.92).clamp(0.0, 720.0);
    return Column(
      children: [
        SizedBox(
          height: cardWidth / 1.6,
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n is ScrollStartNotification && n.dragDetails != null) _dragging = true;
              if (n is ScrollEndNotification) _dragging = false;
              return false;
            },
            child: PageView.builder(
              controller: _controller,
              itemCount: widget.items.length,
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (context, index) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: TvHeroCard(item: widget.items[index]),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var dot = 0; dot < widget.items.length; dot++)
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: palette.onSurface.withValues(alpha: dot == _page ? 0.75 : 0.2),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class TvHeroCard extends ConsumerWidget {
  const TvHeroCard({super.key, required this.item});
  final StremioMetaPreview item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open() => ref.read(stremioOpenTitleProvider)(context, TvDiscoverNotifier.target(item));
    final facts = [...item.genres.take(2), if (item.year != null) '${item.year}'].join(' · ');
    return GestureDetector(
      onTap: open,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          fit: StackFit.expand,
          children: [
            MediaImage(url: item.background, seed: item.name),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.25, 0.6, 1],
                  colors: [Color(0x00000000), Color(0x73000000), Color(0xD9000000)],
                ),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // VStack(spacing: 6): no gap above the title when there are no facts.
                  if (facts.isNotEmpty) ...[
                    Text(facts, style: IosType.footnote.medium.copyWith(color: const Color(0xCCFFFFFF))),
                    const SizedBox(height: 6),
                  ],
                  Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.title2.bold.copyWith(color: const Color(0xFFFFFFFF)),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      GestureDetector(
                        onTap: open,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          decoration: const ShapeDecoration(color: Color(0xFFFFFFFF), shape: StadiumBorder()),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(CupertinoIcons.play_fill, size: 13, color: Color(0xFF000000)),
                              const SizedBox(width: 6),
                              Text(context.l10n.browseWatch, style: IosType.subheadline.semibold.copyWith(color: const Color(0xFF000000))),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Semantics(
                        button: true,
                        label: context.l10n.browseAddToLibrary,
                        child: GestureDetector(
                          onTap: () async {
                            final added = await ref.read(tvDiscoverProvider.notifier).addToLibrary(item);
                            Haptics.play(added ? HapticEvent.success : HapticEvent.failure);
                            ref.read(mediaTrackingManagerProvider)?.toasts.show(
                                  TvDiscoverToasts.added(item.name, added: added),
                                  style: added ? MediaTrackToastStyle.success : MediaTrackToastStyle.failure,
                                );
                          },
                          // `.glassBackground(.ultraThinMaterial, solid: .black.opacity(0.5), in: Circle())` with a
                          // white 0.35 stroke and a body-semibold plus.
                          child: ClipOval(
                            child: GlassBackdrop(
                              filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                              child: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  // `.ultraThinMaterial`: a blur under a thin wash (Flutter has no Reduce Transparency to
                                  // switch to the solid 50% black).
                                  color: context.isDark ? const Color(0x52252525) : const Color(0x4DF2F2F2),
                                  border: Border.all(color: const Color(0x59FFFFFF)),
                                ),
                                alignment: Alignment.center,
                                child: const SfSymbol(
                                  'plus',
                                  size: 17,
                                  weight: FontWeight.w600,
                                  color: Color(0xFFFFFFFF),
                                  fallback: CupertinoIcons.add,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The hero's + toast text (iOS `TVHero`).
abstract final class TvDiscoverToasts {
  static String added(String name, {required bool added}) =>
      added ? currentL10n().browseAddedToYourLibrary(name) : currentL10n().browseCouldNotAdd(name);
}

/// Edit Discover for Movies & TV: every row with a switch, drag to reorder, Reset in the bar.
class TvEditDiscoverSheet extends ConsumerWidget {
  const TvEditDiscoverSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(tvDiscoverPrefsProvider);
    final prefs = ref.read(tvDiscoverPrefsProvider);
    final notifier = ref.read(tvDiscoverProvider.notifier);
    ref.watch(tvDiscoverProvider);
    final ids = notifier.available();
    final palette = context.palette;
    // A NavigationStack sheet: Reset leading, Done trailing, the insetGrouped list in edit mode.
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        automaticallyImplyLeading: false,
        backgroundColor: palette.background,
        border: null,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: () => ref.read(tvDiscoverPrefsProvider.notifier).resetLayout(),
          child: Text(context.l10n.browseReset, style: IosType.body.copyWith(color: palette.primary)),
        ),
        middle: Text(context.l10n.browseEditDiscover),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonDone, style: IosType.body.semibold.copyWith(color: palette.primary)),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: ListView(
      padding: const EdgeInsets.only(top: Spacing.m, bottom: Spacing.xxl).plusBottomInset(context),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: ColoredBox(
              color: palette.card(dark: context.isDark),
              child: _SwitchRowsList(
                ids: ids,
                titleOf: notifier.editTitle,
                isOn: (id) => !prefs.hidden.contains(id),
                onToggle: (id) => ref.read(tvDiscoverPrefsProvider.notifier).toggle(id),
                onReorder: (newOrder) => ref.read(tvDiscoverPrefsProvider.notifier).setOrder(newOrder),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.xl, Spacing.s, Spacing.xl, 0),
          child: Text(
            context.l10n.browseDragToReorder,
            style: IosType.footnote.copyWith(color: palette.secondaryText),
          ),
        ),
      ],
        ),
      ),
    );
  }
}

/// A shrink-wrapped reorderable list of switch rows.
class _SwitchRowsList extends StatelessWidget {
  const _SwitchRowsList({
    required this.ids,
    required this.titleOf,
    required this.isOn,
    required this.onToggle,
    required this.onReorder,
  });

  final List<String> ids;
  final String Function(String) titleOf;
  final bool Function(String) isOn;
  final void Function(String) onToggle;
  final void Function(List<String>) onReorder;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ReorderableList(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: ids.length,
      onReorderItem: (oldIndex, newIndex) {
        final list = [...ids];
        list.insert(newIndex, list.removeAt(oldIndex));
        onReorder(list);
      },
      itemBuilder: (context, index) {
        final id = ids[index];
        return Container(
          key: ValueKey(id),
          constraints: const BoxConstraints(minHeight: 48),
          decoration: BoxDecoration(
            border: index == 0 ? null : Border(top: BorderSide(color: palette.separator, width: 0.5)),
          ),
          padding: const EdgeInsets.only(left: Spacing.l, right: Spacing.s),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  titleOf(id),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.body.copyWith(color: palette.onSurface),
                ),
              ),
              CupertinoSwitch(value: isOn(id), onChanged: (_) => onToggle(id)),
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding: const EdgeInsets.all(Spacing.m),
                  child: Icon(CupertinoIcons.line_horizontal_3, size: 18, color: palette.secondaryText),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// See all for an add-on catalog: an adaptive 112 grid paged with `skip`, capsules for the type (when the add-on has
/// the same catalog for the other type) and the genre (when the catalog has genre options).
class TvCatalogGridScreen extends ConsumerStatefulWidget {
  const TvCatalogGridScreen({super.key, required this.query});
  final TvCatalogQuery query;

  @override
  ConsumerState<TvCatalogGridScreen> createState() => _TvCatalogGridScreenState();
}

class _TvCatalogGridScreenState extends ConsumerState<TvCatalogGridScreen> {
  late TvCatalogQuery _query = widget.query;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 600) ref.read(tvCatalogGridProvider(_query).notifier).loadMore();
    });
    Future.microtask(() => ref.read(tvCatalogGridProvider(_query).notifier).reload());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _change(TvCatalogQuery next) {
    setState(() => _query = next);
    Future.microtask(() => ref.read(tvCatalogGridProvider(next).notifier).reload());
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = ref.watch(tvCatalogGridProvider(_query));
    // iOS `TVPosterButton` captions through `TVDiscoverModel.caption`, which leads with "Anime" in the grid too.
    final anime = ref.watch(animeDetectStoreProvider);
    final notifier = ref.read(tvCatalogGridProvider(_query).notifier);
    final addon = notifier.addon;
    final catalog = notifier.catalog;
    // LazyVGrid(.adaptive(minimum: 112), spacing 12) inside 16-point padding: as many columns as fit 112 points
    // with 12 between them.
    final width = MediaQuery.sizeOf(context).width - 32;
    final columns = TvCatalogGridLayout.columns(width);
    final tile = (width - 12 * (columns - 1)) / columns;
    final scaler = MediaQuery.textScalerOf(context);
    // MediaPosterCell's natural height: the 2:3 poster, 6 points, two caption lines and the caption2 subtitle.
    final height = tile * 1.5 + 6 + scaler.scale(12) * 1.2 * 2 + 2 + scaler.scale(11) * 1.2;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(_query.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        backgroundColor: palette.background.withValues(alpha: 0.92),
      ),
      child: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverToBoxAdapter(child: _filters(addon, catalog)),
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 12,
                mainAxisSpacing: 16,
                mainAxisExtent: height,
              ),
              itemCount: state.items.length,
              itemBuilder: (context, index) => TvPosterButton(item: state.items[index], isAnime: anime.isAnime(state.items[index].id)),
            ),
          ),
          if (state.loading) const SliverToBoxAdapter(child: LoadingPad()),
          if (state.failed != null && state.items.isEmpty)
            SliverToBoxAdapter(child: RowFailedLine(title: state.failed!, onRetry: notifier.reload)),
          SliverPadding(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 16)),
        ],
      ),
    );
  }

  Widget _filters(StremioAddonRef? addon, StremioCatalog? catalog) {
    if (addon == null || catalog == null) return const SizedBox.shrink();
    final sibling = TvDiscoverRows.sibling(addon, catalog);
    final genres = catalog.genreOptions;
    if (sibling == null && genres.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: SizedBox(
        height: 36,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            if (sibling != null) ...[
              _GridCapsule(label: TvDiscoverText.typeName(catalog.type), selected: true, onTap: () {}),
              const SizedBox(width: 8),
              _GridCapsule(
                label: TvDiscoverText.typeName(sibling.type),
                onTap: () => _change(
                  _query.copyWith(type: sibling.type, genre: sibling.genreOptions.contains(_query.genre ?? '') ? _query.genre : null),
                ),
              ),
              const SizedBox(width: 8),
            ],
            // iOS `Menu`: a pull-down anchored to the capsule, "Any" unless the catalog requires a genre.
            if (genres.isNotEmpty)
              Center(
                child: YorinMenuButton(
                  entries: () => [
                    if (!catalog.genreRequired) YorinMenuAction(label: context.l10n.browseAny, onTap: () => _change(_query.copyWith(genre: null))),
                    for (final genre in catalog.genreOptions)
                      YorinMenuAction(label: genre, onTap: () => _change(_query.copyWith(genre: genre))),
                  ],
                  child: _GridCapsule(label: _query.genre ?? context.l10n.browseAnyGenre, trailing: CupertinoIcons.chevron_down),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// iOS `TVCatalogGridView`'s grid: `GridItem(.adaptive(minimum: 112), spacing: 12)`.
abstract final class TvCatalogGridLayout {
  static int columns(double width) => ((width + 12) / (112 + 12)).floor().clamp(1, 12);
}

/// iOS `TVCatalogGridView.capsule`: subheadline medium, 14 by 8 points, the label colour when selected and 7 % of
/// it otherwise. With [trailing], the genre menu's label (title and a chevron).
class _GridCapsule extends StatelessWidget {
  const _GridCapsule({required this.label, this.onTap, this.selected = false, this.trailing});
  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = selected ? palette.background : palette.onSurface;
    final body = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: selected ? palette.onSurface : palette.onSurface.withValues(alpha: 0.07),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: IosType.subheadline.copyWith(fontWeight: FontWeight.w500, color: color)),
        if (trailing != null) ...[
          const SizedBox(width: 6),
          Icon(trailing, size: 13, color: color),
        ],
      ]),
    );
    if (onTap == null) return body;
    return GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: body);
  }
}

/// A spinner with room around it.
class LoadingPad extends StatelessWidget {
  const LoadingPad({super.key});

  @override
  Widget build(BuildContext context) => const Padding(padding: EdgeInsets.all(16), child: Center(child: CupertinoActivityIndicator()));
}


/// One Discover row as widgets (also the sections of Modern Browse in Movies & TV); empty when the row has nothing.
List<Widget> tvDiscoverRowWidgets(BuildContext context, String id, TvDiscoverState model, TvDiscoverNotifier notifier) {
  Widget spaced(Widget child) => Padding(padding: const EdgeInsets.only(bottom: 26), child: child);
  switch (id) {
    case TvDiscoverRows.featured:
      return [
        switch (model.featured) {
          Ready(:final value) when value.isNotEmpty => spaced(TvDiscoverHero(items: value)),
          Loading() => spaced(const _HeroSkeleton()),
          _ => const SizedBox.shrink(),
        },
      ];
    case TvDiscoverRows.continueWatching:
      if (model.continueWatching.isEmpty) return const [];
      // The row filters the hidden cards itself and adds its own spacing.
      return [TvContinueRow(items: model.continueWatching)];
    case TvDiscoverRows.recommended:
      if (model.recommended.isEmpty) return const [];
      return [
        spaced(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DiscoverHeader(title: notifier.title(id), caption: 'Trakt'),
              const SizedBox(height: 10),
              TvPosterRow(items: model.recommended),
            ],
          ),
        ),
      ];
    case TvDiscoverRows.genres:
      return [
        spaced(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DiscoverHeader(title: notifier.title(id)),
              const SizedBox(height: 10),
              GenreChips(
                genres: model.genres,
                onPick: (genre) {
                  // `TVGenreChips`: a selection haptic before opening the filtered catalog.
                  Haptics.play(HapticEvent.selection);
                  final row = model.catalogRows.where((r) => r.fixed == TvFixedRow.popularMovies).firstOrNull;
                  if (row == null) return;
                  pushStremioPage(
                    context,
                    TvCatalogGridScreen(
                      query: TvCatalogQuery(
                        title: genre,
                        addonKey: row.addon.manifestUrl,
                        type: row.catalog.type,
                        catalogId: row.catalog.id,
                        genre: genre,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ];
    default:
      return [spaced(_catalogRow(context, id, model, notifier))];
  }
}

Widget _catalogRow(BuildContext context, String id, TvDiscoverState model, TvDiscoverNotifier notifier) {
  final title = notifier.title(id);
  switch (model.rows[id]) {
    case Ready(:final value) when value.isNotEmpty:
      final row = model.row(id);
      final seeAll = row != null && (row.catalog.pagesWithSkip || value.length >= 10)
          ? () => pushStremioPage(
              context,
              TvCatalogGridScreen(
                query: TvCatalogQuery(
                  title: title,
                  addonKey: row.addon.manifestUrl,
                  type: row.catalog.type,
                  catalogId: row.catalog.id,
                  genre: row.extras['genre'],
                ),
              ),
            )
          : null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DiscoverHeader(title: title, caption: notifier.caption(id), onSeeAll: seeAll),
          const SizedBox(height: 10),
          TvPosterRow(items: value),
        ],
      );
    case Loading():
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DiscoverHeader(title: title, caption: notifier.caption(id)),
          const SizedBox(height: 10),
          const PosterRowSkeleton(),
        ],
      );
    case Failed():
      return RowFailedLine(title: title, onRetry: () => notifier.loadRow(id));
    default:
      return const SizedBox.shrink();
  }
}
