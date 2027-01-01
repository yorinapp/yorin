/// The TV building blocks (Android `TvComponents.kt`, iOS `TVBrowsePage`): cards, the hero, the backdrop that follows
/// the focused title, rows under titles, buttons and the browse page that stacks them.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../design/tokens.dart';
import '../../design/tv/tv.dart';
import '../../design/widgets/source_image.dart';
import '../../l10n/l10n.dart';
import 'tv_models.dart';
import 'tv_rules.dart';

/// Sizes in tvOS points (`TVTheme`); pass them through [TvLayout.px].
abstract final class TvSizes {
  static const stillWidth = 520.0;
  static const titleGap = 14.0;
  static const titleLine = 40.0;
  static const metaLine = 34.0;
  static const rowPad = 24.0;
  static const heroHeight = 540.0;
  static const rowTitle = 34.0;
  static const cardTitle = 26.0;
  static const small = 22.0;
}

/// The text of a TV page: light on the dark background, never underlined.
class TvPageFrame extends StatelessWidget {
  const TvPageFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return DefaultTextStyle(
      style: TextStyle(
        color: TvMetrics.text,
        fontSize: layout.px(TvRailMetrics.body),
        decoration: TextDecoration.none,
        fontWeight: FontWeight.w400,
      ),
      child: ColoredBox(color: TvMetrics.background, child: child),
    );
  }
}

/// An image at [width] logical pixels, decoded at that width; a flat panel while it loads or when it has none.
class TvImage extends StatelessWidget {
  const TvImage({super.key, required this.url, this.width = 600, this.alignment = Alignment.center});

  final String? url;
  final double width;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final url = this.url;
    if (url == null || url.isEmpty) return const ColoredBox(color: TvMetrics.raised);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Image(
      image: sourceImageProvider(url, cacheWidth: (width * dpr).round().clamp(64, 3840)),
      fit: BoxFit.cover,
      alignment: alignment,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, sync) =>
          frame == null && !sync ? const ColoredBox(color: TvMetrics.raised) : child,
      errorBuilder: (context, error, stack) => const ColoredBox(color: TvMetrics.raised),
    );
  }
}

/// A button for the remote (hero, empty states): grey pill, white with black content while focused.
class TvButton extends StatefulWidget {
  const TvButton({
    super.key,
    required this.label,
    this.icon,
    this.trailingIcon,
    this.onSelect,
    this.onHold,
    this.enabled = true,
    this.focusNode,
    this.autofocus = false,
    this.highlighted = false,
  });

  final String label;
  final IconData? icon;

  /// After the label ("Watching from: Source ⌄").
  final IconData? trailingIcon;
  final VoidCallback? onSelect;

  /// Held OK (or the menu key), as on a card.
  final VoidCallback? onHold;

  /// A disabled button is dimmed and never takes focus (a focused dead button would strand the remote).
  final bool enabled;
  final FocusNode? focusNode;
  final bool autofocus;

  /// A set filter: tinted in the section's accent, with its border.
  final bool highlighted;

  @override
  State<TvButton> createState() => _TvButtonState();
}

class _TvButtonState extends State<TvButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final color = _focused ? const Color(0xFF000000) : TvMetrics.text;
    return Semantics(
      button: true,
      enabled: widget.enabled,
      focused: _focused,
      label: widget.label,
      child: Opacity(
        opacity: widget.enabled ? 1 : 0.4,
        child: TvHoldToMenu(
        onSelect: widget.onSelect,
        onHold: widget.enabled ? widget.onHold : null,
        child: Actions(
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.enabled ? widget.onSelect?.call() : null)},
        child: Focus(
          focusNode: widget.focusNode,
          autofocus: widget.autofocus && widget.enabled,
          canRequestFocus: widget.enabled,
          onFocusChange: (focused) {
            setState(() => _focused = focused);
            if (focused) {
              final box = context.findRenderObject();
              if (box is RenderBox && box.hasSize) {
                box.showOnScreen(rect: (Offset.zero & box.size).inflate(24), duration: TvMotion.scroll);
              }
            }
          },
          child: GestureDetector(
            onTap: widget.onSelect,
            child: AnimatedScale(
              scale: _focused ? 1.06 : 1,
              duration: TvMotion.focus,
              curve: TvMotion.focusCurve,
              child: AnimatedContainer(
                duration: TvMotion.focus,
                padding: EdgeInsets.symmetric(horizontal: layout.px(32), vertical: layout.px(16)),
                decoration: ShapeDecoration(
                  shape: StadiumBorder(
                    side: widget.highlighted && !_focused
                        ? BorderSide(color: TvAccent.of(context), width: layout.px(3))
                        : BorderSide.none,
                  ),
                  color: _focused
                      ? const Color(0xF2FFFFFF)
                      : widget.highlighted
                          ? TvAccent.of(context).withValues(alpha: 0.22)
                          : const Color(0x33FFFFFF),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: layout.px(12),
                  children: [
                    if (widget.icon != null) Icon(widget.icon, size: layout.px(30), color: color),
                    // A label longer than its panel (a choice, a translation) ends in an ellipsis, never overflows.
                    Flexible(
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), fontWeight: FontWeight.w600, color: color),
                      ),
                    ),
                    if (widget.trailingIcon != null) Icon(widget.trailingIcon, size: layout.px(30), color: color),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      ),
      ),
    );
  }
}

/// Held OK (or the menu key) on a focused card calls [onHold]; a short OK still selects, on release. Without
/// [onHold] it is transparent and the card selects on press as everywhere.
class TvHoldToMenu extends StatefulWidget {
  const TvHoldToMenu({super.key, required this.onSelect, required this.onHold, required this.child});

  final VoidCallback? onSelect;
  final VoidCallback? onHold;
  final Widget child;

  static const holdAfter = Duration(milliseconds: 550);

  @override
  State<TvHoldToMenu> createState() => _TvHoldToMenuState();
}

class _TvHoldToMenuState extends State<TvHoldToMenu> {
  Timer? _timer;
  bool _held = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static bool _isSelect(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.select ||
      key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter ||
      key == LogicalKeyboardKey.gameButtonA;

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final onHold = widget.onHold;
    if (onHold == null) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.contextMenu) {
      if (event is KeyDownEvent) onHold();
      return KeyEventResult.handled;
    }
    if (!_isSelect(key)) return KeyEventResult.ignored;
    if (event is KeyDownEvent) {
      _held = false;
      _timer?.cancel();
      _timer = Timer(TvHoldToMenu.holdAfter, () {
        _timer = null;
        _held = true;
        onHold();
      });
    } else if (event is KeyUpEvent) {
      final pending = _timer != null;
      _timer?.cancel();
      _timer = null;
      if (pending && !_held) widget.onSelect?.call();
      _held = false;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) =>
      Focus(canRequestFocus: false, skipTraversal: true, onKeyEvent: _key, child: widget.child);
}

/// A poster (2:3) or a 16:9 still that lifts and glows while focused, its title beneath.
class TvCard extends StatefulWidget {
  const TvCard({super.key, required this.item, required this.width, this.wide = false, this.onFocus, this.autofocus = false});

  final TvItem item;

  /// Logical pixels.
  final double width;
  final bool wide;
  final ValueChanged<TvItem>? onFocus;
  final bool autofocus;

  static double imageHeight(double width, bool wide) => wide ? width * 9 / 16 : width * 3 / 2;

  /// The height of the card with its title (and, for a still, its caption).
  static double height(TvLayout layout, double width, bool wide) =>
      imageHeight(width, wide) +
      layout.px(TvSizes.titleGap + TvSizes.titleLine + (wide ? TvSizes.metaLine : 0)) +
      layout.px(4);

  @override
  State<TvCard> createState() => _TvCardState();
}

class _TvCardState extends State<TvCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final item = widget.item;
    final accent = item.accent ?? TvAccent.of(context);
    return SizedBox(
      width: widget.width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TvHoldToMenu(
            onSelect: item.onSelect,
            onHold: item.onLongSelect,
            child: TvFocusable(
              autofocus: widget.autofocus,
              accent: accent,
              semanticLabel: item.title,
              onSelect: item.onSelect,
              onFocusChange: (focused) {
                setState(() => _focused = focused);
                if (focused) widget.onFocus?.call(item);
              },
              child: SizedBox(
                width: widget.width,
                height: TvCard.imageHeight(widget.width, widget.wide),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    TvImage(url: item.image, width: widget.width),
                    if (item.image == null)
                      Center(
                        child: Padding(
                          padding: EdgeInsets.all(layout.px(16)),
                          child: Text(
                            item.title,
                            maxLines: 4,
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), color: TvMetrics.text),
                          ),
                        ),
                      ),
                    if (item.progress != null && item.progress! > 0)
                      Align(alignment: Alignment.bottomCenter, child: TvProgressBar(item.progress!, accent)),
                    if (item.badge != null)
                      Positioned(
                        left: layout.px(12),
                        top: layout.px(10),
                        child: Container(
                          padding: EdgeInsets.symmetric(horizontal: layout.px(12), vertical: layout.px(5)),
                          decoration: BoxDecoration(
                            color: const Color(0x99000000),
                            borderRadius: BorderRadius.circular(layout.px(16)),
                          ),
                          child: Text(item.badge!, style: TextStyle(fontSize: layout.px(TvSizes.small), color: const Color(0xFFFFFFFF))),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(height: layout.px(TvSizes.titleGap)),
          Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: layout.px(TvSizes.cardTitle),
              color: _focused ? TvMetrics.text : TvMetrics.secondaryText,
            ),
          ),
          if (widget.wide && item.meta != null)
            Text(
              item.meta!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: layout.px(TvSizes.small), color: TvMetrics.secondaryText),
            ),
        ],
      ),
    );
  }
}

/// The thin watched-so-far bar along the bottom of a still.
class TvProgressBar extends StatelessWidget {
  const TvProgressBar(this.fraction, this.color, {super.key});

  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return Container(
      height: layout.px(8),
      color: const Color(0x66000000),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(widthFactor: fraction.clamp(0.0, 1.0), child: ColoredBox(color: color, child: const SizedBox.expand())),
    );
  }
}

/// A grey placeholder card while a row loads.
class TvPlaceholderCard extends StatelessWidget {
  const TvPlaceholderCard({super.key, required this.width, required this.wide});

  final double width;
  final bool wide;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            height: TvCard.imageHeight(width, wide),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: TvMetrics.surface,
                borderRadius: BorderRadius.circular(TvLayout.of(context).px(TvRailMetrics.cornerRadius)),
              ),
            ),
          ),
        ),
      );
}

/// A titled row of cards for the remote.
class TvTitledRow extends StatelessWidget {
  const TvTitledRow({super.key, required this.row, this.onFocus});

  final TvRowData row;
  final ValueChanged<TvItem>? onFocus;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final width = layout.px(row.wide ? TvSizes.stillWidth : TvMetrics.posterWidth);
    final seeAll = row.items.isEmpty ? null : row.onSeeAll;
    final count = row.items.isEmpty ? 6 : row.items.length + (seeAll == null ? 0 : 1);
    final height = TvCard.height(layout, width, row.wide) + layout.px(TvSizes.rowPad) * 2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (row.title.isNotEmpty)
        Padding(
          padding: EdgeInsets.only(left: layout.px(TvSizes.rowPad), top: layout.px(10)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: layout.px(16),
            children: [
              Text(
                row.title,
                style: TextStyle(fontSize: layout.px(TvSizes.rowTitle), fontWeight: FontWeight.w600, color: TvMetrics.text),
              ),
              if (row.subtitle != null)
                Text(
                  row.subtitle!,
                  style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), color: TvMetrics.secondaryText),
                ),
            ],
          ),
        ),
        TvRow(
          itemCount: count,
          itemWidth: width,
          height: height,
          initialIndex: row.initialIndex,
          itemBuilder: (context, index) => row.items.isEmpty
              ? TvPlaceholderCard(width: width, wide: row.wide)
              : index == row.items.length
              ? _SeeAllTile(width: width, wide: row.wide, onSelect: seeAll!)
              : TvCard(item: row.items[index], width: width, wide: row.wide, onFocus: onFocus),
        ),
      ],
    );
  }
}

/// The tile that ends a row with a full list.
class _SeeAllTile extends StatelessWidget {
  const _SeeAllTile({required this.width, required this.wide, required this.onSelect});

  final double width;
  final bool wide;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return Align(
      alignment: Alignment.topLeft,
      child: TvFocusable(
        accent: TvAccent.of(context),
        semanticLabel: context.l10n.mediaSeeAll,
        onSelect: onSelect,
        child: Container(
          width: width,
          height: TvCard.imageHeight(width, wide),
          color: TvMetrics.surface,
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: layout.px(TvSizes.titleGap),
            children: [
              Icon(CupertinoIcons.chevron_right_circle, size: layout.px(TvRailMetrics.icon), color: TvMetrics.text),
              Text(context.l10n.mediaSeeAll, style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), color: TvMetrics.text)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The picture behind a browse page: the focused title's backdrop (its poster without one), darkened to the left and
/// bottom so text and rows stay legible. It settles for a moment before it changes, so scrolling a row does not flicker.
class TvBackdrop extends StatelessWidget {
  const TvBackdrop({super.key, required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 500),
            child: url == null
                ? const SizedBox.expand(key: ValueKey('none'))
                : SizedBox.expand(
                    key: ValueKey(url),
                    child: Opacity(opacity: 0.55, child: TvImage(url: url, width: size.width, alignment: Alignment.topRight)),
                  ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [Color(0xF20C0C10), Color(0x990C0C10), Color(0x330C0C10)],
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x000C0C10), Color(0x000C0C10), Color(0xFF0C0C10)],
                stops: [0, 0.45, 1],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The carousel at the top of a page: one featured title with its eyebrow, meta, description and buttons. It moves on
/// by itself while the remote is elsewhere; Right past the last button and Left before the first step through it,
/// and Left on the first title reaches the menu.
class TvHero extends StatefulWidget {
  const TvHero({
    super.key,
    required this.items,
    required this.onActive,
    this.onFocusChange,
    this.interval = const Duration(seconds: 9),
    this.playLabel,
    this.detailsLabel,
  });

  final List<TvItem> items;
  final ValueChanged<TvItem> onActive;
  final ValueChanged<bool>? onFocusChange;
  final Duration interval;
  final String? playLabel;
  final String? detailsLabel;

  @override
  State<TvHero> createState() => _TvHeroState();
}

class _TvHeroState extends State<TvHero> {
  final _play = FocusNode(debugLabel: 'TvHero play');
  final _details = FocusNode(debugLabel: 'TvHero details');
  Timer? _timer;
  int _index = 0;
  bool _focused = false;

  TvItem get _item => widget.items[_index.clamp(0, widget.items.length - 1)];
  bool get _hasPlay => _item.onPlay != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.items.isNotEmpty) widget.onActive(_item);
    });
    _timer = Timer.periodic(widget.interval, (_) => _advance());
  }

  @override
  void didUpdateWidget(TvHero oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The titles arrived or changed (rows load on their own): show the first again if the current one is gone.
    final before = _index < oldWidget.items.length ? oldWidget.items[_index].key : null;
    if (_index >= widget.items.length) _index = 0;
    final after = widget.items.isEmpty ? null : _item.key;
    if (after != null && after != before) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.items.isNotEmpty) widget.onActive(_item);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _play.dispose();
    _details.dispose();
    super.dispose();
  }

  void _advance() {
    if (!mounted || _focused) return;
    final next = TvRules.heroNext(_index, widget.items.length);
    if (next != null) _show(next);
  }

  void _show(int index) {
    setState(() => _index = index);
    widget.onActive(_item);
    if (_focused) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) (_hasPlay ? _play : _details).requestFocus();
      });
    }
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final count = widget.items.length;
    final onPlay = _play.hasPrimaryFocus;
    if (key == LogicalKeyboardKey.arrowRight) {
      if (onPlay && _hasPlay) {
        _details.requestFocus();
      } else {
        final next = TvRules.heroNext(_index, count);
        if (next != null && event is KeyDownEvent) _show(next);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (!onPlay && _hasPlay) {
        _play.requestFocus();
        return KeyEventResult.handled;
      }
      final previous = TvRules.heroPrevious(_index, count);
      if (previous == null) return KeyEventResult.ignored;
      if (event is KeyDownEvent) _show(previous);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final item = _item;
    final accent = item.accent ?? TvAccent.of(context);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        _focused = focused;
        widget.onFocusChange?.call(focused);
      },
      onKeyEvent: _key,
      child: SizedBox(
        height: layout.px(TvSizes.heroHeight),
        child: Padding(
          padding: EdgeInsets.fromLTRB(layout.px(TvSizes.rowPad), layout.px(TvMetrics.safeVertical), layout.px(TvMetrics.safeHorizontal), 0),
          child: Align(
            alignment: Alignment.bottomLeft,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: layout.px(980)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: layout.px(12),
                children: [
                  if (item.eyebrow != null)
                    Text(
                      item.eyebrow!.toUpperCase(),
                      style: TextStyle(
                        fontSize: layout.px(TvSizes.small),
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.5,
                        color: accent,
                      ),
                    ),
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: layout.px(64), fontWeight: FontWeight.w700, color: TvMetrics.text),
                  ),
                  if (item.meta != null)
                    Text(item.meta!, style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), color: TvMetrics.secondaryText)),
                  if (item.description != null)
                    Text(
                      item.description!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), height: 1.3, color: TvMetrics.secondaryText),
                    ),
                  SizedBox(height: layout.px(4)),
                  Row(
                    spacing: layout.px(20),
                    children: [
                      if (_hasPlay)
                        TvButton(label: widget.playLabel ?? context.l10n.tvPlay, icon: CupertinoIcons.play_fill, onSelect: item.onPlay, focusNode: _play),
                      TvButton(
                        label: widget.detailsLabel ?? context.l10n.tvDetails,
                        icon: CupertinoIcons.info_circle,
                        onSelect: item.onSelect,
                        focusNode: _details,
                      ),
                      if (widget.items.length > 1) _Dots(count: widget.items.length, index: _index, color: accent),
                    ],
                  ),
                  SizedBox(height: layout.px(16)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index, required this.color});

  final int count;
  final int index;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return Padding(
      padding: EdgeInsets.only(left: layout.px(12)),
      child: Row(
        spacing: layout.px(10),
        children: [
          for (var i = 0; i < count; i++)
            Container(
              width: layout.px(10),
              height: layout.px(10),
              decoration: BoxDecoration(shape: BoxShape.circle, color: i == index ? color : const Color(0x55FFFFFF)),
            ),
        ],
      ),
    );
  }
}

/// Nothing to show, with an optional action.
class TvEmpty extends StatelessWidget {
  const TvEmpty({super.key, required this.message, this.action});

  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return Padding(
      padding: EdgeInsets.only(top: layout.px(160), left: layout.px(TvSizes.rowPad)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: layout.px(28),
        children: [
          Text(message, style: TextStyle(fontSize: layout.px(TvRailMetrics.headline), fontWeight: FontWeight.w600, color: TvMetrics.text)),
          ?action,
        ],
      ),
    );
  }
}

/// A browse page: [header], the [hero] carousel, then [rows], over a backdrop that follows the focused title. All the
/// rows are built (a page has a dozen), so Up and Down always find the next row by geometry.
class TvBrowse extends StatefulWidget {
  const TvBrowse({super.key, this.hero = const [], required this.rows, this.header, this.empty});

  final List<TvItem> hero;
  final List<TvRowData> rows;
  final Widget? header;

  /// Shown when there is neither a hero nor a row.
  final Widget? empty;

  @override
  State<TvBrowse> createState() => _TvBrowseState();
}

class _TvBrowseState extends State<TvBrowse> {
  static const settle = Duration(milliseconds: 250);

  final _scroll = ScrollController();
  TvItem? _focused;
  TvItem? _heroItem;
  bool _heroFocused = true;
  String? _backdrop;
  Timer? _settle;

  @override
  void dispose() {
    _settle?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  TvItem? get _shown => _heroFocused && _heroItem != null ? _heroItem : _focused ?? _heroItem;

  void _update() {
    final item = _shown;
    final url = item?.backdrop ?? item?.image;
    if (url == _backdrop) return;
    _settle?.cancel();
    _settle = Timer(settle, () {
      if (mounted) setState(() => _backdrop = url);
    });
  }

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final rows = TvRules.visibleRows(widget.rows);
    final hero = widget.hero;
    final isEmpty = hero.isEmpty && rows.every((r) => r.items.isEmpty && !r.loading);
    return Stack(
      fit: StackFit.expand,
      children: [
        TvBackdrop(url: _backdrop),
        FocusTraversalGroup(
          child: SingleChildScrollView(
            controller: _scroll,
            clipBehavior: Clip.none,
            padding: EdgeInsets.only(top: hero.isEmpty ? layout.px(TvMetrics.safeVertical) : 0, bottom: layout.px(60)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ?widget.header,
                if (hero.isNotEmpty)
                  TvHero(
                    items: hero,
                    onActive: (item) {
                      _heroItem = item;
                      _update();
                    },
                    onFocusChange: (focused) {
                      _heroFocused = focused;
                      _update();
                    },
                  ),
                for (final row in rows)
                  TvTitledRow(
                    key: ValueKey(row.key),
                    row: row,
                    onFocus: (item) {
                      _focused = item;
                      _heroFocused = false;
                      _update();
                    },
                  ),
                if (isEmpty && widget.empty != null) widget.empty!,
              ],
            ),
          ),
        ),
      ],
    );
  }
}
