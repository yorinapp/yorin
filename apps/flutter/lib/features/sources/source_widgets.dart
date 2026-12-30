/// Pieces the Browse tab and the Sources pages share (iOS `SourcesComponents`, `SourceBadges`, `SourceIcon`).
library;

import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/source_image.dart';
import '../../sources/manga_source.dart' show sourcesProvider;
import '../../sources/runtime/suwayomi/suwayomi_client.dart' show SuwayomiSource;
import 'install_queue.dart';
import 'source_health.dart';
import 'sources_catalog.dart';
import '../../l10n/l10n.dart';

/// The icon an installed source has: its extension's icon file (JS) or the repository's icon address (Mihon).
class SourceIconData {
  const SourceIconData({this.file, this.url});
  final File? file;
  final String? url;
}

/// Each installed source's icon (iOS `SourceItem.iconURL`, which every installed source carries, a server's too):
/// the source's own address (Suwayomi), else its extension's icon file, else the address the repository lists, else
/// the extension item's own address (Mihon, media and Aidoku `source.iconUrl`).
final sourceIconsProvider = Provider<Map<int, SourceIconData>>((ref) {
  final catalog = {for (final e in ref.watch(uniqueCatalogProvider)) e.id: e};
  final icons = <int, SourceIconData>{};
  for (final ext in ref.watch(installedExtensionsProvider)) {
    final url = _nonEmpty(catalog[ext.id]?.iconUrl) ?? _nonEmpty(ext.iconUrl);
    final data = SourceIconData(file: ext.icon, url: url);
    if (data.file == null && data.url == null) continue;
    for (final id in ext.sourceIds) {
      icons[id] = data;
    }
  }
  for (final source in ref.watch(sourcesProvider)) {
    final own = switch (source) {
      final SuwayomiSource s => _nonEmpty(s.iconUrl),
      _ => null,
    };
    if (own != null) icons[source.id] = SourceIconData(url: own);
  }
  return icons;
});

String? _nonEmpty(String? s) => s == null || s.trim().isEmpty ? null : s;

/// A source's icon (iOS `SourceIcon`): the picture when there is one, otherwise the first letter of its name on the
/// theme colour, in a square with 22% corners; with the health dot (11 points, ringed in the system background) at
/// the bottom-trailing corner when [dot] is set. [lang] is kept for callers; iOS draws no language on the tile (the
/// "FR" on Pepper&Carrot's icon is part of its picture).
class SourceIconView extends StatelessWidget {
  const SourceIconView({super.key, required this.name, this.lang, this.size = 40, this.data, this.url, this.dot});

  final String name;
  final String? lang;
  final double size;
  final SourceIconData? data;
  final String? url;

  /// The health dot at the corner.
  final SourceHealthDot? dot;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final radius = BorderRadius.circular(size * 0.22);
    final letter = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    ImageProvider? image;
    final file = data?.file;
    final address = data?.url ?? url;
    if (file != null) {
      image = FileImage(file);
    } else if (address != null && address.isNotEmpty) {
      image = sourceImageProvider(address, cacheWidth: (size * 3).ceil());
    }
    final placeholder = ColoredBox(
      color: palette.primary,
      child: Center(
        child: Text(letter, style: TextStyle(fontSize: size * 0.45, fontWeight: FontWeight.w600, color: palette.onPrimary)),
      ),
    );
    return ExcludeSemantics(
      excluding: dot == null,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: radius,
                child: image == null
                    ? placeholder
                    : Image(
                        image: image,
                        fit: BoxFit.contain,
                        errorBuilder: (context, _, _) => placeholder,
                      ),
              ),
            ),
            if (dot != null)
              // SwiftUI: an 11-point circle, a 2-point system-background ring, offset 3 points out of the corner.
              Positioned(
                right: -3 - 1,
                bottom: -3 - 1,
                child: Semantics(
                  label: dot!.label,
                  child: Container(
                    width: 13,
                    height: 13,
                    decoration: BoxDecoration(
                      color: switch (dot!) {
                        SourceHealthDot.green => const Color(0xFF34C759),
                        SourceHealthDot.amber => const Color(0xFFFF9500),
                        SourceHealthDot.red => const Color(0xFFFF3B30),
                      },
                      shape: BoxShape.circle,
                      border: Border.all(color: context.isDark ? const Color(0xFF000000) : const Color(0xFFFFFFFF), width: 2),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// iOS `tertiaryLabel`: the section headers and their Hide buttons in the source lists.
Color tertiaryLabel(BuildContext context) => context.isDark ? const Color(0x4DEBEBF5) : const Color(0x4D3C3C43);

/// iOS `secondaryLabel` (60% of the label grey, not of black).
Color secondaryLabel(BuildContext context) => context.isDark ? const Color(0x99EBEBF5) : const Color(0x993C3C43);

/// One section of the iOS 26 inset-grouped source lists (Browse › Sources, Settings › Sources): the small spaced
/// caps header in the tertiary label colour with an optional button at its end, and the rows on a card with
/// continuous corners (a one-row card is nearly a capsule) and separators inset on both sides.
class SourcesSection extends StatelessWidget {
  const SourcesSection({
    super.key,
    this.header,
    this.headerTrailing,
    required this.children,
    this.separatorIndent = 69,
    this.bottomSpacing = 28,
  });

  final String? header;
  final Widget? headerTrailing;
  final List<Widget> children;

  /// Where separators start (the row's text); they end 16 points before the card's edge.
  final double separatorIndent;
  final double bottomSpacing;

  /// The card's corner radius, as iOS 26 rounds an inset-grouped section: rounder for a single row.
  static double radiusFor(int rows) => 26;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    final shape = RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radiusFor(children.length)));
    return Padding(
      padding: EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, bottomSpacing),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        header!.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosType.caption.semibold.copyWith(letterSpacing: 0.7, color: tertiaryLabel(context)),
                      ),
                    ),
                  ),
                  ?headerTrailing,
                ],
              ),
            ),
          ClipPath(
            clipper: ShapeBorderClipper(shape: shape),
            child: ColoredBox(
              color: card,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0)
                      Padding(
                        padding: EdgeInsetsDirectional.only(start: separatorIndent, end: Spacing.l),
                        child: Container(height: 1 / 3, color: palette.separator),
                      ),
                    children[i],
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The header's Hide or One list button (`Label(…, systemImage: "eye.slash")`, caption semibold, tertiary).
class SectionHeaderButton extends StatelessWidget {
  const SectionHeaderButton({super.key, required this.label, required this.onTap, this.semanticLabel});
  final String label;
  final VoidCallback onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final color = tertiaryLabel(context);
    return Semantics(
      button: true,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.eye_slash, size: 15, color: color),
            const SizedBox(width: 6),
            Text(label, style: IosType.caption.semibold.copyWith(color: color)),
          ],
        ),
      ),
    );
  }
}

/// The Install, Update or progress control of an extension row (iOS `SourceGetControl`): idle and failed are a
/// solid primary capsule ("Retry" when failed) in a 44-point frame; queued reads "Waiting"; working is a spinner;
/// downloading is a 24-point progress ring; done is a green check.
class SourceGetControl extends StatelessWidget {
  const SourceGetControl({super.key, required this.state, this.title, required this.onPressed});

  final InstallState state;

  /// The idle button's text; Install when null.
  final String? title;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    switch (state) {
      case InstallQueued():
        return Text(context.l10n.browseQueueWaiting, style: IosType.caption.semibold.copyWith(color: secondaryLabel(context)));
      case InstallWorking():
        return const SizedBox(width: 28, height: 28, child: Center(child: CupertinoActivityIndicator()));
      case InstallDownloading(:final fraction):
        return Semantics(
          label: context.l10n.browseDownloadingPercent((fraction * 100).toInt()),
          excludeSemantics: true,
          child: SizedBox(
            width: 24,
            height: 24,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: fraction < 0.03 ? 0.03 : fraction),
              duration: const Duration(milliseconds: 150),
              builder: (context, value, _) => CustomPaint(painter: ProgressRingPainter(value, palette.primary)),
            ),
          ),
        );
      case InstallDone():
        return Icon(
          CupertinoIcons.checkmark_circle_fill,
          size: 22,
          color: CupertinoColors.systemGreen.resolveFrom(context),
          semanticLabel: context.l10n.browseInstalled,
        );
      case InstallFailed():
        return _Pill(label: context.l10n.commonRetry, semanticLabel: context.l10n.browseRetryInstall, onPressed: onPressed);
      case InstallIdle():
        final label = title ?? context.l10n.browseInstall;
        return _Pill(label: label, semanticLabel: label, onPressed: onPressed);
    }
  }
}

/// A 3-point ring on the primary colour at 20%, filled clockwise from the top to [fraction] (iOS
/// `SourceGetControl.downloading`).
class ProgressRingPainter extends CustomPainter {
  const ProgressRingPainter(this.fraction, this.color);
  final double fraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const width = 3.0;
    final rect = Rect.fromLTWH(width / 2, width / 2, size.width - width, size.height - width);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = color.withValues(alpha: 0.2);
    canvas.drawOval(rect, track);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(rect, -1.5707963267948966, 6.283185307179586 * fraction.clamp(0.0, 1.0), false, arc);
  }

  @override
  bool shouldRepaint(ProgressRingPainter old) => old.fraction != fraction || old.color != color;
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.semanticLabel, required this.onPressed});
  final String label;
  final String semanticLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Center(
            widthFactor: 1,
            child: Container(
              constraints: const BoxConstraints(minHeight: 32),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder()),
              child: Text(label, style: IosType.subheadline.bold.copyWith(color: palette.onPrimary)),
            ),
          ),
        ),
      ),
    );
  }
}

/// iOS `SourceHealthLine.Tone.dot`.
Color healthToneDot(BuildContext context, HealthTone tone) => switch (tone) {
      HealthTone.ok || HealthTone.update => CupertinoColors.systemGreen.resolveFrom(context),
      HealthTone.warn => CupertinoColors.systemOrange.resolveFrom(context),
      HealthTone.bad => CupertinoColors.systemRed.resolveFrom(context),
      HealthTone.quiet => secondaryLabel(context).withValues(alpha: 0.3),
    };

/// An installed source's 40-point icon with the health-tone dot (iOS `SourceMark`): 12 points, ringed in the card
/// colour, 3 points out of the bottom-trailing corner.
class SourceMark extends StatelessWidget {
  const SourceMark({super.key, required this.name, this.url, this.data, this.tone = HealthTone.quiet, this.showsDot = true});
  final String name;
  final String? url;
  final SourceIconData? data;
  final HealthTone tone;
  final bool showsDot;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      width: 40,
      height: 40,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          SourceIconView(name: name, url: url, data: data, size: 40),
          if (showsDot)
            Positioned(
              right: -3,
              bottom: -3,
              child: ExcludeSemantics(
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: healthToneDot(context, tone),
                    shape: BoxShape.circle,
                    border: Border.all(color: palette.card(dark: context.isDark), width: 2),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The detail and health words of an installed source row (iOS `SourceMetaLine`): caption, two lines at most,
/// tinted by the health tone (accent for an update, red, orange, else secondary).
class SourceMetaLine extends StatelessWidget {
  const SourceMetaLine({super.key, required this.detail, required this.health});
  final String detail;
  final SourceHealthLine health;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final text = [detail, health.text].where((t) => t.isNotEmpty).join(' · ');
    final color = switch (health.tone) {
      HealthTone.update => palette.readableAccent(palette.background),
      HealthTone.bad => CupertinoColors.systemRed.resolveFrom(context),
      HealthTone.warn => CupertinoColors.systemOrange.resolveFrom(context),
      HealthTone.ok || HealthTone.quiet => secondaryLabel(context),
    };
    return Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: color));
  }
}

/// A coloured rounded square with a glyph: the leading icon of the Sources settings rows.
class GlyphTile extends StatelessWidget {
  const GlyphTile({super.key, required this.icon, required this.color, this.size = 36});
  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(size * 0.25)),
          child: Icon(icon, size: size * 0.55, color: const Color(0xFFFFFFFF)),
        ),
      );
}

/// A row's kind badge ("STREMIO", "SERVER"), iOS `SourceKindBadge`: 10-point bold, tracked 0.4, in the secondary
/// colour on the text colour at 8% with continuous 6-point corners.
class SourceBadge extends StatelessWidget {
  const SourceBadge(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      label: context.l10n.browseBadgeSource(text.toLowerCase()),
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: ShapeDecoration(
          color: palette.onSurface.withValues(alpha: 0.08),
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(6)),
        ),
        child: Text(
          text,
          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: secondaryLabel(context)),
        ),
      ),
    );
  }
}

/// A button with an icon and a label, in the accent colour (the Add a repository rows, header buttons).
class AccentButtonRow extends StatelessWidget {
  const AccentButtonRow({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = context.palette.readableAccent(context.palette.background);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
          child: Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: Spacing.m),
              Expanded(child: Text(label, style: IosType.body.copyWith(color: color))),
            ],
          ),
        ),
      ),
    );
  }
}

/// The small spaced caps label over a group (iOS `SourcesSectionLabel`): caption semibold, secondary, with an
/// optional control at its end; 20 points in, 22 above and 8 below.
class SourcesSectionLabel extends StatelessWidget {
  const SourcesSectionLabel(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(title, style: IosType.caption.semibold.copyWith(letterSpacing: 0.7, color: secondaryLabel(context))),
              ),
            ),
            ?trailing,
          ],
        ),
      );
}

/// The pick list's tick box (iOS `SourceCheckbox`): 24 points, 7-point continuous corners, the theme colour with a
/// heavy check when on, a 2-point grey ring when off.
class SourceCheckbox extends StatelessWidget {
  const SourceCheckbox({super.key, required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ExcludeSemantics(
      child: Container(
        width: 24,
        height: 24,
        decoration: ShapeDecoration(
          color: on ? palette.primary : null,
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(7),
            side: BorderSide(color: on ? palette.primary : secondaryLabel(context).withValues(alpha: 0.5), width: 2),
          ),
        ),
        child: on ? Icon(CupertinoIcons.checkmark, size: 13, weight: 900, color: palette.onPrimary) : null,
      ),
    );
  }
}

/// A filled capsule button, 50 high, body bold (iOS `SourcesPrimaryButtonStyle`); a spinner while [busy].
class SourcesPrimaryButton extends StatelessWidget {
  const SourcesPrimaryButton({super.key, required this.label, required this.onPressed, this.busy = false});
  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onPressed,
        child: Container(
          height: 50,
          alignment: Alignment.center,
          decoration: ShapeDecoration(color: palette.primary.withValues(alpha: onPressed == null ? 0.4 : 1), shape: const StadiumBorder()),
          child: busy
              ? CupertinoActivityIndicator(color: palette.onPrimary)
              : Text(label, style: IosType.body.bold.copyWith(color: palette.onPrimary)),
        ),
      ),
    );
  }
}

/// The quiet second button, 46 high, body semibold on 8% of the label colour (iOS `SourcesSecondaryButtonStyle`).
class SourcesSecondaryButton extends StatelessWidget {
  const SourcesSecondaryButton({super.key, required this.label, required this.onPressed});
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onPressed,
        child: Container(
          height: 46,
          alignment: Alignment.center,
          decoration: ShapeDecoration(color: palette.onSurface.withValues(alpha: 0.08), shape: const StadiumBorder()),
          child: Text(label, style: IosType.body.semibold.copyWith(color: palette.onSurface)),
        ),
      ),
    );
  }
}

/// The card of the Sources pages (iOS `.sourcesCard()`): the card colour in a 16-point continuous rectangle. With
/// [children], they are stacked with [SourcesDivider]s between them unless [dividers] is false.
class SourcesCard extends StatelessWidget {
  const SourcesCard({super.key, this.child, this.children, this.padding = EdgeInsets.zero, this.dividers = true})
      : assert(child != null || children != null);
  final Widget? child;
  final List<Widget>? children;
  final EdgeInsetsGeometry padding;
  final bool dividers;

  static const radius = 16.0;

  @override
  Widget build(BuildContext context) {
    final list = children;
    final content = child ??
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < list!.length; i++) ...[
              if (dividers && i > 0) const SourcesDivider(),
              list[i],
            ],
          ],
        );
    return ClipPath(
      clipper: ShapeBorderClipper(shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius))),
      child: ColoredBox(
        color: context.palette.card(dark: context.isDark),
        child: Padding(padding: padding, child: content),
      ),
    );
  }
}

/// iOS `SourcesDivider`: a hairline from 66 points in to the card's edge.
class SourcesDivider extends StatelessWidget {
  const SourcesDivider({super.key, this.indent = 66});
  final double indent;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(left: indent),
        child: Container(height: 1 / 3, color: context.palette.separator),
      );
}

/// iOS `SettingsIcon`: a white symbol on a gradient of [color], 29 points with 24% continuous corners.
class SettingsGlyph extends StatelessWidget {
  const SettingsGlyph({super.key, required this.icon, required this.color, this.size = 29});
  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final hsl = HSLColor.fromColor(color);
    final top = hsl.withLightness((hsl.lightness + 0.06).clamp(0.0, 1.0)).toColor();
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: ShapeDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, color]),
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(size * 0.24)),
        ),
        child: Icon(icon, size: size * 0.55, color: const Color(0xFFFFFFFF)),
      ),
    );
  }
}

/// "2 updates · Kumo Anime, Sakura Subs · Update all" (iOS `SourcesUpdatesStrip`): up to three overlapping logos
/// ringed in the card colour, the count and names, and a filled Update all capsule.
class SourcesUpdatesStrip extends StatelessWidget {
  const SourcesUpdatesStrip({super.key, required this.names, required this.icons, required this.onUpdateAll});
  final List<String> names;

  /// (name, icon address) of each update, for the logos.
  final List<(String, String?)> icons;
  final VoidCallback onUpdateAll;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    final shown = icons.take(3).toList();
    return SourcesCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2),
            child: SizedBox(
              width: shown.isEmpty ? 0 : 32 + (shown.length - 1) * 24,
              height: 32,
              child: Stack(
                children: [
                  for (var i = shown.length - 1; i >= 0; i--)
                    Positioned(
                      left: i * 24.0,
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(9)),
                        child: SourceIconView(name: shown[i].$1, url: shown[i].$2, size: 28),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.l10n.browseUpdatesCount(names.length), style: IosType.subheadline.bold.copyWith(color: palette.onSurface)),
                const SizedBox(height: 1),
                Text(names.join(', '), maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: secondaryLabel(context))),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: onUpdateAll,
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder()),
              child: Text(context.l10n.browseUpdateAll, style: IosType.footnote.bold.copyWith(color: palette.onPrimary)),
            ),
          ),
        ],
      ),
    );
  }
}

/// SF Symbol `server.rack` (Material's `dns`: three stacked server units); CupertinoIcons has no server glyph.
const serverRackIcon = IconData(0xe1e5, fontFamily: 'MaterialIcons');

/// The closest glyph to SF Symbol `stethoscope` (Material's `medical_services`); CupertinoIcons has none.
const stethoscopeIcon = IconData(0xe3d8, fontFamily: 'MaterialIcons');
