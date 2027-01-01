/// The See all grid behind every Home/Discover row (`docs/see-all.md`, iOS `DiscoverGridView`): the row's list as a
/// poster grid that keeps loading, under the filters its source has.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../../l10n/l10n.dart';
import '../../stremio/data/anime_detect_store.dart' show animeDetectStoreProvider;
import '../../stremio/ui/tv_discover_screen.dart' show TvPosterButton;
import '../catalog/catalog_providers.dart';
import '../media_widgets.dart';
import 'catalog_actions.dart';
import 'see_all/see_all_feed.dart';
import 'see_all/see_all_model.dart';

class DiscoverGridScreen extends ConsumerStatefulWidget {
  const DiscoverGridScreen({super.key, required this.feed});
  final SeeAllFeed feed;

  @override
  ConsumerState<DiscoverGridScreen> createState() => _DiscoverGridScreenState();
}

/// Three columns on an iPhone, more where a poster can keep about 104 points.
abstract final class SeeAllGridLayout {
  static const minPoster = 104.0;
  static const spacing = Spacing.m;

  static int columns(double width) => ((width + spacing) / (minPoster + spacing)).floor().clamp(3, 12);
}

class _DiscoverGridScreenState extends ConsumerState<DiscoverGridScreen> {
  late SeeAllFeed _feed = widget.feed;

  void _show(SeeAllFeed feed) => setState(() => _feed = feed);

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final state = ref.watch(seeAllProvider(_feed));
    final notifier = ref.read(seeAllProvider(_feed).notifier);
    final links = ref.watch(catalogLibraryProvider).links;
    final anime = ref.watch(animeDetectStoreProvider);
    final capsules = _feed.capsules(l10n);

    final width = MediaQuery.sizeOf(context).width - Spacing.l * 2;
    final columns = SeeAllGridLayout.columns(width);
    final tile = (width - SeeAllGridLayout.spacing * (columns - 1)) / columns;
    // Skeletons: four rows at first, then one more row while a page is on its way (iOS: 12, then 3).
    final skeletons = !state.loading ? 0 : (state.entries.isEmpty ? columns * 4 : columns);
    final count = state.entries.length + skeletons;

    Widget poster(int i) {
      if (i >= state.entries.length) return _SkeletonPoster(width: tile);
      return switch (state.entries[i]) {
        SeeAllCatalogEntry(:final media) =>
          CatalogPosterButton(media: media, inLibrary: links.inLibrary.containsKey(media.id)),
        SeeAllStremioEntry(:final item) => TvPosterButton(item: item, isAnime: anime.isAnime(item.id)),
      };
    }

    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(_feed.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        backgroundColor: palette.background.withValues(alpha: 0.92),
      ),
      child: CatalogOpener(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              if (capsules.isNotEmpty) _FilterBar(feed: _feed, capsules: capsules, onChanged: _show),
              Expanded(
                child: CustomScrollView(
                  // A new filter starts at the top.
                  key: ValueKey(_feed),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.m, Spacing.l, 0),
                      // Rows, not a fixed-extent grid: each is as tall as its tallest cell, as on iOS.
                      sliver: SliverList.separated(
                        itemCount: (count / columns).ceil(),
                        separatorBuilder: (_, _) => const SizedBox(height: Spacing.l),
                        itemBuilder: (context, row) {
                          // The last posters came into view.
                          if ((row + 1) * columns >= state.entries.length - columns &&
                              state.more &&
                              !state.loading &&
                              !state.failed) {
                            unawaited(Future.microtask(notifier.loadMore));
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: SeeAllGridLayout.spacing,
                            children: [
                              for (var i = row * columns; i < (row + 1) * columns; i++)
                                Expanded(child: i < count ? poster(i) : const SizedBox.shrink()),
                            ],
                          );
                        },
                      ),
                    ),
                    if (state.failed && state.entries.isNotEmpty)
                      SliverToBoxAdapter(child: _PageError(title: _feed.title, onRetry: notifier.retry))
                    else if (state.failed)
                      SliverToBoxAdapter(
                        child: _Message(
                          icon: CupertinoIcons.exclamationmark_circle,
                          title: l10n.mediaCouldNotLoadRow(_feed.title),
                          message: l10n.mediaSeeAllSourceError(_feed.sourceName),
                          action: l10n.commonRetry,
                          onAction: notifier.retry,
                        ),
                      )
                    else if (state.isEmpty)
                      SliverToBoxAdapter(
                        child: _Message(
                          icon: CupertinoIcons.line_horizontal_3_decrease,
                          title: l10n.mediaSeeAllEmptyTitle,
                          message: _feed.emptyHint(l10n),
                          action: _feed.isFiltered ? l10n.mediaSeeAllClearFilters : null,
                          onAction: () => _show(_feed.cleared),
                        ),
                      )
                    else if (state.ended)
                      SliverToBoxAdapter(child: _EndOfList(count: state.entries.length)),
                    SliverPadding(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + Spacing.l)),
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

/// Clear, then the source's capsules; each opens a pull-down with the current choice ticked.
class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.feed, required this.capsules, required this.onChanged});
  final SeeAllFeed feed;
  final List<SeeAllCapsule> capsules;
  final ValueChanged<SeeAllFeed> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.fromLTRB(0, Spacing.s, 0, 10),
      decoration: BoxDecoration(
        color: palette.background.withValues(alpha: 0.96),
        border: Border(bottom: BorderSide(color: palette.separator, width: 0.5)),
      ),
      child: SizedBox(
        height: 36,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
          children: [
            if (feed.isFiltered)
              Padding(
                padding: const EdgeInsets.only(right: Spacing.s),
                child: Semantics(
                  button: true,
                  label: context.l10n.mediaSeeAllClearFilters,
                  child: GestureDetector(
                    onTap: () => onChanged(feed.cleared),
                    child: Center(
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: palette.onSurface.withValues(alpha: 0.07)),
                        child: Icon(CupertinoIcons.xmark, size: 14, color: palette.onSurface),
                      ),
                    ),
                  ),
                ),
              ),
            for (final capsule in capsules)
              Padding(
                padding: const EdgeInsets.only(right: Spacing.s),
                child: YorinMenuButton(
                  entries: () => [
                    for (final o in capsule.options)
                      YorinMenuAction(label: o.label, selected: o.selected, onTap: () => onChanged(o.next)),
                  ],
                  child: _Capsule(capsule: capsule),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Capsule extends StatelessWidget {
  const _Capsule({required this.capsule});
  final SeeAllCapsule capsule;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final fg = capsule.filled ? palette.onPrimary : (capsule.tinted ? palette.primary : palette.onSurface);
    final bg = capsule.filled
        ? palette.primary
        : (capsule.tinted ? palette.primary.withValues(alpha: 0.14) : palette.onSurface.withValues(alpha: 0.07));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: bg),
      alignment: Alignment.center,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(capsule.label, style: IosType.subheadline.semibold.copyWith(color: fg)),
        const SizedBox(width: Spacing.xs),
        Icon(CupertinoIcons.chevron_down, size: 10, color: fg),
      ]),
    );
  }
}

class _SkeletonPoster extends StatelessWidget {
  const _SkeletonPoster({required this.width});
  final double width;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AspectRatio(aspectRatio: 2 / 3, child: SkeletonShape()),
          const SizedBox(height: 6),
          SkeletonShape(radius: 4, width: width * 0.8, height: 10),
          const SizedBox(height: 6),
          SkeletonShape(radius: 4, width: width * 0.5, height: 9),
        ],
      );
}

/// Empty, or a first page that failed.
class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.message, this.action, required this.onAction});
  final IconData icon;
  final String title;
  final String message;
  final String? action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(40, 150, 40, 0),
      child: Column(
        children: [
          Icon(icon, size: 40, color: palette.secondaryText),
          const SizedBox(height: 14),
          Text(title, textAlign: TextAlign.center, style: IosType.title3.bold.copyWith(color: palette.onSurface)),
          const SizedBox(height: Spacing.s),
          Text(message, textAlign: TextAlign.center, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
          if (action != null) ...[
            const SizedBox(height: 22),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: Spacing.m),
              minimumSize: const Size(44, 44),
              color: palette.primary,
              borderRadius: BorderRadius.circular(999),
              onPressed: onAction,
              child: Text(action!, style: IosType.callout.semibold.copyWith(color: palette.onPrimary)),
            ),
          ],
        ],
      ),
    );
  }
}

/// A later page failed: a line under the posters already loaded.
class _PageError extends StatelessWidget {
  const _PageError({required this.title, required this.onRetry});
  final String title;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.l, 20, Spacing.l, 0),
      child: Row(children: [
        Expanded(
          child: Text(context.l10n.mediaCouldNotLoadRow(title),
              style: IosType.subheadline.copyWith(color: palette.secondaryText)),
        ),
        CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: onRetry,
          child: Text(context.l10n.commonRetry, style: IosType.subheadline.semibold.copyWith(color: palette.primary)),
        ),
      ]),
    );
  }
}

class _EndOfList extends StatelessWidget {
  const _EndOfList({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget line() => Expanded(child: ColoredBox(color: palette.separator, child: const SizedBox(height: 1)));
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.l, 26, Spacing.l, 0),
      child: Row(children: [
        line(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.m),
          child: Text(context.l10n.mediaSeeAllEnd(count), style: IosType.footnote.copyWith(color: palette.secondaryText)),
        ),
        line(),
      ]),
    );
  }
}
