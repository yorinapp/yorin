import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/haptics.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/manga_grid_cell.dart';
import '../../design/widgets/palette_extras.dart';
import '../../sources/manga_source.dart';
import '../library/library_chrome.dart' show GlassCapsule, modeIcon, showModeMenu;
import '../library/library_modes.dart';
import '../settings/widgets/settings_icon.dart' show ClockArrowCirclepathGlyph;
import 'search_hit.dart';
import 'search_logic.dart';
import 'search_navigation.dart';
import '../../l10n/l10n.dart';
import 'search_labels.dart';

/// The scope capsules All, Manga, Anime, Movies & TV (iOS `CapsuleTabs`): the chosen one filled with the theme
/// colour, the rest on a faint fill. On appear the chosen one scrolls to the middle, so it is in view also when it
/// opens past the right edge (`.task { proxy.scrollTo(selection, anchor: .center) }`).
class ScopeCapsules extends StatefulWidget {
  const ScopeCapsules({
    super.key,
    required this.scopes,
    required this.selected,
    required this.onSelected,
    this.padding = const EdgeInsets.symmetric(horizontal: Spacing.l),
  });

  final List<SearchScope> scopes;
  final SearchScope selected;
  final ValueChanged<SearchScope> onSelected;

  /// Around the row (iOS `CapsuleTabs` pads 16; inside the manga search's list section it sits 16 further in).
  final EdgeInsets padding;

  @override
  State<ScopeCapsules> createState() => _ScopeCapsulesState();
}

class _ScopeCapsulesState extends State<ScopeCapsules> {
  final _keys = <SearchScope, GlobalKey>{};

  GlobalKey _keyFor(SearchScope scope) => _keys.putIfAbsent(scope, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _keys[widget.selected]?.currentContext;
      if (!mounted || target == null) return;
      Scrollable.ensureVisible(target, alignment: 0.5);
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final selected = widget.selected;
    // iOS `CapsuleTabs`: subheadline semibold, 14 x 8 padding, 8 apart; the chosen one in the accent.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: widget.padding,
      child: Row(
        children: [
          for (final (i, scope) in widget.scopes.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Semantics(
              key: _keyFor(scope),
              button: true,
              selected: scope == selected,
              label: scope.label(context.l10n),
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  // iOS plays the selection haptic on every tap, the chosen capsule's too.
                  Haptics.play(HapticEvent.selection);
                  widget.onSelected(scope);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOut,
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: scope == selected ? palette.primary : palette.onSurface.withValues(alpha: 0.07),
                    shape: const StadiumBorder(),
                  ),
                  child: Text(
                    scope.label(context.l10n),
                    style: IosType.subheadline.semibold.copyWith(
                      color: scope == selected ? palette.onPrimary : palette.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The mode chip at the top of Recents and Search (iOS `MediaModeChip` in the `.topBarLeading` toolbar item): the
/// mode's symbol in its tint, its name and a chevron on a 44-point glass capsule; tapping it opens the mode menu
/// (the modes that are on, then "Manage modes..."). [trailing] buttons share the capsule (Recents' downloads). With
/// one mode on there is no chip, as on iOS (`chipEnabled`).
class ModeChip extends ConsumerWidget {
  const ModeChip({super.key, this.trailing});

  /// Buttons inside the same capsule (Recents' downloads).
  final List<Widget>? trailing;

  static IconData iconFor(SearchScope scope) => switch (scope) {
        SearchScope.manga || SearchScope.all => CupertinoIcons.book_fill,
        SearchScope.anime => CupertinoIcons.play_rectangle_fill,
        SearchScope.moviesTV => CupertinoIcons.film_fill,
        SearchScope.novels => CupertinoIcons.book_solid,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(modeProvider);
    final buttons = trailing ?? const <Widget>[];
    if (!state.switchable && buttons.isEmpty) return const SizedBox.shrink();
    return GlassCapsule(
      padding: EdgeInsets.zero,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (state.switchable) _ModeChipLabel(mode: state.mode),
          // Measured from design-reference/ios/recents: Downloads' symbol sits 38 after the chevron.
          if (state.switchable && buttons.isNotEmpty) const SizedBox(width: 12),
          ...buttons,
          if (state.switchable && buttons.isNotEmpty) const SizedBox(width: 3),
        ],
      ),
    );
  }
}

class _ModeChipLabel extends ConsumerWidget {
  const _ModeChipLabel({required this.mode});
  final LibraryMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    return Builder(
      builder: (anchor) => Semantics(
        button: true,
        label: context.l10n.browseModeChipLabel(mode.title),
        hint: context.l10n.browseModeChipHint,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            showModeMenu(anchor, ref);
          },
          // Measured from design-reference/ios/search: the symbol 17.5 in, 8 to the name, 7.5 to the chevron, 14 out.
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 14, 0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(modeIcon(mode), size: 28, color: mode.tint(palette, dark: context.isDark)),
                const SizedBox(width: 8),
                Text(mode.title, maxLines: 1, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                const SizedBox(width: 7.5),
                ChevronDown(color: palette.onSurface),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// SF Symbols' `chevron.down` at caption2 bold: a 12.5 x 7 point stroked chevron (CupertinoIcons' is hairline).
class ChevronDown extends StatelessWidget {
  const ChevronDown({super.key, required this.color, this.width = 12.5, this.height = 7, this.stroke = 2});
  final Color color;
  final double width;
  final double height;
  final double stroke;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(width, height), painter: _ChevronPainter(color, stroke));
}

class _ChevronPainter extends CustomPainter {
  _ChevronPainter(this.color, this.stroke);
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = stroke / 2;
    final path = Path()
      ..moveTo(inset, inset)
      ..lineTo(size.width / 2, size.height - inset)
      ..lineTo(size.width - inset, inset);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_ChevronPainter old) => old.color != color || old.stroke != stroke;
}

/// A section header over a poster row: a bold title and a trailing widget ("Show all", a spinner), on the title's
/// first baseline like iOS's `HStack(alignment: .firstTextBaseline)`, so the header is only as tall as the title.
class MediaSectionHeader extends StatelessWidget {
  const MediaSectionHeader({super.key, required this.title, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Semantics(
                header: true,
                // SF's 20-point tracking (-0.45), not the Cupertino body style's -0.41.
                child: Text(
                  title,
                  style: IosType.title3.bold.copyWith(color: context.palette.onSurface, letterSpacing: -0.45),
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      );
}

/// A text-style "Show all" link in the theme colour.
class ShowAllButton extends StatelessWidget {
  const ShowAllButton({super.key, required this.label, required this.onPressed, this.semanticLabel});
  final String label;
  final String? semanticLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        // Only as tall as its text (iOS's `NavigationLink` with `Text`), so the header keeps the title's height.
        child: Text(
          label,
          style: IosType.subheadline.semibold.copyWith(color: palette.readableAccent(palette.background), letterSpacing: -0.23),
        ),
      ),
    );
  }
}

/// Cover-shaped placeholders while a section asks (iOS `PosterRowSkeleton`).
class PosterRowSkeleton extends StatelessWidget {
  const PosterRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final fill = context.palette.primary.withValues(alpha: 0.08);
    // Clipped at the screen's edge like iOS's `.clipped()`: a narrow phone shows part of the last placeholder.
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        child: UnconstrainedBox(
          constrainedAxis: Axis.vertical,
          alignment: Alignment.topLeft,
          clipBehavior: Clip.hardEdge,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < 3; i++)
                Padding(
                  padding: const EdgeInsets.only(right: Spacing.m),
                  child: SizedBox(
                    width: 112,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AspectRatio(
                          aspectRatio: coverAspectRatio,
                          child: DecoratedBox(
                            decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(Radii.cover)),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          width: 70,
                          height: 10,
                          decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(3)),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A movie, show, anime or book poster: the cover, the title and a caption line (iOS `MediaPosterCell`).
class MediaPosterCell extends StatelessWidget {
  const MediaPosterCell({super.key, required this.title, required this.cover, this.subtitle, this.inLibrary = false, this.onTap});

  /// The caption font's line height (SF 12 point).
  static const _titleLine = 16.0;

  final String title;
  final String? cover;
  final String? subtitle;
  final bool inLibrary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: [title, ?subtitle, if (inLibrary) context.l10n.browseInLibraryLower].join(', '),
      excludeSemantics: true,
      child: PressableTap(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            CoverImage(url: cover),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Two lines kept even for a short title (`.lineLimit(2, reservesSpace: true)`), in SF's 12-point
                  // tracking (0) and line height (16) rather than the Cupertino body style's -0.41.
                  Expanded(
                    child: SizedBox(
                      height: MediaQuery.textScalerOf(context).scale(_titleLine * 2),
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: IosType.caption.semibold.copyWith(
                          color: palette.onSurface,
                          letterSpacing: 0,
                          height: _titleLine / 12,
                        ),
                      ),
                    ),
                  ),
                  if (inLibrary) ...[
                    const SizedBox(width: 4),
                    Icon(CupertinoIcons.collections_solid, size: 11, color: palette.primary),
                  ],
                ],
              ),
            ),
            if (subtitle != null && subtitle!.isNotEmpty)
              Padding(
                // The cell's VStack spacing (6); SF's 11-point tracking (+0.06) and line height (13).
                padding: const EdgeInsets.fromLTRB(2, 6, 2, 0),
                child: Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.caption2.copyWith(color: palette.secondaryText, letterSpacing: 0.06, height: 13 / 11),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A tap target that shrinks a little while pressed, without a semantic role of its own.
class PressableTap extends StatefulWidget {
  const PressableTap({super.key, required this.child, this.onTap, this.onLongPress});
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  State<PressableTap> createState() => _PressableTapState();
}

class _PressableTapState extends State<PressableTap> {
  bool _pressed = false;

  void _set(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onTapDown: widget.onTap == null ? null : (_) => _set(true),
        onTapUp: widget.onTap == null ? null : (_) => _set(false),
        onTapCancel: widget.onTap == null ? null : () => _set(false),
        child: AnimatedScale(
          scale: _pressed ? 0.96 : 1,
          duration: const Duration(milliseconds: 150),
          child: widget.child,
        ),
      );
}

/// One poster of the results: a manga as a grid cell with its source's headers, anything else as a media poster.
class SearchPoster extends ConsumerWidget {
  const SearchPoster({super.key, required this.hit});
  final SearchHit hit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sourceId = hit.mangaSourceId;
    if (sourceId != null) {
      final MangaSource? source = ref.watch(sourceByIdProvider(sourceId));
      return MangaGridCell(
        title: hit.title,
        coverUrl: hit.cover,
        headers: source?.headers ?? const {},
        // iOS `UnifiedSearchPoster`: `dimmed: false`; only global search dims library manga.
        dimmed: false,
        inLibrary: hit.inLibrary,
        onTap: () => openSearchHit(context, hit),
      );
    }
    return MediaPosterCell(
      title: hit.title,
      cover: hit.cover,
      subtitle: hit.subtitle,
      inLibrary: hit.inLibrary,
      onTap: () => openSearchHit(context, hit),
    );
  }
}

/// Recent searches as chips: tap to search again, the cross removes one, Clear removes all (iOS `SearchHistoryChips`).
class SearchHistoryChips extends StatelessWidget {
  const SearchHistoryChips({
    super.key,
    required this.history,
    required this.onSearch,
    required this.onRemove,
    required this.onClear,
  });

  final List<String> history;
  final ValueChanged<String> onSearch;
  final ValueChanged<String> onRemove;
  final VoidCallback onClear;

  /// Rows of chips shown (iOS `ChipFlow(maxRows: 4)`).
  static const maxRows = 4;
  static const _chipHeight = 34.0;
  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) {
    if (history.isEmpty) return const SizedBox.shrink();
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(context.l10n.browseRecentSearches, style: IosType.title3.bold.copyWith(color: palette.onSurface)),
                ),
              ),
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 30),
                onPressed: onClear,
                child: Text(context.l10n.browseClearShort, style: IosType.subheadline.copyWith(color: CupertinoColors.destructiveRed)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
          child: ClipRect(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: maxRows * _chipHeight + (maxRows - 1) * _gap),
              child: Wrap(
                spacing: _gap,
                runSpacing: _gap,
                clipBehavior: Clip.hardEdge,
                children: [
                  for (final query in history.take(SearchHistory.limit))
                    _chip(context, query),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _chip(BuildContext context, String query) {
    final palette = context.palette;
    return Container(
      height: _chipHeight,
      padding: const EdgeInsetsDirectional.only(start: 12, end: 6),
      decoration: ShapeDecoration(color: palette.primary.withValues(alpha: 0.1), shape: const StadiumBorder()),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              Haptics.play(HapticEvent.selection);
              onSearch(query);
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.square(dimension: 14, child: ClockArrowCirclepathGlyph(color: palette.onSurface)),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(query, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: palette.onSurface)),
                  ),
                ],
              ),
            ),
          ),
          Semantics(
            button: true,
            label: context.l10n.browseRemoveRecent(query),
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                Haptics.play(HapticEvent.toggle);
                onRemove(query);
              },
              child: SizedBox(
                width: 22,
                height: 22,
                child: Icon(CupertinoIcons.xmark, size: 11, color: palette.secondaryText),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// An iOS 26 inset grouped section (`List { Section { } header: { } footer: { } }` with `.insetGrouped`), as
/// measured on `design-reference/ios/search` and `settings-reader`: a title-case header (headline, secondary) 32
/// in, rows on a card 16 in with 26-point corners, separators inset on both sides, and a footnote footer.
class InsetSection extends StatelessWidget {
  const InsetSection({
    super.key,
    this.header,
    this.headerTrailing,
    this.footer,
    required this.children,
    this.separatorIndent = Spacing.l,
  });

  final String? header;
  final Widget? headerTrailing;
  final String? footer;
  final List<Widget> children;

  /// Where separators start, so they line up with the row's text rather than its icon.
  final double separatorIndent;

  static const radius = 26.0;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(header!, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.headline.copyWith(color: palette.secondaryText)),
                    ),
                  ),
                  ?headerTrailing,
                ],
              ),
            ),
          ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: ColoredBox(
              color: palette.card(dark: context.isDark),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0)
                      Padding(
                        padding: EdgeInsetsDirectional.only(start: separatorIndent, end: Spacing.l),
                        child: Container(height: 0.5, color: palette.separator),
                      ),
                    children[i],
                  ],
                ],
              ),
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.l, 7, Spacing.l, 0),
              // SF's 13-point tracking (-0.08), not the -0.41 the Cupertino body style would pass down: with it the
              // footer wraps where iOS wraps.
              child: Text(footer!, style: IosType.footnote.copyWith(color: palette.secondaryText, letterSpacing: -0.08)),
            ),
        ],
      ),
    );
  }
}
