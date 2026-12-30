/// The tablet title page's pieces (the approved v2 redesign): the full-width backdrop header with one action row,
/// the pinned bar that takes over once the header has scrolled away, and the round and primary buttons they use.
/// Shared by the anime, TV and movie page and the manga page; the images are passed in as widgets.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../l10n/l10n.dart';
import '../adaptive_layout.dart';
import '../theme.dart';
import '../tokens.dart';
import 'ios_type.dart';
import 'palette_extras.dart';
import 'yorin_menu.dart';
import 'yorin_nav_bar.dart';

/// The big capsule: Resume or Play, in the page's accent. A long press asks which source (or chapter).
class TabletPrimaryButton extends StatelessWidget {
  const TabletPrimaryButton({
    super.key,
    required this.label,
    required this.accent,
    required this.onAccent,
    this.onTap,
    this.onLongPress,
    this.compact = false,
  });

  final String label;
  final Color accent;
  final Color onAccent;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// The pinned bar's smaller one.
  final bool compact;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Container(
            height: compact ? 44 : AdaptiveLayout.titleRoundButton,
            padding: const EdgeInsets.symmetric(horizontal: Spacing.xl),
            decoration: ShapeDecoration(color: onTap == null ? accent.withValues(alpha: 0.4) : accent, shape: const StadiumBorder()),
            child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(CupertinoIcons.play_fill, size: compact ? 16 : 18, color: onAccent),
              const SizedBox(width: Spacing.s),
              Text(label, maxLines: 1, style: IosType.headline.copyWith(color: onAccent)),
            ]),
          ),
        ),
      );
}

/// A round action: In library, Tracking, Share, ⋯. [menu] opens a menu instead of tapping.
class TabletRoundButton extends StatelessWidget {
  const TabletRoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.accent,
    required this.onAccent,
    this.filled = false,
    this.onTap,
    this.onLongPress,
    this.menu,
  });

  final IconData icon;
  final String label;
  final Color accent;
  final Color onAccent;

  /// The accent fill (In library when it is in the library).
  final bool filled;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final List<YorinMenuEntry> Function()? menu;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final face = Container(
      width: AdaptiveLayout.titleRoundButton,
      height: AdaptiveLayout.titleRoundButton,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? accent : palette.onSurface.withValues(alpha: 0.12),
      ),
      child: Icon(icon, size: 20, color: filled ? onAccent : palette.onSurface),
    );
    final entries = menu;
    if (entries != null) {
      return YorinMenuButton(entries: entries, semanticLabel: label, child: face);
    }
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(onTap: onTap, onLongPress: onLongPress, child: face),
    );
  }
}

/// A thin divider between the Resume row's groups.
class TabletActionDivider extends StatelessWidget {
  const TabletActionDivider({super.key});

  @override
  Widget build(BuildContext context) => Container(width: 1, height: 28, color: context.palette.separator);
}

/// The full-width header: the backdrop fading into the page, the poster, an eyebrow, the title, a meta line, the
/// synopsis with More, and the action row.
class TabletTitleHeader extends StatefulWidget {
  const TabletTitleHeader({
    super.key,
    required this.backdrop,
    required this.poster,
    required this.title,
    required this.actions,
    this.eyebrow,
    this.meta,
    this.synopsis,
    this.accent,
    this.actionBar,
  });

  /// The page's own labelled action bar under [actions] (the phone's, from the Customize setting).
  final Widget? actionBar;

  /// Filled behind the header (an image or a placeholder), fading to the page's background at the bottom.
  final Widget backdrop;
  final Widget poster;
  final String title;
  final String? eyebrow;
  final String? meta;
  final String? synopsis;

  /// The eyebrow's colour; the palette's primary when null.
  final Color? accent;

  /// Resume or Play, the Watching-from chip, a divider and the round buttons.
  final List<Widget> actions;

  @override
  State<TabletTitleHeader> createState() => _TabletTitleHeaderState();
}

class _TabletTitleHeaderState extends State<TabletTitleHeader> {
  static const _lines = 2;
  bool _more = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final top = MediaQuery.paddingOf(context).top;
    final synopsis = widget.synopsis?.trim();
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AdaptiveLayout.titleHeaderHeight),
      child: Stack(
        children: [
          Positioned.fill(
            child: ExcludeSemantics(
              child: ClipRect(child: Stack(fit: StackFit.expand, children: [
                widget.backdrop,
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0, 0.55, 1],
                      colors: [palette.background.withValues(alpha: 0.1), palette.background.withValues(alpha: 0.55), palette.background],
                    ),
                  ),
                ),
              ])),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(AdaptiveLayout.titleMargin, top + AdaptiveLayout.titlePinnedBarHeight, AdaptiveLayout.titleMargin, Spacing.xl),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: AdaptiveLayout.titleHeaderHeight - top - AdaptiveLayout.titlePinnedBarHeight - Spacing.xl),
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SizedBox(
                      width: AdaptiveLayout.titlePosterWidth,
                      child: AspectRatio(
                        aspectRatio: 2 / 3,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(Radii.card),
                            boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 24, offset: Offset(0, 10))],
                          ),
                          child: ClipRRect(borderRadius: BorderRadius.circular(Radii.card), child: widget.poster),
                        ),
                      ),
                    ),
                    const SizedBox(width: Spacing.xl),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.eyebrow != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: Spacing.xs),
                              child: Text(
                                widget.eyebrow!.toUpperCase(),
                                style: IosType.caption.semibold.copyWith(color: widget.accent ?? palette.primary, letterSpacing: 1.1),
                              ),
                            ),
                          Semantics(
                            header: true,
                            child: Text(
                              widget.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: IosType.largeTitle.copyWith(fontWeight: FontWeight.w800, color: palette.onSurface),
                            ),
                          ),
                          if (widget.meta != null)
                            Padding(
                              padding: const EdgeInsets.only(top: Spacing.xs),
                              child: Text(widget.meta!, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                            ),
                          if (synopsis != null && synopsis.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: Spacing.s),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 680),
                                child: _synopsis(context, synopsis),
                              ),
                            ),
                          const SizedBox(height: Spacing.l),
                          Wrap(spacing: Spacing.m, runSpacing: Spacing.m, crossAxisAlignment: WrapCrossAlignment.center, children: widget.actions),
                          if (widget.actionBar != null)
                            Padding(
                              padding: const EdgeInsets.only(top: Spacing.m),
                              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 620), child: widget.actionBar),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _synopsis(BuildContext context, String text) {
    final palette = context.palette;
    final l10n = context.l10n;
    final style = IosType.subheadline.copyWith(color: palette.onSurface.withValues(alpha: 0.85));
    final accent = style.copyWith(color: palette.readableAccent(palette.background), fontWeight: FontWeight.w600);
    return LayoutBuilder(builder: (context, box) {
      final scaler = MediaQuery.textScalerOf(context);
      final direction = Directionality.of(context);
      final full = TextPainter(text: TextSpan(text: text, style: style), textDirection: direction, textScaler: scaler, maxLines: _lines)
        ..layout(maxWidth: box.maxWidth);
      final more = TextPainter(text: TextSpan(text: ' ${l10n.mediaMoreText}', style: accent), textDirection: direction, textScaler: scaler)..layout();
      final overflows = full.didExceedMaxLines;
      var shown = text;
      if (!_more && overflows) {
        // Cut the text where the second line leaves room for the trailing More.
        final probe = TextPainter(text: TextSpan(text: text, style: style), textDirection: direction, textScaler: scaler)..layout(maxWidth: box.maxWidth);
        final lineHeight = probe.preferredLineHeight;
        final end = probe.getPositionForOffset(Offset(box.maxWidth - more.width - 16, lineHeight * (_lines - 0.5))).offset;
        shown = '${text.substring(0, end).trimRight()}\u2026';
      }
      final showMore = overflows || _more;
      return AnimatedSize(
        duration: const Duration(milliseconds: 200),
        alignment: Alignment.topLeft,
        child: GestureDetector(
          onTap: showMore ? () => setState(() => _more = !_more) : null,
          child: Text.rich(TextSpan(children: [
            TextSpan(text: shown, style: style),
            if (showMore) TextSpan(text: ' ${_more ? l10n.mediaLess : l10n.mediaMoreText}', style: accent),
          ])),
        ),
      );
    });
  }
}

/// The bar that replaces the header once it has scrolled away: back, a small poster, the title and a subtitle, then
/// the chip and Resume (or Continue).
class TabletPinnedBar extends StatelessWidget {
  const TabletPinnedBar({
    super.key,
    required this.poster,
    required this.title,
    this.subtitle,
    this.chip,
    required this.primary,
  });

  final Widget poster;
  final String title;
  final String? subtitle;
  final Widget? chip;
  final Widget primary;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      height: top + AdaptiveLayout.titlePinnedBarHeight,
      padding: EdgeInsets.fromLTRB(AdaptiveLayout.titleMargin, top, AdaptiveLayout.titleMargin, 0),
      decoration: BoxDecoration(
        color: palette.background,
        border: Border(bottom: BorderSide(color: palette.separator, width: 0.5)),
      ),
      child: Row(children: [
        const GlassBackButton(),
        const SizedBox(width: Spacing.m),
        SizedBox(
          width: 38,
          child: AspectRatio(aspectRatio: 2 / 3, child: ClipRRect(borderRadius: BorderRadius.circular(Radii.cover / 2), child: poster)),
        ),
        const SizedBox(width: Spacing.m),
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.headline.copyWith(color: palette.onSurface)),
            if (subtitle != null)
              Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.footnote.copyWith(color: palette.secondaryText)),
          ]),
        ),
        if (chip != null) ...[chip!, const SizedBox(width: Spacing.m)],
        primary,
      ]),
    );
  }
}

/// The page around the header: the header and [slivers] in one scroll view, the back button over the header, and the
/// pinned bar fading in once the header has scrolled away.
class TabletTitlePage extends StatefulWidget {
  const TabletTitlePage({
    super.key,
    required this.header,
    required this.pinned,
    required this.slivers,
    this.controller,
    this.onRefresh,
    this.overlay,
    this.trailing,
  });

  final Widget header;
  final Widget pinned;
  final List<Widget> slivers;
  final ScrollController? controller;
  final Future<void> Function()? onRefresh;

  /// Over the page (a scrubber, a selection bar).
  final Widget? overlay;

  /// Over the header's top right.
  final Widget? trailing;

  @override
  State<TabletTitlePage> createState() => _TabletTitlePageState();
}

class _TabletTitlePageState extends State<TabletTitlePage> {
  late final ScrollController _own = ScrollController();
  ScrollController get _controller => widget.controller ?? _own;
  final _headerKey = GlobalKey();
  double _headerHeight = AdaptiveLayout.titleHeaderHeight;
  bool _pinned = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_scrolled);
  }

  @override
  void didUpdateWidget(TabletTitlePage old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      (old.controller ?? _own).removeListener(_scrolled);
      _controller.addListener(_scrolled);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_scrolled);
    _own.dispose();
    super.dispose();
  }

  void _scrolled() {
    if (!_controller.hasClients) return;
    final box = _headerKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) _headerHeight = box.size.height;
    final top = MediaQuery.paddingOf(context).top + AdaptiveLayout.titlePinnedBarHeight;
    final pinned = _controller.positions.last.pixels > _headerHeight - top;
    if (pinned != _pinned) setState(() => _pinned = pinned);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Stack(children: [
      Positioned.fill(
        child: CustomScrollView(
          controller: _controller,
          slivers: [
            if (widget.onRefresh case final refresh?) CupertinoSliverRefreshControl(onRefresh: refresh),
            SliverToBoxAdapter(child: KeyedSubtree(key: _headerKey, child: widget.header)),
            ...widget.slivers,
          ],
        ),
      ),
      Positioned(
        left: AdaptiveLayout.titleMargin,
        top: top + (AdaptiveLayout.titlePinnedBarHeight - NavBarMetrics.button) / 2,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 150),
          opacity: _pinned ? 0 : 1,
          child: IgnorePointer(ignoring: _pinned, child: const GlassBackButton()),
        ),
      ),
      if (widget.trailing != null)
        Positioned(
          right: AdaptiveLayout.titleMargin,
          top: top + (AdaptiveLayout.titlePinnedBarHeight - NavBarMetrics.button) / 2,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 150),
            opacity: _pinned ? 0 : 1,
            child: IgnorePointer(ignoring: _pinned, child: widget.trailing!),
          ),
        ),
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        child: AnimatedSlide(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          offset: _pinned ? Offset.zero : const Offset(0, -1),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 150),
            opacity: _pinned ? 1 : 0,
            child: IgnorePointer(ignoring: !_pinned, child: widget.pinned),
          ),
        ),
      ),
      if (widget.overlay != null) Positioned.fill(child: widget.overlay!),
    ]);
  }
}
