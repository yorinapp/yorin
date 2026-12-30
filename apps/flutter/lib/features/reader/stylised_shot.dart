/// The stylised screenshot (iOS `StylisedShot.swift`): a capture with its label, a footer bar under the page or a
/// frosted chip in its bottom corner, previewed in a sheet with the label's layout, Save and Share, and the social
/// action in Friends builds.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/social_features.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../data/settings/settings_providers.dart';
import '../../design/theme.dart';
import '../../design/widgets/glass.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/page_sheet.dart';
import '../../design/widgets/source_image.dart';
import '../habits/recap_share.dart' show imageSharerProvider, shareFileName;
import '../settings/widgets/settings_controls.dart' show SegmentedCapsule;
import '../../l10n/l10n.dart';
import 'reader_capture.dart';
import 'reader_platform.dart';

const _white = Color(0xFFFFFFFF);

/// How the label sits on a screenshot.
enum ShotLayout {
  footer,
  chip,
  none;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        footer => l10n.readerShotLayoutFooter,
        chip => l10n.readerShotLayoutChip,
        none => l10n.readerShotLayoutNone,
      };

  static ShotLayout fromName(String name) => values.firstWhere((l) => l.name == name, orElse: () => footer);
}

/// iOS `@AppStorage("reader_shot_layout")`, one device's choice.
const shotLayoutKey = StringKey('reader_shot_layout', SettingKind.string, 'footer', synced: false);

/// The label is laid out for a 390 point width and scaled to the image (iOS `ShotRenderer`).
abstract final class ShotRenderer {
  static const maxWidth = 1440.0;
  static const designWidth = 390.0;

  /// The output's pixel width for an image [pixelWidth] wide.
  static double outputWidth(double pixelWidth) => math.min(pixelWidth, maxWidth).roundToDouble();
}

/// The accent where it reads on the dark label (contrast at least 3 against white 0.08), white otherwise.
Color shotTint(Color accent) {
  double lum(Color c) {
    double ch(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
  }

  const dark = Color.fromRGBO(20, 20, 20, 1);
  final a = lum(accent);
  final b = lum(dark);
  final ratio = (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
  return ratio >= 3 ? accent : _white;
}

/// The capture with its label, [ShotRenderer.designWidth] points wide (the page scaled to that width); captured at
/// the output width over the design width pixels per point.
class ShotView extends StatelessWidget {
  const ShotView({super.key, required this.image, required this.info, required this.layout, required this.accent, this.cover});

  final ui.Image image;
  final ShotInfo info;
  final ShotLayout layout;
  final Color accent;
  final ImageProvider? cover;

  @override
  Widget build(BuildContext context) {
    const width = ShotRenderer.designWidth;
    final height = width * image.height / image.width;
    final page = RawImage(image: image, width: width, height: height, fit: BoxFit.fill, filterQuality: FilterQuality.high);
    final tint = shotTint(accent);
    return MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.noScaling),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: DefaultTextStyle(
          style: const TextStyle(color: _white, decoration: TextDecoration.none),
          child: SizedBox(
            width: width,
            child: switch (layout) {
              ShotLayout.none => page,
              ShotLayout.footer => Column(mainAxisSize: MainAxisSize.min, children: [page, _ShotFooter(info: info, cover: cover, tint: tint)]),
              ShotLayout.chip => Stack(children: [
                  page,
                  Positioned(
                    left: 14,
                    bottom: 14,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(_ShotChip.radius),
                      child: GlassBackdrop(
                        filter: ui.ImageFilter.blur(sigmaX: 9, sigmaY: 9),
                        child: _ShotChip(info: info, cover: cover, tint: tint),
                      ),
                    ),
                  ),
                ]),
            },
          ),
        ),
      ),
    );
  }
}

class _ShotFooter extends StatelessWidget {
  const _ShotFooter({required this.info, required this.cover, required this.tint});
  final ShotInfo info;
  final ImageProvider? cover;
  final Color tint;

  @override
  Widget build(BuildContext context) => Container(
        width: ShotRenderer.designWidth,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.fromRGBO(23, 23, 23, 1), Color.fromRGBO(13, 13, 13, 1)],
          ),
        ),
        child: Row(children: [
            _ShotCover(image: cover, width: 34, tint: tint),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 2, children: [
                Text(info.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                Text(info.chapter,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: _white.withValues(alpha: 0.72))),
                Text([info.pages, info.source].where((s) => s.isNotEmpty).join(' · '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: _white.withValues(alpha: 0.5))),
              ]),
            ),
            const SizedBox(width: 8),
            Column(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
              const _BrandGlyph(size: 22),
              Text('Yorin', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: _white.withValues(alpha: 0.8))),
            ]),
          ]),
      )._withTopLine(tint);
}

extension on Widget {
  /// The footer's 1 point accent line along its top, fading out at both ends.
  Widget _withTopLine(Color tint) => Stack(children: [
        this,
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [tint.withValues(alpha: 0), tint.withValues(alpha: 0.8), tint.withValues(alpha: 0)]),
            ),
          ),
        ),
      ]);
}

class _ShotChip extends StatelessWidget {
  const _ShotChip({required this.info, required this.cover, required this.tint});
  static const radius = 14.0;
  final ShotInfo info;
  final ImageProvider? cover;
  final Color tint;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(6, 6, 9, 6),
        decoration: BoxDecoration(
          color: const Color(0xFF000000).withValues(alpha: 0.42),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: _white.withValues(alpha: 0.22), width: 0.6),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _ShotCover(image: cover, width: 24, tint: tint),
          const SizedBox(width: 9),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 210),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, spacing: 1, children: [
              Text(info.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              Text([info.chapter, info.pages].where((s) => s.isNotEmpty).join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w500, color: _white.withValues(alpha: 0.72))),
            ]),
          ),
          const SizedBox(width: 9),
          Container(width: 0.5, height: 26, color: _white.withValues(alpha: 0.2)),
          const SizedBox(width: 9),
          const _BrandGlyph(size: 18),
        ]),
      );
}

class _ShotCover extends StatelessWidget {
  const _ShotCover({required this.image, required this.width, required this.tint});
  final ImageProvider? image;
  final double width;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(width / 7);
    final placeholder = ColoredBox(
      color: tint.withValues(alpha: 0.6),
      child: Center(child: Icon(CupertinoIcons.book_fill, size: width / 2.6, color: _white)),
    );
    return Container(
      width: width,
      height: width * 1.5,
      foregroundDecoration: BoxDecoration(borderRadius: radius, border: Border.all(color: _white.withValues(alpha: 0.15), width: 0.5)),
      child: ClipRRect(
        borderRadius: radius,
        child: image == null
            ? placeholder
            : Image(image: image!, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder, gaplessPlayback: true),
      ),
    );
  }
}

class _BrandGlyph extends StatelessWidget {
  const _BrandGlyph({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => ClipRSuperellipse(
        borderRadius: BorderRadius.circular(size * 0.3),
        child: Image(image: const AssetImage('assets/icons/IconPreviewYorin.png'), width: size, height: size, fit: BoxFit.cover),
      );
}

/// Opens the stylised screenshot's sheet for [image] (iOS `StylisedShotSheet` at the large detent).
Future<void> showStylisedShotSheet(
  BuildContext context, {
  required ui.Image image,
  required Uint8List png,
  required ShotInfo info,
  ShotSeries? series,
}) =>
    showPageSheet<void>(context, (_) => StylisedShotSheet(image: image, png: png, info: info, series: series));

/// The stylised screenshot's preview: the shot with its label (opening on the bottom, where the label is), the
/// label's layout, then Save and Share; Done, and the social action in Friends builds.
class StylisedShotSheet extends ConsumerStatefulWidget {
  const StylisedShotSheet({super.key, required this.image, required this.png, required this.info, this.series});
  final ui.Image image;
  final Uint8List png;
  final ShotInfo info;
  final ShotSeries? series;

  @override
  ConsumerState<StylisedShotSheet> createState() => _StylisedShotSheetState();
}

class _StylisedShotSheetState extends ConsumerState<StylisedShotSheet> {
  final _shot = GlobalKey();
  late ShotLayout _layout = ShotLayout.fromName(ref.read(settingsStoreProvider).value?.get(shotLayoutKey) ?? 'footer');
  late final ImageProvider? _cover = switch (widget.info.coverUrl) {
    final url? when url.isNotEmpty => sourceImageProvider(url, headers: widget.info.headers, cacheWidth: 200),
    _ => null,
  };
  bool _busy = false;
  String? _notice;
  bool _noticeFailed = false;
  Timer? _noticeTimer;

  @override
  void dispose() {
    _noticeTimer?.cancel();
    super.dispose();
  }

  void _setLayout(ShotLayout layout) {
    setState(() => _layout = layout);
    unawaited(ref.read(settingsStoreProvider).value?.set(shotLayoutKey, layout.name));
  }

  void _show(String text, {required bool failed}) {
    _noticeTimer?.cancel();
    setState(() {
      _notice = text;
      _noticeFailed = failed;
    });
    _noticeTimer = Timer(const Duration(seconds: 2), () => mounted ? setState(() => _notice = null) : null);
  }

  /// The labelled shot as PNG bytes, at most [ShotRenderer.maxWidth] pixels wide.
  Future<Uint8List?> _render() async {
    if (_layout == ShotLayout.none && widget.image.width <= ShotRenderer.maxWidth) return widget.png;
    final boundary = _shot.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final ratio = ShotRenderer.outputWidth(widget.image.width.toDouble()) / ShotRenderer.designWidth;
    final image = await boundary.toImage(pixelRatio: ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  }

  Future<void> _run(Future<void> Function(Uint8List png) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final png = await _render();
      if (png != null) await action(png);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() => _run((png) async {
        final error = await ref.read(readerPlatformProvider).savePage(png);
        if (!mounted) return;
        final message = switch (error) {
          null => context.l10n.readerToastSavedToPhotos,
          ReaderPlatform.saveUnavailable => context.l10n.readerToastSaveFailed,
          _ => error,
        };
        _show(message, failed: error != null);
      });

  Future<void> _share() => _run((png) => ref
      .read(imageSharerProvider)
      .share(png, name: shareFileName('${widget.info.title} ${widget.info.pages}'.trim())));

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final social = ref.watch(socialFeaturesProvider);
    final action = widget.series == null ? null : social?.captureAction;
    Widget button(String title, IconData icon, VoidCallback onTap, {required bool prominent}) => Expanded(
          child: Opacity(
            opacity: _busy ? 0.45 : 1,
            child: CupertinoButton(
              padding: const EdgeInsets.symmetric(vertical: 14),
              color: prominent ? palette.primary : palette.primary.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(100),
              onPressed: _busy ? null : onTap,
              child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
                Icon(icon, size: 18, color: prominent ? palette.onPrimary : palette.primary),
                Text(title, style: IosType.body.semibold.copyWith(color: prominent ? palette.onPrimary : palette.primary)),
              ]),
            ),
          ),
        );
    return ColoredBox(
      color: palette.background,
      child: SafeArea(
        top: false,
        child: Stack(children: [
          Column(spacing: 14, children: [
            SizedBox(
              height: 70,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: Row(children: [
                  SizedBox(
                    width: 96,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _BarButton(label: context.l10n.commonDone, onTap: () => Navigator.of(context).pop()),
                    ),
                  ),
                  Expanded(
                    child: Text(context.l10n.readerShotTitle, textAlign: TextAlign.center, style: IosType.headline.copyWith(color: palette.onSurface)),
                  ),
                  SizedBox(
                    width: 96,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: action == null
                          ? null
                          : _BarButton(
                              icon: action.icon,
                              label: action.title,
                              onTap: () => social!.openCaptureSheet(context, image: widget.png, series: widget.series!),
                            ),
                    ),
                  ),
                ]),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                // Opens on the bottom, where the label is.
                reverse: true,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: const [BoxShadow(color: Color(0x4D000000), blurRadius: 24, offset: Offset(0, 6))],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: FittedBox(
                      fit: BoxFit.fitWidth,
                      child: RepaintBoundary(
                        key: _shot,
                        child: ShotView(image: widget.image, info: widget.info, layout: _layout, accent: palette.primary, cover: _cover),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: SegmentedCapsule<ShotLayout>(
                value: _layout,
                options: [for (final l in ShotLayout.values) (l, l.label(context.l10n))],
                onChanged: _setLayout,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(spacing: 12, children: [
                button(context.l10n.commonSave, CupertinoIcons.arrow_down_to_line, _save, prominent: false),
                button(context.l10n.readerShare, CupertinoIcons.share, _share, prominent: true),
              ]),
            ),
          ]),
          if (_notice case final notice?)
            Positioned(
              top: 78,
              left: 0,
              right: 0,
              child: Center(child: ExportNoticePill(text: notice, failed: _noticeFailed)),
            ),
        ]),
      ),
    );
  }
}

/// iOS `exportNotice`: a black capsule at the top for a moment, with a tick or a warning.
class ExportNoticePill extends StatelessWidget {
  const ExportNoticePill({super.key, required this.text, required this.failed});
  final String text;
  final bool failed;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: ShapeDecoration(color: const Color(0xFF000000).withValues(alpha: 0.78), shape: const StadiumBorder()),
        child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
          Icon(failed ? CupertinoIcons.exclamationmark_triangle_fill : CupertinoIcons.checkmark_circle_fill, size: 15, color: _white),
          Flexible(child: Text(text, style: IosType.footnote.semibold.copyWith(color: _white))),
        ]),
      );
}

/// A sheet toolbar button: a glass capsule with a label or an icon.
class _BarButton extends StatelessWidget {
  const _BarButton({required this.label, required this.onTap, this.icon});
  final String label;
  final IconData? icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: 44,
          width: icon == null ? null : 44,
          child: LiquidGlass(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: icon == null ? 16 : 0),
              child: Center(
                widthFactor: icon == null ? 1 : null,
                child: icon == null
                    ? Text(label, style: IosType.body.copyWith(color: palette.onSurface))
                    : Icon(icon, size: 19, color: palette.onSurface),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
