/// The frame of a title page: hero art behind the header, a pinned tab bar and a floating bar of buttons (port of
/// `ShowScaffold`, `ShowHeroArt`, `ShowTabBar`).
library;

import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../../design/adaptive_layout.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/ios_type.dart';
import '../media_widgets.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../../l10n/l10n.dart';

enum ShowHeroStyle { banner, blurred, movie }

class ShowHero {
  const ShowHero(this.style, this.url, {this.seed = ''});
  final ShowHeroStyle style;
  final String? url;
  final String seed;

  static double movieHeight(double width) => (width * 0.72).roundToDouble();
}

class ShowLayout {
  const ShowLayout({required this.width, required this.topInset});
  final double width;
  final double topInset;

  /// Where a movie's poster starts, over the lower part of its backdrop.
  double get moviePosterTop => (ShowHero.movieHeight(width) - topInset - 96).clamp(16, double.infinity);
}

class ShowScaffold extends StatefulWidget {
  const ShowScaffold({
    super.key,
    required this.title,
    required this.hero,
    required this.tabs,
    required this.selected,
    required this.onSelect,
    required this.header,
    required this.content,
    this.overlay,
    this.trailing,
    this.onRefresh,
    this.panel,
  });

  final String title;
  final ShowHero hero;
  final List<String> tabs;
  final String selected;
  final ValueChanged<String> onSelect;
  final Widget Function(ShowLayout layout) header;

  /// The selected tab's content as a sliver.
  final Widget Function(String tab) content;

  /// Pinned to the bottom (Play and Sub/Dub).
  final Widget? overlay;

  /// The bar's top right (iOS `topRight(share:tint:)`): share and ⋯ in one glass capsule, or ⋯ alone.
  final Widget? trailing;

  /// Pull to refresh (iOS `.refreshable`); null leaves it out.
  final Future<void> Function()? onRefresh;

  /// The tablet's panel (Up next, Resume, Watch from), always visible beside the page; null keeps the single column.
  final Widget? panel;

  @override
  State<ShowScaffold> createState() => _ShowScaffoldState();
}

class _ShowScaffoldState extends State<ShowScaffold> {
  final _controller = ScrollController();
  double _offset = 0;
  double _headerHeight = 300;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final o = _controller.hasClients ? _controller.offset : 0.0;
      if ((o > _headerHeight - 80) != (_offset > _headerHeight - 80) || (o - _offset).abs() > 40) {
        setState(() => _offset = o);
      } else {
        _offset = o;
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Where the tab bar sits in the list: under the header and its 16-point gap.
  double get _tabsTop => _headerHeight + 16;

  /// iOS `pick`: a selection haptic; picking a tab while the bar is stuck brings the new tab's top under the bar.
  void _pick(String tab) {
    if (tab == widget.selected) return;
    HapticFeedback.selectionClick();
    final wasStuck = _controller.hasClients && _controller.offset >= _tabsTop - 0.5;
    widget.onSelect(tab);
    if (!wasStuck) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final position = _controller.position;
      _controller.jumpTo(_tabsTop.clamp(position.minScrollExtent, position.maxScrollExtent));
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final titleShown = _offset > _headerHeight - 80;
    // The iOS 26 bar: the glass back button and the trailing capsule, clear at rest, the scroll-edge effect once the
    // list moves, and the title fading in once the header has scrolled away (`ShowScaffold`'s toolbar).
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        scrollsUnder: true,
        // iOS `ShowFrame`: the system inline bar, clear at rest and filled once the list moves (the default
        // scroll-edge effect, driven by the scaffold's scroll notifications).
        middle: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: titleShown ? 1 : 0,
          child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        trailing: widget.trailing,
      ),
      child: Builder(builder: (context) {
        final full = MediaQuery.of(context);
        final panel = widget.panel;
        final twoPane = panel != null && AdaptiveLayout.isPadRegular(context) && full.size.width >= AdaptiveLayout.titleTwoPaneWidth;
        if (!twoPane) return _page(context, full);
        // The panel stays beside the page (never a sheet); the page takes the rest of the width.
        final left = full.copyWith(size: Size(full.size.width - AdaptiveLayout.titlePanelWidth, full.size.height));
        return Row(
          children: [
            Expanded(child: MediaQuery(data: left, child: Builder(builder: (context) => _page(context, left)))),
            Container(
              width: AdaptiveLayout.titlePanelWidth,
              decoration: BoxDecoration(color: palette.background, border: Border(left: BorderSide(color: palette.separator, width: 0.5))),
              child: panel,
            ),
          ],
        );
      }),
    );
  }

  Widget _page(BuildContext context, MediaQueryData media) {
    final palette = context.palette;
    final selected = widget.tabs.contains(widget.selected) ? widget.selected : widget.tabs.firstOrNull ?? '';
  final width = media.size.width;
  // The bar's bottom: the list starts under it, the hero runs up behind it.
  final topInset = media.padding.top;
  final layout = ShowLayout(width: width, topInset: topInset);
  return Stack(
    children: [
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) => Transform.translate(
            offset: Offset(0, -(_controller.hasClients ? _controller.offset : 0.0)),
            child: child,
          ),
          child: ShowHeroArt(hero: widget.hero, width: width, topInset: topInset),
        ),
      ),
      Positioned.fill(
        top: topInset,
        // Not clipped: the list scrolls on up under the bar, as native's starts at the very top (`ShowFrame`).
        child: CustomScrollView(
          controller: _controller,
          clipBehavior: Clip.none,
          slivers: [
            if (widget.onRefresh case final refresh?) CupertinoSliverRefreshControl(onRefresh: refresh),
            SliverToBoxAdapter(
              child: _MeasureHeight(
                onHeight: (h) => _headerHeight = h,
                child: Padding(padding: const EdgeInsets.only(top: 16), child: widget.header(layout)),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
            if (widget.tabs.length > 1)
              SliverPersistentHeader(
                pinned: true,
                delegate: _TabBarDelegate(
                  tabs: widget.tabs,
                  selected: selected,
                  onSelect: _pick,
                  palette: palette,
                  topInset: topInset,
                ),
              ),
            widget.content(selected),
            const SliverBottomInset(extra: 120),
          ],
        ),
      ),
      // Once the tab bar is stuck, nothing that scrolled past it shows behind the bar: native's stuck
      // `ShowTabBar` takes palette.background and iOS 26's scroll-edge effect hides what is under the bar, so
      // the bar shows one clean title (`ShowFrame`). The list itself stays unclipped so the header and hero
      // still run up under the bar before that.
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        height: topInset,
        child: IgnorePointer(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final stuck = _controller.hasClients && _controller.offset >= _tabsTop - 0.5;
              return stuck ? ColoredBox(color: palette.background) : const SizedBox.shrink();
            },
          ),
        ),
      ),
      if (widget.overlay != null)
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SafeArea(top: false, child: widget.overlay!),
        ),
    ],
  );
  }
}

class _MeasureHeight extends StatefulWidget {
  const _MeasureHeight({required this.child, required this.onHeight});
  final Widget child;
  final ValueChanged<double> onHeight;

  @override
  State<_MeasureHeight> createState() => _MeasureHeightState();
}

class _MeasureHeightState extends State<_MeasureHeight> {
  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final h = context.size?.height;
      if (h != null) widget.onHeight(h);
    });
    return widget.child;
  }
}

class _TabBarDelegate extends SliverPersistentHeaderDelegate {
  _TabBarDelegate({
    required this.tabs,
    required this.selected,
    required this.onSelect,
    required this.palette,
    required this.topInset,
  });

  final List<String> tabs;
  final String selected;
  final ValueChanged<String> onSelect;
  final Palette palette;
  final double topInset;

  static const height = 48.0;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => Container(
        // Exactly the declared extent: the row's own height differs with the text size.
        height: height,
        decoration: BoxDecoration(
          // Stuck under the bar once the header has scrolled away (`stuck ? palette.background : .clear`); a pinned
          // header's own extent then starts shrinking, so `shrinkOffset` tells (`overlapsContent` stays false here,
          // no pinned sliver comes before it).
          color: shrinkOffset > 0 || overlapsContent ? palette.background : null,
          border: Border(bottom: BorderSide(color: palette.onSurface.withValues(alpha: 0.1), width: 0.5)),
        ),
        child: ShowTabBar(tabs: tabs, selected: selected, onSelect: onSelect),
      );

  @override
  bool shouldRebuild(_TabBarDelegate old) =>
      old.selected != selected || old.tabs != tabs || old.palette != palette;
}

/// A title page tab's label: the tabs are named by their English id ('Episodes', 'More like this', 'Cast',
/// 'Relations', 'Details').
String showTabLabel(String tab, L10n l10n) => switch (tab) {
      'Episodes' => l10n.mediaTabEpisodes,
      'More like this' => l10n.mediaTabMoreLikeThis,
      'Suggestions' => l10n.detailsSuggestions,
      'Cast' => l10n.mediaTabCast,
      'Relations' => l10n.mediaTabRelations,
      'Details' => l10n.mediaTabDetails,
      _ => tab,
    };

/// Episodes | Cast | Relations | Details.
class ShowTabBar extends StatelessWidget {
  const ShowTabBar({super.key, required this.tabs, required this.selected, required this.onSelect});
  final List<String> tabs;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
      children: [
        for (final tab in tabs)
          Expanded(
            child: Semantics(
              selected: tab == selected,
              header: tab == selected,
              button: true,
              excludeSemantics: true,
              label: showTabLabel(tab, context.l10n),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelect(tab),
                child: Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(showTabLabel(tab, context.l10n),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: IosType.subheadline.copyWith(
                              fontWeight: tab == selected ? FontWeight.w600 : FontWeight.w400,
                              color: tab == selected ? palette.onSurface : palette.secondaryText)),
                      const SizedBox(height: 7),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        width: tab == selected ? 22 : 0,
                        height: 2.5,
                        decoration: BoxDecoration(color: palette.primary, borderRadius: BorderRadius.circular(2)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
    );
  }
}

class ShowHeroArt extends StatelessWidget {
  const ShowHeroArt({super.key, required this.hero, required this.width, required this.topInset});
  final ShowHero hero;
  final double width;
  final double topInset;

  double get _height => switch (hero.style) {
        ShowHeroStyle.movie => ShowHero.movieHeight(width),
        _ => topInset + 270,
      };

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    final bg = palette.background;
    final stops = switch (hero.style) {
      ShowHeroStyle.banner => (
          const [0.0, 0.55, 1.0],
          [bg.withValues(alpha: 0), bg.withValues(alpha: 0.45), bg]
        ),
      ShowHeroStyle.blurred => (
          const [0.0, 0.55, 1.0],
          [bg.withValues(alpha: 0.15), bg.withValues(alpha: 0.35), bg]
        ),
      ShowHeroStyle.movie => (
          const [0.35, 0.75, 1.0],
          [bg.withValues(alpha: 0), bg.withValues(alpha: 0.75), bg]
        ),
    };
    Widget picture = MediaImage(url: hero.url, seed: hero.seed);
    switch (hero.style) {
      case ShowHeroStyle.banner:
        picture = Opacity(opacity: dark ? 0.7 : 0.6, child: picture);
      case ShowHeroStyle.blurred:
        picture = Opacity(
          opacity: dark ? 0.5 : 0.45,
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18, tileMode: TileMode.clamp),
            child: Transform.scale(scale: 1.3, child: picture),
          ),
        );
      case ShowHeroStyle.movie:
        break;
    }
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SizedBox(
          width: width,
          height: _height,
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (hero.url != null) picture,
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0, 0.3],
                      colors: [Color.fromRGBO(0, 0, 0, hero.style == ShowHeroStyle.movie ? 0.55 : 0.35), const Color(0x00000000)],
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: stops.$1,
                      colors: stops.$2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
