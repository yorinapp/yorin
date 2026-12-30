import '../settings_split.dart' show settingsRowSelected;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/palette_extras.dart';
import 'settings_controls.dart' show SettingsButtonRow;
import 'settings_icon.dart';

/// The iOS 26 inset grouped list (`.listStyle(.insetGrouped)` / `Form` with `.themedRows()`), measured from the
/// iPhone 17 Pro reference shots (`design-reference/ios/settings*.png`).
abstract final class SettingsMetrics {
  /// Card margin from the screen edges.
  static const margin = 16.0;

  /// Card corner radius (a continuous corner).
  static const radius = 26.0;

  /// Row content inset from the card's edges.
  static const inset = 16.0;

  /// A plain one-line row.
  static const rowHeight = 52.0;

  /// A one-line row with a settings icon.
  static const iconRowHeight = 58.6;

  /// A row with a title and a subtitle.
  static const subtitleRowHeight = 65.3;

  /// The settings icon and the gap after it.
  static const iconSize = 29.0;
  static const iconGap = 14.0;

  /// Where the text starts in a row with an icon (and so its separator).
  static const iconTextInset = inset + iconSize + iconGap;

  /// Space between two cards, and from a card (or a footer) to the next header.
  static const sectionGap = 34.7;
  static const headerGap = 26.0;

  /// From a card to its footer's text, and how much closer the next section sits under a footer than under a
  /// card (the footer's last line reaches into the section gap).
  static const footerTop = 7.0;
  static const footerBottom = 10.5;

  /// Header text line and the gap under it to its card.
  static const headerLine = 22.0;
  static const headerToCard = 9.0;

  /// The first section of a page: from the top of the list (under the navigation bar) to the first card (or its
  /// header).
  static const firstGap = 35.3;
  static const firstHeaderGap = 9.7;

  static const titleSize = 17.0;
  static const subtitleSize = 12.0;
  static const footerSize = 13.0;
}

/// iOS `secondaryLabel`: subtitles, details, headers and footers.
Color settingsSecondaryLabel(BuildContext context) => CupertinoColors.secondaryLabel.resolveFrom(context);

/// The card behind grouped rows (`palette.card(dark:)`), or the system cell colour under [SettingsSystemColors].
Color settingsCardColor(BuildContext context) => SettingsSystemColors.of(context)
    ? CupertinoColors.secondarySystemGroupedBackground.resolveFrom(context)
    : context.palette.card(dark: context.isDark);

/// A list without `.themedBackground()` and `.themedRows()` on iOS: the system grouped background and cell colours
/// whatever the app theme (Settings › Discord, Send to TV). [SettingsPage.systemColors] puts it in.
class SettingsSystemColors extends InheritedWidget {
  const SettingsSystemColors({super.key, required super.child});

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SettingsSystemColors>() != null;

  @override
  bool updateShouldNotify(SettingsSystemColors oldWidget) => false;
}

/// A row type that can say whether it starts with an icon, so the separator above it starts at its text.
abstract interface class SettingsRowLeading {
  bool get hasIcon;
}

/// Marks the first section of a page, which sits closer to the navigation bar (iOS adds no section gap above it).
class SettingsFirstSection extends InheritedWidget {
  const SettingsFirstSection({
    super.key,
    required super.child,
    this.gap = SettingsMetrics.firstGap,
    this.headerGap = SettingsMetrics.firstHeaderGap,
  });

  /// Above a first section without a header, and above a first header. A large title page (the Settings root)
  /// puts its first card right under the title: 0.
  final double gap;
  final double headerGap;

  /// Whether [context] is inside the first section of a page.
  static bool of(BuildContext context) => maybeOf(context) != null;

  static SettingsFirstSection? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SettingsFirstSection>();

  @override
  bool updateShouldNotify(SettingsFirstSection oldWidget) => false;
}

/// An inset grouped section of a settings list in the theme's card colour: an optional header above (17 pt
/// semibold, secondary), the rows on a 26 pt continuous-corner card with hairlines between them, and an optional
/// footer (13 pt, secondary).
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    super.key,
    required this.children,
    this.header,
    this.footer,
    this.hasLeading = true,
    this.background,
    this.headerTrailing,
    this.footerBelow,
  });

  final List<Widget> children;

  /// Overrides the card colour (`Color.clear` for a row with `.listRowBackground(Color.clear)`).
  final Color? background;
  final String? header;

  /// Drawn at the header's trailing end (a header `HStack { Text(title); Spacer(); … }`); needs [header].
  final Widget? headerTrailing;
  final String? footer;

  /// Drawn under the footer's text inside the footer (a footer `VStack(spacing: 6) { Text(…); FeatureCredit(…) }`);
  /// needs [footer].
  final Widget? footerBelow;

  /// Whether rows that are not settings rows start with an icon; their separators then start after it.
  final bool hasLeading;

  @override
  Widget build(BuildContext context) {
    final first = SettingsFirstSection.maybeOf(context);
    final secondary = settingsSecondaryLabel(context);
    final base = CupertinoTheme.of(context).textTheme.textStyle;
    final top = header == null
        ? (first?.gap ?? SettingsMetrics.sectionGap)
        : (first?.headerGap ?? SettingsMetrics.headerGap);
    double insetOf(Widget child) => switch (child) {
      SettingsSeparatorInset(:final separatorInset) => separatorInset,
      SettingsSwitchRow(systemLabel: true, icon: _?) || SettingsRow(systemLabel: true, icon: _?) || SettingsLabelRow() =>
        13.3 + 29 + 15,
      SettingsButtonRow(icon: _?, subtitle: null, trailing: null) => 13.3 + 29 + 15,
      SettingsRowLeading(:final hasIcon) => hasIcon ? SettingsMetrics.iconTextInset : SettingsMetrics.inset,
      _ => hasLeading ? SettingsMetrics.iconTextInset : SettingsMetrics.inset,
    };
    return Padding(
      padding: EdgeInsets.only(top: top),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SettingsMetrics.margin + SettingsMetrics.inset,
                0,
                SettingsMetrics.margin + SettingsMetrics.inset,
                SettingsMetrics.headerToCard,
              ),
              child: SizedBox(
                height: SettingsMetrics.headerLine,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        header!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: base.copyWith(fontSize: 17, fontWeight: FontWeight.w600, color: secondary, letterSpacing: -0.43),
                      ),
                    ),
                    ?headerTrailing,
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: SettingsMetrics.margin),
            child: SettingsCard(
              color: background,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < children.length; i++)
                    _Separated(separated: i > 0, inset: insetOf(children[i]), child: children[i]),
                ],
              ),
            ),
          ),
          if (footer != null) SettingsFooter(footer!, below: footerBelow),
        ],
      ),
    );
  }
}

/// A section footer under a card: 13 pt secondary text, 7 pt below the card; the next section starts 10.5 pt
/// closer than it would under a card.
class SettingsFooter extends StatelessWidget {
  const SettingsFooter(this.text, {super.key, this.color, this.leading, this.below});

  final String text;
  final Color? color;

  /// Under the text, 6 pt below it (a footer `VStack(alignment: .leading, spacing: 6)`).
  final Widget? below;

  /// An icon before the text (a message after an action).
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final style = settingsFooterStyle(context);
    final text = Text(this.text, style: color == null ? style : style.copyWith(color: color));
    final body = below == null
        ? text
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [text, const SizedBox(height: 6), below!],
          );
    return _TrimBottom(
      by: SettingsMetrics.footerBottom,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          SettingsMetrics.margin + SettingsMetrics.inset,
          SettingsMetrics.footerTop,
          SettingsMetrics.margin + SettingsMetrics.inset,
          0,
        ),
        child: leading == null
            ? body
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [leading!, const SizedBox(width: 8), Expanded(child: body)],
              ),
      ),
    );
  }
}

/// Lays its child out at full height but reports [by] less, so what follows overlaps its bottom.
class _TrimBottom extends SingleChildRenderObjectWidget {
  const _TrimBottom({required this.by, required super.child});

  final double by;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTrimBottom(by);

  @override
  void updateRenderObject(BuildContext context, _RenderTrimBottom renderObject) => renderObject.by = by;
}

class _RenderTrimBottom extends RenderProxyBox {
  _RenderTrimBottom(this._by);

  double _by;
  set by(double value) {
    if (value == _by) return;
    _by = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(constraints.loosen(), parentUsesSize: true);
    size = constraints.constrain(Size(child.size.width, (child.size.height - _by).clamp(0, double.infinity)));
  }

  @override
  double computeMinIntrinsicHeight(double width) => (super.computeMinIntrinsicHeight(width) - _by).clamp(0, double.infinity);

  @override
  double computeMaxIntrinsicHeight(double width) => (super.computeMaxIntrinsicHeight(width) - _by).clamp(0, double.infinity);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      child?.hitTest(result, position: position) ?? false;
}

/// A footer's text style: 13 pt on 16 pt lines in the secondary label colour.
TextStyle settingsFooterStyle(BuildContext context) => CupertinoTheme.of(context).textTheme.textStyle.copyWith(
  fontSize: SettingsMetrics.footerSize,
  height: 16 / 13,
  letterSpacing: -0.08,
  color: settingsSecondaryLabel(context),
);

/// The rounded card of a settings section, for content that is not a list of rows.
class SettingsCard extends StatelessWidget {
  const SettingsCard({super.key, required this.child, this.color});

  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) => ClipRSuperellipse(
    borderRadius: BorderRadius.circular(SettingsMetrics.radius),
    child: ColoredBox(color: color ?? settingsCardColor(context), child: child),
  );
}

/// A custom row that says where the hairline above it starts (from the card's leading edge), as a List row's
/// separator follows its text.
abstract interface class SettingsSeparatorInset {
  double get separatorInset;
}

/// One child of a group with the hairline above it, from [inset] to the card's inset on the right. Nothing is
/// drawn for a child that takes no height (a row that hides itself).
class _Separated extends SingleChildRenderObjectWidget {
  const _Separated({required this.separated, required this.inset, required super.child});

  final bool separated;
  final double inset;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSeparated(separated: separated, inset: inset, color: CupertinoColors.separator.resolveFrom(context));

  @override
  void updateRenderObject(BuildContext context, _RenderSeparated renderObject) => renderObject
    ..separated = separated
    ..inset = inset
    ..color = CupertinoColors.separator.resolveFrom(context);
}

class _RenderSeparated extends RenderProxyBox {
  _RenderSeparated({required bool separated, required double inset, required Color color})
    : _separated = separated, // ignore: prefer_initializing_formals
      _inset = inset, // ignore: prefer_initializing_formals
      _color = color; // ignore: prefer_initializing_formals

  bool _separated;
  set separated(bool value) {
    if (value == _separated) return;
    _separated = value;
    markNeedsPaint();
  }

  double _inset;
  set inset(double value) {
    if (value == _inset) return;
    _inset = value;
    markNeedsPaint();
  }

  Color _color;
  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (!_separated || size.height <= 0) return;
    final dpr = WidgetsBinding.instance.platformDispatcher.implicitView?.devicePixelRatio ?? 3;
    final thickness = 1 / dpr;
    context.canvas.drawRect(
      Rect.fromLTWH(offset.dx + _inset, offset.dy, size.width - _inset - SettingsMetrics.inset, thickness),
      Paint()..color = _color,
    );
  }
}

/// The tappable body every settings row shares: the card colour (or [background]), the iOS cell highlight while
/// pressed, a minimum height and the row insets.
/// Rows of a Form in a sheet (the reader's settings sheet) sit [delta] points shorter than a full page's: SwiftUI's
/// sheet Form rows are 50 pt where a page's are 52.
class SettingsRowHeightAdjust extends InheritedWidget {
  const SettingsRowHeightAdjust({super.key, required super.child, this.delta = -2});

  final double delta;

  static double of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SettingsRowHeightAdjust>()?.delta ?? 0;

  @override
  bool updateShouldNotify(SettingsRowHeightAdjust oldWidget) => oldWidget.delta != delta;
}

class SettingsRowBody extends StatefulWidget {
  const SettingsRowBody({
    super.key,
    required this.child,
    required this.minHeight,
    this.onTap,
    this.background,
    this.padding = const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 11),
    this.identifier,
  });

  final Widget child;
  final double minHeight;
  final VoidCallback? onTap;
  final Color? background;
  final EdgeInsets padding;

  /// The row's accessibility identifier for UI tests (SwiftUI `.accessibilityIdentifier`).
  final String? identifier;

  @override
  State<SettingsRowBody> createState() => _SettingsRowBodyState();
}

class _SettingsRowBodyState extends State<SettingsRowBody> {
  bool _pressed = false;

  void _set(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final color = _pressed ? CupertinoColors.systemGrey4.resolveFrom(context) : widget.background;
    Widget body = Container(
      color: color,
      constraints: BoxConstraints(minHeight: widget.minHeight + SettingsRowHeightAdjust.of(context)),
      padding: widget.padding,
      alignment: AlignmentDirectional.centerStart,
      child: widget.child,
    );
    if (widget.onTap != null) {
      // One button to VoiceOver and UI tests, labelled by its texts, as a SwiftUI `NavigationLink` or `Button` row
      // is ("General", or "Sources, 3 installed · repos, add-ons, servers").
      body = MergeSemantics(
        child: Semantics(
          button: true,
          identifier: widget.identifier,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _set(true),
            onTapCancel: () => _set(false),
            onTapUp: (_) => _set(false),
            onTap: widget.onTap,
            child: body,
          ),
        ),
      );
    } else if (widget.identifier != null) {
      body = MergeSemantics(child: Semantics(identifier: widget.identifier, child: body));
    }
    return body;
  }
}

/// The chevron of a row that opens a page: SF `chevron.forward` in the tertiary label colour.
class SettingsChevron extends StatelessWidget {
  const SettingsChevron({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 2.4),
    // The glyph's box is wider than SF's chevron: drawn 3.9 pt to the right so it ends 18.7 pt from the card edge.
    child: Transform.translate(
      offset: const Offset(3.9, 0),
      child: Icon(CupertinoIcons.chevron_forward, size: 18, color: CupertinoColors.tertiaryLabel.resolveFrom(context)),
    ),
  );
}

/// A settings row: an iOS Settings icon, a title with an optional subtitle, optional detail text and a chevron
/// when it opens a page (`SettingsLabel` in a `NavigationLink`).
class SettingsRow extends StatelessWidget implements SettingsRowLeading {
  const SettingsRow({
    super.key,
    required this.title,
    this.icon,
    this.color,
    this.subtitle,
    this.detail,
    this.trailing,
    this.onTap,
    this.chevron = true,
    this.background,
    this.titleColor,
    this.subtitleColor,
    this.detailColor,
    this.glyph,
    this.systemLabel = false,
    this.toggleLabel = false,
    this.enabled = true,
    this.symbol,
    this.identifier,
  });

  /// The SF Symbol in the icon square (see [SettingsIcon.symbol]); [icon] stands in where the host can't draw it.
  final String? symbol;

  /// SwiftUI's `.accessibilityIdentifier` on the row ("settings.sources.row").
  final String? identifier;

  /// False draws the title and subtitle in the disabled grey, as SwiftUI does for a control under `.disabled()`.
  final bool enabled;

  /// SwiftUI's `Toggle { Text(title); Text(subtitle) }`: the system draws the second text as the subtitle, in
  /// subheadline (15 pt on 20-pt lines) rather than the caption `SettingsLabel` uses, so the row is taller.
  final bool toggleLabel;

  /// SwiftUI's `Label` in a list row instead of the app's `SettingsLabel`: the icon 13 pt in and 15 pt before
  /// the text, 2 pt between title and subtitle (Settings › Modes' switches).
  final bool systemLabel;

  final String title;
  final IconData? icon;

  /// Drawn in the icon square instead of [icon] (an SF Symbol CupertinoIcons lacks).
  final Widget? glyph;
  final Color? color;
  final String? subtitle;
  final String? detail;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool chevron;

  /// Overrides the card colour, as the highlighted Sources row.
  final Color? background;

  /// Overrides the title colour (button rows).
  final Color? titleColor;

  /// Override the subtitle's and the detail's colour (a button row's `.secondary`, the tint's secondary level).
  final Color? subtitleColor;
  final Color? detailColor;

  @override
  bool get hasIcon => icon != null;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final base = CupertinoTheme.of(context).textTheme.textStyle;
    final disabled = enabled ? null : CupertinoColors.tertiaryLabel.resolveFrom(context);
    final secondary = disabled ?? subtitleColor ?? settingsSecondaryLabel(context);
    final plainToggle = toggleLabel && subtitle != null;
    final body = systemLabel
        ? const EdgeInsets.fromLTRB(13.3, 11, SettingsMetrics.inset, 11)
        : (plainToggle ? const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 13.5) : null);
    final titleText = Text(
      title,
      style: base.copyWith(color: disabled ?? titleColor ?? palette.onSurface, fontSize: SettingsMetrics.titleSize, height: 22 / 17, letterSpacing: -0.43),
    );
    final label = subtitle == null
        ? titleText
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              titleText,
              SizedBox(height: systemLabel ? 0.3 : (plainToggle ? 3 : 1)),
              Text(
                subtitle!,
                style: plainToggle
                    ? base.copyWith(color: secondary, fontSize: 15, height: 20 / 15, letterSpacing: -0.23)
                    : base.copyWith(color: secondary, fontSize: SettingsMetrics.subtitleSize, height: 16 / 12, letterSpacing: 0),
              ),
            ],
          );
    final showChevron = trailing == null && onTap != null && chevron;
    return SettingsRowBody(
      onTap: onTap,
      identifier: identifier,
      background: settingsRowSelected(context, title) ? palette.primary.withValues(alpha: 0.18) : background,
      padding: body ?? const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 11),
      minHeight: subtitle != null
          ? (systemLabel ? 65.6 : SettingsMetrics.subtitleRowHeight)
          : (icon != null ? SettingsMetrics.iconRowHeight : SettingsMetrics.rowHeight),
      child: Row(
        children: [
          if (icon != null) ...[
            SettingsIcon(icon: icon!, color: color ?? CupertinoColors.systemGrey, glyph: glyph, symbol: symbol),
            SizedBox(width: systemLabel ? 15 : SettingsMetrics.iconGap),
          ],
          Expanded(child: label),
          if (detail != null)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                detail!,
                style: base.copyWith(color: disabled ?? detailColor ?? settingsSecondaryLabel(context), fontSize: SettingsMetrics.titleSize, letterSpacing: -0.43),
              ),
            ),
          ?trailing,
          if (showChevron) const SettingsChevron(),
        ],
      ),
    );
  }
}

/// The iOS 26 switch: a 63 x 28 capsule track in the theme's accent when on, a 37 x 24 white capsule knob.
class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({super.key, required this.value, required this.onChanged, this.activeColor});

  final bool value;

  /// Null disables the switch.
  final ValueChanged<bool>? onChanged;
  final Color? activeColor;

  static const width = 62.0;
  static const height = 28.0;
  static const knobWidth = 37.0;
  static const knobHeight = 24.0;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final enabled = onChanged != null;
    final track = value ? (activeColor ?? palette.primary) : palette.onSurface.withValues(alpha: context.isDark ? 0.26 : 0.24);
    return Semantics(
      toggled: value,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => onChanged!(!value) : null,
        onHorizontalDragEnd: enabled
            ? (details) {
                final v = details.primaryVelocity ?? 0;
                if (v > 0 && !value) onChanged!(true);
                if (v < 0 && value) onChanged!(false);
              }
            : null,
        child: Opacity(
          opacity: enabled ? 1 : 0.5,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            width: width,
            height: height,
            padding: const EdgeInsets.all(2),
            decoration: ShapeDecoration(color: track, shape: const StadiumBorder()),
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutBack,
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: knobWidth,
                height: knobHeight,
                decoration: const ShapeDecoration(
                  color: Color(0xFFFFFFFF),
                  shape: StadiumBorder(),
                  shadows: [BoxShadow(color: Color(0x26000000), blurRadius: 4, offset: Offset(0, 1))],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A row with a switch in the theme's accent (`Toggle` in a settings list).
class SettingsSwitchRow extends StatelessWidget implements SettingsRowLeading {
  const SettingsSwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.icon,
    this.color,
    this.subtitle,
    this.systemLabel = false,
    this.toggleLabel = false,
    this.glyph,
    this.symbol,
    this.identifier,
  });

  /// See [SettingsRow.symbol].
  final String? symbol;

  /// See [SettingsRow.identifier].
  final String? identifier;

  /// See [SettingsRow.glyph].
  final Widget? glyph;

  /// See [SettingsRow.systemLabel].
  final bool systemLabel;

  /// See [SettingsRow.toggleLabel].
  final bool toggleLabel;
  final String title;
  final bool value;

  /// Null disables the switch.
  final ValueChanged<bool>? onChanged;
  final IconData? icon;
  final Color? color;
  final String? subtitle;

  @override
  bool get hasIcon => icon != null;

  /// A SwiftUI `Toggle` row is one control: VoiceOver reads "Incognito mode, Pauses reading history, switch button,
  /// off", and activating it flips the switch.
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      identifier: identifier,
      child: _row(context),
    ),
  );

  Widget _row(BuildContext context) => SettingsRow(
    title: title,
    icon: icon,
    color: color,
    subtitle: subtitle,
    // iOS: a `Toggle` under `.disabled()` greys its label and subtitle too, not only the switch.
    enabled: onChanged != null,
    systemLabel: systemLabel,
    toggleLabel: toggleLabel,
    glyph: glyph,
    symbol: symbol,
    // iOS lets the switch reach 14.7 pt from the card's edge, past the row inset.
    trailing: Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Transform.translate(offset: const Offset(1.3, 0), child: SettingsSwitch(value: value, onChanged: onChanged)),
    ),
  );
}

/// SwiftUI's `Label` as a whole row: a plain symbol and the text, both in [color] (an error in red).
class SettingsLabelRow extends StatelessWidget implements SettingsRowLeading {
  const SettingsLabelRow({
    super.key,
    required this.title,
    required this.leading,
    this.color,
    this.onTap,
    this.chevron = false,
    this.fontSize = 17,
  });

  final String title;

  /// The text size: 17 (body); 13 under `.font(.footnote)`.
  final double fontSize;
  final Widget leading;
  final Color? color;
  final VoidCallback? onTap;

  /// A `Label` in a `NavigationLink`: the chevron after the text.
  final bool chevron;

  @override
  bool get hasIcon => true;

  @override
  Widget build(BuildContext context) {
    final base = CupertinoTheme.of(context).textTheme.textStyle;
    return SettingsRowBody(
      minHeight: SettingsMetrics.rowHeight,
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(13.3, 11, SettingsMetrics.inset, 11),
      child: Row(
        children: [
          SizedBox(width: 29, child: Center(child: leading)),
          const SizedBox(width: 15),
          Expanded(
            child: Text(
              title,
              style: fontSize == 17
                  ? base.copyWith(fontSize: 17, height: 22 / 17, letterSpacing: -0.43, color: color ?? context.palette.onSurface)
                  : base.copyWith(fontSize: fontSize, height: 18 / 13, letterSpacing: -0.08, color: color ?? context.palette.onSurface),
            ),
          ),
          if (chevron) const SettingsChevron(),
        ],
      ),
    );
  }
}
