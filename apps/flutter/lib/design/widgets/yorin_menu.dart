/// Menus as the iPhone app has them: SwiftUI `Menu` (a pull-down from a button) and `.contextMenu` (a long press that
/// lifts the pressed view). On iOS these are the system's own `UIMenu`s through `yorin_native_chrome`'s
/// [NativeMenu]; elsewhere (Android, desktop, tests) a Flutter copy of the iOS 26 menu: a [MenuGlass] card (the page's
/// colour over a saturated blur, so it follows the app theme as system glass follows what is behind it) with 34-point
/// corners that opens over its anchor's corner, 42-point rows with the icon or check on the leading side, inline
/// sections between hairlines, nested submenus.
///
/// Use [YorinMenuButton] for a button that opens a menu, [YorinContextMenu] around a cell that has a context menu,
/// or [showYorinMenu] / [showYorinContextMenu] from code. Keep `CupertinoActionSheet` only where iOS uses
/// `confirmationDialog` (a question with a destructive answer), and sheets where iOS presents a sheet.
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:yorin_native_chrome/yorin_native_chrome.dart';

import 'dpad_focus.dart';

import '../theme.dart';
import 'glass.dart';
import 'sf_symbols.dart';
import '../../l10n/l10n.dart';

/// One element of a menu.
sealed class YorinMenuEntry {
  const YorinMenuEntry();
}

/// A row. [icon] is drawn by Flutter; [symbol] names the SF Symbol for the native menu (derived from a CupertinoIcons
/// [icon] when null). [selected] shows a check (a SwiftUI `Picker` in a `Menu`, or a `Toggle`; the system menu keeps
/// the icon beside it);
/// [trailing] is the small second line (`Text` under the title in a menu `Button`).
class YorinMenuAction extends YorinMenuEntry {
  const YorinMenuAction({
    required this.label,
    required this.onTap,
    this.icon,
    this.symbol,
    this.trailing,
    this.selected = false,
    this.destructive = false,
    this.disabled = false,
    this.iconColor,
  });

  final String label;
  final IconData? icon;
  final String? symbol;
  final String? trailing;
  final bool selected;
  final bool destructive;
  final bool disabled;

  /// Flutter menu only: tints the icon (the native menu draws symbols in the text colour, as iOS does).
  final Color? iconColor;
  final VoidCallback onTap;
}

/// A hairline between groups (SwiftUI `Divider()` or a `Section` boundary).
class YorinMenuDivider extends YorinMenuEntry {
  const YorinMenuDivider();
}

/// A small caption over the rows that follow it, up to the next divider or header (SwiftUI `Section("Sort by")`).
class YorinMenuHeader extends YorinMenuEntry {
  const YorinMenuHeader(this.text);
  final String text;
}

/// A row that opens a nested menu (SwiftUI `Menu` inside a `Menu`).
class YorinSubmenu extends YorinMenuEntry {
  const YorinSubmenu({required this.label, required this.entries, this.icon, this.symbol, this.trailing});
  final String label;
  final IconData? icon;
  final String? symbol;
  final String? trailing;
  final List<YorinMenuEntry> entries;
}

// MARK: Showing

/// Where the last touch went down, for menus opened from a page's context rather than the tapped widget's.
Offset? _lastPointerDown;
bool _tracking = false;

/// Starts noting where touches go down, so a menu opened with a page-wide context still comes out of the tapped
/// spot. Call once at startup (the app does); idempotent.
void ensureMenuAnchorTracking() {
  if (_tracking) return;
  _tracking = true;
  GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
    if (event is PointerDownEvent) _lastPointerDown = event.position;
  });
}

/// The global rectangle of [context]'s render box; when that box is most of the screen (a page's context), a
/// 44-point square around the last touch instead.
Rect? _rectOf(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  if (box == null || !box.attached || !box.hasSize) return null;
  final rect = box.localToGlobal(Offset.zero) & box.size;
  final screen = MediaQuery.maybeSizeOf(context);
  final touch = _lastPointerDown;
  if (screen != null && touch != null && rect.height > screen.height * 0.5 && rect.contains(touch)) {
    return Rect.fromCenter(center: touch, width: 44, height: 44);
  }
  return rect;
}

/// Opens [entries] as a pull-down menu from [context]'s widget (or [anchor], in global coordinates). Completes when
/// the menu closes. [alignEnd] pins the Flutter menu to the anchor's trailing edge; by default it follows the side of
/// the screen the anchor is on, as iOS does.
Future<void> showYorinMenu(
  BuildContext context,
  List<YorinMenuEntry> entries, {
  Rect? anchor,
  bool? alignEnd,
  String? title,
  Color? iconTint,
}) async {
  final rect = anchor ?? _rectOf(context);
  if (rect == null || entries.isEmpty) return;
  if (NativeMenu.isSupported) {
    final shown = await NativeMenu.show(anchor: rect, items: nativeMenuItems(entries), title: title, iconTint: iconTint);
    if (shown || !context.mounted) return;
  }
  if (!context.mounted) return;
  await _pushFlutterMenu(context, rect: rect, entries: entries, alignEnd: alignEnd, title: title, iconTint: iconTint);
}

/// Opens [entries] as a context menu for [context]'s widget: [preview] is lifted (the pressed widget itself when
/// null) with the menu beside it. [previewImage] is its picture for the native menu (PNG at the screen's scale).
Future<void> showYorinContextMenu(
  BuildContext context,
  List<YorinMenuEntry> entries, {
  Rect? anchor,
  Widget? preview,
  Uint8List? previewImage,
  double cornerRadius = 12,
  Color? iconTint,
  Offset? location,
}) async {
  final rect = anchor ?? _rectOf(context);
  if (rect == null || entries.isEmpty) return;
  if (NativeMenu.isSupported) {
    // Without a picture there is nothing to lift: the plain menu from the widget.
    final shown = previewImage == null
        ? await NativeMenu.show(anchor: rect, items: nativeMenuItems(entries), iconTint: iconTint)
        : await NativeMenu.showContextMenu(
            anchor: rect,
            items: nativeMenuItems(entries),
            preview: previewImage,
            cornerRadius: cornerRadius,
            iconTint: iconTint,
            location: location,
          );
    if (shown || !context.mounted) return;
  }
  if (!context.mounted) return;
  HapticFeedback.mediumImpact();
  // Pressed on one half of the screen, the menu lines up with that side of the preview, as UIKit's does.
  final alignEnd = location == null ? null : rect.left + location.dx > MediaQuery.sizeOf(context).width / 2;
  await _pushFlutterMenu(
    context,
    rect: rect,
    entries: entries,
    alignEnd: alignEnd,
    preview: preview,
    cornerRadius: cornerRadius,
    iconTint: iconTint,
  );
}

/// A picker as a menu (SwiftUI `Picker` with the `.menu` style, the default in a `Form`): [options] with a check on
/// [current], from [context]'s widget. Completes with the pick, or null when the menu was dismissed.
Future<T?> showYorinPicker<T>(
  BuildContext context, {
  required List<T> options,
  required String Function(T) titleOf,
  T? current,
  IconData? Function(T)? iconOf,
  String? Function(T)? subtitleOf,
  Rect? anchor,
  bool? alignEnd,
  String? title,
}) async {
  T? picked;
  await showYorinMenu(
    context,
    [
      for (final option in options)
        YorinMenuAction(
          label: titleOf(option),
          icon: iconOf?.call(option),
          trailing: subtitleOf?.call(option),
          selected: option == current,
          onTap: () => picked = option,
        ),
    ],
    anchor: anchor,
    alignEnd: alignEnd,
    title: title,
  );
  return picked;
}

/// One option of [showYorinChoices]: what picking it returns, its row, and whether it is the current one.
class YorinMenuChoice<T> {
  const YorinMenuChoice({required this.value, required this.label, this.selected = false, this.icon, this.trailing});
  final T value;
  final String label;
  final bool selected;
  final IconData? icon;
  final String? trailing;
}

/// [choices] as a menu from [context]'s widget; completes with the picked value, or null when dismissed.
Future<T?> showYorinChoices<T>(BuildContext context, List<YorinMenuChoice<T>> choices, {bool? alignEnd, String? title}) async {
  T? picked;
  await showYorinMenu(
    context,
    [
      for (final c in choices)
        YorinMenuAction(label: c.label, icon: c.icon, trailing: c.trailing, selected: c.selected, onTap: () => picked = c.value),
    ],
    alignEnd: alignEnd,
    title: title,
  );
  return picked;
}

/// [entries] as native menu elements: rows between dividers or after a header become inline sections.
List<NativeMenuElement> nativeMenuItems(List<YorinMenuEntry> entries) {
  final groups = <(String?, List<NativeMenuElement>)>[];
  String? title;
  var current = <NativeMenuElement>[];
  void close() {
    if (current.isNotEmpty || title != null) groups.add((title, current));
    current = [];
    title = null;
  }

  for (final entry in entries) {
    switch (entry) {
      case YorinMenuDivider():
        close();
      case YorinMenuHeader(:final text):
        close();
        title = text;
      case YorinMenuAction():
        current.add(NativeMenuAction(
          title: entry.label,
          subtitle: entry.trailing,
          // A checked row keeps its icon beside the check, as a SwiftUI `Picker` of `Label`s does. For the check
          // in place of the icon (the mode menu), pass the `checkmark` symbol unchecked.
          symbol: entry.symbol ?? sfSymbolFor(entry.icon),
          checked: entry.selected,
          destructive: entry.destructive,
          disabled: entry.disabled,
          onSelected: entry.onTap,
        ));
      case YorinSubmenu():
        current.add(NativeSubmenu(
          title: entry.label,
          subtitle: entry.trailing,
          symbol: entry.symbol ?? sfSymbolFor(entry.icon),
          children: nativeMenuItems(entry.entries),
        ));
    }
  }
  close();
  if (groups.length == 1 && groups.first.$1 == null) return groups.first.$2;
  return [for (final (title, children) in groups) NativeMenuSection(title: title, children: children)];
}

// MARK: Widgets

/// A button that opens a menu on tap (SwiftUI `Menu { … } label: { … }`). [entries] is built when it opens, so it
/// reads the current state.
class YorinMenuButton extends StatefulWidget {
  const YorinMenuButton({
    super.key,
    required this.entries,
    required this.child,
    this.enabled = true,
    this.semanticLabel,
    this.alignEnd,
    this.title,
    this.anchor,
    this.iconTint,
  });

  final List<YorinMenuEntry> Function() entries;
  final Widget child;
  final bool enabled;
  final String? semanticLabel;
  final bool? alignEnd;
  final String? title;

  /// The rectangle (global coordinates) the menu opens from, when it is not the button itself: a toolbar item's
  /// menu opens from its whole glass group, as on iOS. Null (or returning null) uses the button.
  final Rect? Function()? anchor;

  /// The menu's icons in this colour (SwiftUI's `.tint`); null for the text colour.
  final Color? iconTint;

  @override
  State<YorinMenuButton> createState() => _YorinMenuButtonState();
}

class _YorinMenuButtonState extends State<YorinMenuButton> {
  bool _pressed = false;

  void _press(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _press(true) : null,
        onTapCancel: enabled ? () => _press(false) : null,
        onTapUp: enabled ? (_) => _press(false) : null,
        onTap: enabled
            ? () => showYorinMenu(context, widget.entries(), anchor: widget.anchor?.call(), alignEnd: widget.alignEnd, title: widget.title, iconTint: widget.iconTint)
            : null,
        child: AnimatedOpacity(
          opacity: !enabled ? 0.35 : (_pressed ? 0.55 : 1),
          duration: Duration(milliseconds: _pressed ? 0 : 180),
          child: widget.child,
        ),
      ),
    );
  }
}

/// A long-press context menu around [child] (SwiftUI `.contextMenu`): the child shrinks a little under the finger,
/// then lifts out of the page with the menu beside it. [onTap] keeps the child's own tap.
class YorinContextMenu extends StatefulWidget {
  const YorinContextMenu({
    super.key,
    required this.entries,
    required this.child,
    this.onTap,
    this.enabled = true,
    this.cornerRadius = 12,
    this.preview,
    this.iconTint,
    this.previewBackground,
  });

  final List<YorinMenuEntry> Function() entries;
  final Widget child;
  final VoidCallback? onTap;
  final bool enabled;

  /// The lifted preview's corner radius (a cover's 8, a card's 16...).
  final double cornerRadius;

  /// What lifts, when it should differ from [child] (SwiftUI's `preview:`).
  final Widget? preview;

  /// The menu's icons in this colour (SwiftUI's `.tint`); null for the text colour.
  final Color? iconTint;

  /// Behind the lifted preview, for a child without a background of its own (a SwiftUI list row lifts as a card in
  /// the cell colour); null lifts the child as it is drawn.
  final Color? previewBackground;

  @override
  State<YorinContextMenu> createState() => _YorinContextMenuState();
}

class _YorinContextMenuState extends State<YorinContextMenu> {
  final _boundary = GlobalKey();
  bool _pressed = false;
  bool _lifted = false;

  void _press(bool value) {
    if (_pressed != value && mounted) setState(() => _pressed = value);
  }

  Future<Uint8List?> _snapshot() async {
    final render = _boundary.currentContext?.findRenderObject();
    if (render is! RenderRepaintBoundary || !render.hasSize) return null;
    try {
      var image = await render.toImage(pixelRatio: MediaQuery.devicePixelRatioOf(context));
      final background = widget.previewBackground;
      if (background != null) {
        // The picture over the background colour, as UIKit lifts a list cell.
        final recorder = ui.PictureRecorder();
        final size = Size(image.width.toDouble(), image.height.toDouble());
        Canvas(recorder)
          ..drawRect(Offset.zero & size, Paint()..color = background)
          ..drawImage(image, Offset.zero, Paint());
        final picture = recorder.endRecording();
        final composed = await picture.toImage(image.width, image.height);
        picture.dispose();
        image.dispose();
        image = composed;
      }
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// Where the long press began, in the child's coordinates: UIKit aligns the menu to that side of the preview.
  Offset? _pressAt;

  Future<void> _open() async {
    _press(false);
    final entries = widget.entries();
    if (entries.isEmpty) return;
    final anchor = _rectOf(_boundary.currentContext ?? context);
    if (anchor == null) return;
    final image = NativeMenu.isSupported ? await _snapshot() : null;
    if (!mounted) return;
    // The lifted copy stands in for the child while the menu is up (natively only when there is a picture).
    setState(() => _lifted = image != null || !NativeMenu.isSupported);
    await showYorinContextMenu(
      context,
      entries,
      anchor: anchor,
      preview: widget.previewBackground == null
          ? widget.preview ?? widget.child
          : ColoredBox(color: widget.previewBackground!, child: widget.preview ?? widget.child),
      previewImage: image,
      cornerRadius: widget.cornerRadius,
      iconTint: widget.iconTint,
      location: _pressAt,
    );
    if (mounted) setState(() => _lifted = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onTap, child: widget.child);
    }
    return DpadFocus(
      onSelect: widget.onTap,
      onMenu: _open,
      radius: widget.cornerRadius,
      child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onTapDown: (_) => _press(true),
      onTapCancel: () => _press(false),
      onTapUp: (_) => _press(false),
      onLongPressStart: (details) {
        _pressAt = details.localPosition;
        _open();
      },
      onLongPressCancel: () => _press(false),
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1,
        duration: Duration(milliseconds: _pressed ? 400 : 150),
        curve: Curves.easeOut,
        child: Opacity(
          opacity: _lifted ? 0 : 1,
          child: RepaintBoundary(key: _boundary, child: widget.child),
        ),
      ),
    ),
    );
  }
}

// MARK: The Flutter menu

/// The menu's measured metrics (`design-reference/ios/mode-switch-*.png`).
abstract final class MenuMetrics {
  static const minWidth = 250.0;
  static const radius = 34.0;
  static const rowHeight = 42.0;
  static const verticalPadding = 10.0;
  static const iconCenter = 40.0;
  static const titleStart = 64.0;
  static const trailingPadding = 24.0;
  static const dividerInset = 24.0;
  static const screenMargin = 16.0;
}

/// The name of the Flutter menu's route: the shell's covering-route count skips it (a menu does not hide the tab bar).
const yorinMenuRouteName = 'yorin-menu';

Future<void> _pushFlutterMenu(
  BuildContext context, {
  required Rect rect,
  required List<YorinMenuEntry> entries,
  bool? alignEnd,
  String? title,
  Widget? preview,
  double cornerRadius = 12,
  Color? iconTint,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final palette = context.palette;
  final dark = context.isDark;
  final theme = CupertinoTheme.of(context);
  // A pull-down takes the place of its button's glass while it is up (iOS 26 morphs one into the other).
  final morph = preview == null;
  if (morph) GlassMorph.source.value = rect;
  final shown = navigator.push(
    PageRouteBuilder<void>(
      settings: const RouteSettings(name: yorinMenuRouteName),
      opaque: false,
      barrierDismissible: true,
      barrierColor: const Color(0x00000000),
      barrierLabel: context.l10n.coreCloseMenu,
      transitionDuration: const Duration(milliseconds: 260),
      reverseTransitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (context, animation, secondary) => YorinTheme(
        palette: palette,
        dark: dark,
        child: CupertinoTheme(
          data: theme,
          child: _MenuOverlay(
            rect: rect,
            entries: entries,
            alignEnd: alignEnd,
            title: title,
            animation: animation,
            preview: preview,
            cornerRadius: cornerRadius,
            iconTint: iconTint,
          ),
        ),
      ),
    ),
  );
  if (!morph) return shown;
  return shown.whenComplete(() {
    if (GlassMorph.source.value == rect) GlassMorph.source.value = null;
  });
}

class _MenuOverlay extends StatefulWidget {
  const _MenuOverlay({
    required this.rect,
    required this.entries,
    required this.alignEnd,
    required this.title,
    required this.animation,
    required this.preview,
    required this.cornerRadius,
    this.iconTint,
  });

  final Rect rect;
  final List<YorinMenuEntry> entries;
  final bool? alignEnd;
  final String? title;
  final Animation<double> animation;
  final Widget? preview;
  final double cornerRadius;
  final Color? iconTint;

  @override
  State<_MenuOverlay> createState() => _MenuOverlayState();
}

class _MenuOverlayState extends State<_MenuOverlay> {
  /// Open submenus, innermost last.
  final _stack = <YorinSubmenu>[];

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screen = media.size;
    final padding = media.padding;
    final rect = widget.rect;
    final contextMenu = widget.preview != null;
    final fade = CurvedAnimation(parent: widget.animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeIn);
    final grow = CurvedAnimation(parent: widget.animation, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);
    final end = widget.alignEnd ?? rect.center.dx > screen.width / 2;
    final maxWidth = screen.width - MenuMetrics.screenMargin * 2;
    final top = padding.top + 8;
    final bottom = screen.height - padding.bottom - 8;

    final entries = _stack.isEmpty ? widget.entries : _stack.last.entries;
    final menu = _MenuCard(
      title: _stack.isEmpty ? widget.title : null,
      back: _stack.isEmpty ? null : _stack.last.label,
      onBack: () => setState(_stack.removeLast),
      entries: entries,
      onSubmenu: (submenu) => setState(() => _stack.add(submenu)),
      onClose: _close,
      iconTint: widget.iconTint,
    );

    final children = <Widget>[
      // The page dims (a context menu also blurs it); a tap outside closes.
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _close,
          child: FadeTransition(
            opacity: fade,
            child: contextMenu
                ? GlassBackdrop(
                    filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: ColoredBox(color: Color(context.isDark ? 0x66000000 : 0x33000000)),
                  )
                : const SizedBox.expand(),
          ),
        ),
      ),
    ];

    if (contextMenu) {
      // The lifted preview, then the menu under it (over it when there is no room below), aligned to its side.
      final spaceBelow = bottom - rect.bottom;
      final below = spaceBelow >= 220 || spaceBelow >= rect.top - top;
      children.add(Positioned.fromRect(
        rect: rect,
        child: ScaleTransition(
          scale: Tween<double>(begin: 1, end: 1.03).animate(grow),
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.cornerRadius),
                boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 24, offset: Offset(0, 8))],
              ),
              child: ClipRRect(borderRadius: BorderRadius.circular(widget.cornerRadius), child: widget.preview),
            ),
          ),
        ),
      ));
      children.add(_positioned(
        left: end ? null : rect.left.clamp(MenuMetrics.screenMargin, screen.width),
        right: end ? (screen.width - rect.right).clamp(MenuMetrics.screenMargin, screen.width) : null,
        top: below ? rect.bottom + 12 : null,
        bottom: below ? null : screen.height - rect.top + 12,
        maxWidth: maxWidth,
        maxHeight: below ? bottom - rect.bottom - 12 : rect.top - 12 - top,
        alignment: below ? (end ? Alignment.topRight : Alignment.topLeft) : (end ? Alignment.bottomRight : Alignment.bottomLeft),
        fade: fade,
        grow: grow,
        child: menu,
      ));
    } else {
      // A pull-down grows out of its button's corner, over the button, as on iOS 26; upward when there is no room.
      final down = bottom - rect.top >= 240 || bottom - rect.top >= rect.bottom - top;
      children.add(_positioned(
        left: end ? null : rect.left.clamp(MenuMetrics.screenMargin, screen.width),
        right: end ? (screen.width - rect.right).clamp(MenuMetrics.screenMargin, screen.width) : null,
        top: down ? rect.top.clamp(top, screen.height) : null,
        bottom: down ? null : (screen.height - rect.bottom).clamp(screen.height - bottom, screen.height),
        maxWidth: maxWidth,
        maxHeight: down ? bottom - rect.top.clamp(top, screen.height) : rect.bottom - top,
        alignment: down ? (end ? Alignment.topRight : Alignment.topLeft) : (end ? Alignment.bottomRight : Alignment.bottomLeft),
        fade: fade,
        grow: grow,
        child: menu,
      ));
    }
    return Stack(children: children);
  }

  Widget _positioned({
    required double? left,
    required double? right,
    required double? top,
    required double? bottom,
    required double maxWidth,
    required double maxHeight,
    required Alignment alignment,
    required Animation<double> fade,
    required Animation<double> grow,
    required Widget child,
  }) =>
      Positioned(
        left: left,
        right: right,
        top: top,
        bottom: bottom,
        child: FadeTransition(
          opacity: fade,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.6, end: 1).animate(grow),
            alignment: alignment,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: MenuMetrics.minWidth,
                maxWidth: maxWidth,
                maxHeight: maxHeight < 120 ? 120 : maxHeight,
              ),
              child: IntrinsicWidth(child: child),
            ),
          ),
        ),
      );
}

class _MenuCard extends StatelessWidget {
  const _MenuCard({
    required this.title,
    required this.back,
    required this.onBack,
    required this.entries,
    required this.onSubmenu,
    required this.onClose,
    this.iconTint,
  });

  final String? title;
  final String? back;
  final VoidCallback onBack;
  final List<YorinMenuEntry> entries;
  final ValueChanged<YorinSubmenu> onSubmenu;
  final VoidCallback onClose;

  /// Icons of plain rows in this colour (SwiftUI's `.tint` on a `Menu`); null for the text colour.
  final Color? iconTint;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final rows = <Widget>[
      if (title != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(MenuMetrics.titleStart - 36, 4, MenuMetrics.trailingPadding, 6),
          child: Text(
            title!,
            style: TextStyle(fontSize: 13, color: palette.onSurface.withValues(alpha: 0.5)),
          ),
        ),
      if (back != null)
        _Row(
          label: back!,
          icon: CupertinoIcons.chevron_back,
          bold: true,
          onTap: onBack,
        ),
      if (back != null) const _Divider(),
    ];
    var previousWasRow = false;
    for (final entry in entries) {
      switch (entry) {
        case YorinMenuDivider():
          if (previousWasRow) rows.add(const _Divider());
          previousWasRow = false;
        case YorinMenuHeader(:final text):
          if (previousWasRow) rows.add(const _Divider());
          rows.add(Padding(
            padding: const EdgeInsets.fromLTRB(MenuMetrics.iconCenter - 12, 4, MenuMetrics.trailingPadding, 2),
            child: Text(text, style: TextStyle(fontSize: 13, color: palette.onSurface.withValues(alpha: 0.5))),
          ));
          previousWasRow = false;
        case YorinMenuAction():
          rows.add(_Row(
            label: entry.label,
            subtitle: entry.trailing,
            icon: entry.selected ? CupertinoIcons.checkmark : entry.icon,
            iconColor: entry.selected ? null : entry.iconColor ?? (entry.destructive || entry.disabled ? null : iconTint),
            destructive: entry.destructive,
            disabled: entry.disabled,
            selected: entry.selected,
            onTap: () {
              HapticFeedback.selectionClick();
              onClose();
              entry.onTap();
            },
          ));
          previousWasRow = true;
        case YorinSubmenu():
          rows.add(_Row(
            label: entry.label,
            subtitle: entry.trailing,
            icon: entry.icon,
            iconColor: iconTint,
            chevron: true,
            onTap: () => onSubmenu(entry),
          ));
          previousWasRow = true;
      }
    }
    return MenuGlass(
      radius: MenuMetrics.radius,
      child: DefaultTextStyle(
        style: CupertinoTheme.of(context).textTheme.textStyle,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: MenuMetrics.verticalPadding),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(MenuMetrics.dividerInset, 10, MenuMetrics.dividerInset, 11),
        child: Container(height: 0.5, color: context.palette.onSurface.withValues(alpha: context.isDark ? 0.16 : 0.1)),
      );
}

class _Row extends StatefulWidget {
  const _Row({
    required this.label,
    required this.onTap,
    this.subtitle,
    this.icon,
    this.iconColor,
    this.destructive = false,
    this.disabled = false,
    this.selected = false,
    this.chevron = false,
    this.bold = false,
  });

  final String label;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;
  final bool destructive;
  final bool disabled;
  final bool selected;
  final bool chevron;
  final bool bold;
  final VoidCallback onTap;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _pressed = false;

  void _press(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    final base = widget.destructive ? const Color(0xFFFF3B30) : palette.onSurface.withValues(alpha: dark ? 0.92 : 0.88);
    final color = widget.disabled ? base.withValues(alpha: 0.3) : base;
    final enabled = !widget.disabled;
    return Semantics(
      button: true,
      enabled: enabled,
      selected: widget.selected,
      label: widget.label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _press(true) : null,
        onTapCancel: enabled ? () => _press(false) : null,
        onTapUp: enabled ? (_) => _press(false) : null,
        onTap: enabled ? widget.onTap : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: MenuMetrics.rowHeight),
          margin: const EdgeInsets.symmetric(horizontal: 8),
          decoration: ShapeDecoration(
            color: _pressed ? GlassTokens.selection(dark: dark) : const Color(0x00000000),
            shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(MenuMetrics.rowHeight / 2)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: MenuMetrics.titleStart - 8,
                child: widget.icon == null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(left: MenuMetrics.iconCenter - 8 - 14),
                        child: SizedBox(
                          width: 28,
                          child: Icon(widget.icon, size: widget.selected ? 21 : 20, color: widget.iconColor ?? color),
                        ),
                      ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.label,
                        style: TextStyle(fontSize: 17, letterSpacing: -0.43, color: color, fontWeight: widget.bold ? FontWeight.w600 : null),
                      ),
                      if (widget.subtitle != null)
                        Text(widget.subtitle!, style: TextStyle(fontSize: 13, letterSpacing: -0.08, color: palette.onSurface.withValues(alpha: 0.5))),
                    ],
                  ),
                ),
              ),
              if (widget.chevron)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Icon(CupertinoIcons.chevron_forward, size: 15, color: palette.onSurface.withValues(alpha: 0.5)),
                ),
              const SizedBox(width: MenuMetrics.trailingPadding - 8),
            ],
          ),
        ),
      ),
    );
  }
}
