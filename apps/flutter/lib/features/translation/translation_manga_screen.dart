/// Settings › Translation › Manga & comics (board tr2-i-manga-settings): a live preview lettered by the real
/// renderer, the lettering font, size, capitals and colours, then how pages are read.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/translation/manga_render.dart';
import '../../data/translation/manga_translation.dart';
import '../../data/translation/translation_settings.dart';
import '../../design/theme.dart';
import '../../domain/translation/layout.dart';
import '../../l10n/l10n.dart';
import '../browse/browse_prefs.dart';
import '../settings/settings_providers.dart';
import '../settings/widgets/settings_controls.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';
import 'translation_settings_screen.dart' show translationSwitch;

/// The lettering style the settings describe.
MangaStyle mangaStyleOf(WidgetRef ref) => MangaStyle(
  font: ref.watch(stringSettingProvider(TranslationKeys.mangaFont)),
  textCase: ref.watch(stringSettingProvider(TranslationKeys.mangaTextCase)),
  size: ref.watch(intSettingProvider(TranslationKeys.mangaSize)),
  colors: ref.watch(stringSettingProvider(TranslationKeys.mangaColors)),
);

/// The name of a lettering font id ("Comic").
String mangaFontName(L10n l10n, String id) => switch (id) {
  '' => l10n.translationFontComic,
  'clean' => l10n.translationFontClean,
  'narrow' => l10n.translationFontNarrow,
  'serif' => l10n.translationFontSerif,
  _ => id,
};

String mangaSizeName(L10n l10n, int size) => switch (size) {
  14 => l10n.translationSizeSmall,
  18 => l10n.translationSizeMedium,
  24 => l10n.translationSizeLarge,
  _ => l10n.translationLikeOriginal,
};

class TranslationMangaScreen extends ConsumerWidget {
  const TranslationMangaScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final style = mangaStyleOf(ref);
    final ocr = ref.watch(stringSettingProvider(TranslationKeys.mangaOcr));
    final confidence = ref.watch(doubleSettingProvider(TranslationKeys.mangaMinConfidence));
    final ahead = ref.watch(intSettingProvider(TranslationKeys.mangaAhead));
    return SettingsPage(
      title: l10n.translationMangaRow,
      largeTitle: true,
      firstGap: 12,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: MangaLetteringPreview(style: style, text: l10n.translationPreviewSample),
        ),
        SettingsGroup(
          header: l10n.translationLettering,
          hasLeading: false,
          children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  for (final id in mangaFontIds)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: _FontTile(
                          id: id,
                          name: mangaFontName(l10n, id),
                          selected: style.font == id,
                          onTap: () => ref.read(stringSettingProvider(TranslationKeys.mangaFont).notifier).set(id),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        SettingsGroup(
          hasLeading: false,
          children: [
            SettingsPickerRow<int>(
              title: l10n.translationSize,
              value: style.size,
              options: [for (final s in const [0, 14, 18, 24]) (s, mangaSizeName(l10n, s))],
              onChanged: (v) => ref.read(intSettingProvider(TranslationKeys.mangaSize).notifier).set(v),
            ),
            SettingsPickerRow<String>(
              title: l10n.translationCapitals,
              value: style.textCase,
              options: [
                ('auto', l10n.translationLikeOriginal),
                ('upper', l10n.translationCapitalsAlways),
                ('normal', l10n.translationCapitalsNever),
              ],
              onChanged: (v) => ref.read(stringSettingProvider(TranslationKeys.mangaTextCase).notifier).set(v),
            ),
            SettingsPickerRow<String>(
              title: l10n.translationColours,
              subtitle: style.colors == 'plain' ? l10n.translationColoursPlainHint : l10n.translationColoursPageHint,
              value: style.colors,
              options: [('page', l10n.translationColoursPage), ('plain', l10n.translationColoursPlain)],
              onChanged: (v) => ref.read(stringSettingProvider(TranslationKeys.mangaColors).notifier).set(v),
            ),
          ],
        ),
        SettingsGroup(
          header: l10n.translationReading,
          hasLeading: false,
          children: [
            SettingsRow(
              title: l10n.translationAccuracy,
              trailing: SizedBox(
                width: 150,
                child: SegmentedCapsule<String>(
                  value: ocr,
                  options: [('accurate', l10n.translationAccuracyBest), ('fast', l10n.translationAccuracyFaster)],
                  onChanged: (v) => ref.read(stringSettingProvider(TranslationKeys.mangaOcr).notifier).set(v),
                ),
              ),
            ),
            SettingsSwitchRow(
              title: l10n.translationSkipUnsure,
              subtitle: l10n.translationSkipUnsureHint,
              value: confidence > 0,
              onChanged: (v) =>
                  ref.read(doubleSettingProvider(TranslationKeys.mangaMinConfidence).notifier).set(v ? translationMangaMinConfidence : 0),
            ),
            translationSwitch(ref, l10n.translationBlurPages, TranslationKeys.mangaBlur),
            SettingsStepperRow(
              title: l10n.translationMangaAheadCount(ahead),
              value: ahead,
              min: 0,
              max: 5,
              onChanged: (v) => ref.read(intSettingProvider(TranslationKeys.mangaAhead).notifier).set(v),
            ),
            translationSwitch(ref, l10n.translationMangaShowOriginal, TranslationKeys.mangaShowOriginal),
          ],
        ),
      ],
    );
  }
}

class _FontTile extends StatelessWidget {
  const _FontTile({required this.id, required this.name, required this.selected, required this.onTap});

  final String id;
  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final accent = CupertinoTheme.of(context).primaryColor;
    final fill = CupertinoColors.tertiarySystemFill.resolveFrom(context);
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 68,
          decoration: BoxDecoration(
            color: selected ? accent.withValues(alpha: 0.18) : fill,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? accent : fill, width: 2),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'Aa',
                style: TextStyle(
                  fontFamily: mangaFontFamily(id),
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: palette.onSurface,
                  fontVariations: id == 'serif' ? const [ui.FontVariation('wght', 700)] : null,
                ),
              ),
              const SizedBox(height: 2),
              Text(name, style: TextStyle(fontSize: 12, color: settingsSecondaryLabel(context))),
            ],
          ),
        ),
      ),
    );
  }
}

/// A sample balloon, and the same balloon lettered with [style] by the real renderer, as the reader would show it.
class MangaLetteringPreview extends StatefulWidget {
  const MangaLetteringPreview({super.key, required this.style, required this.text, this.compact = false});

  final MangaStyle style;

  /// The translation lettered into the sample.
  final String text;

  /// Only the lettered balloon, small (the Translate sheet's Lettering row).
  final bool compact;

  @override
  State<MangaLetteringPreview> createState() => _MangaLetteringPreviewState();
}

/// The sample: a page with one white balloon of Japanese text, its recognised lines, the part of the page around the
/// balloon (what the preview shows) and that part as a picture. Made once.
typedef _Sample = ({Uint8List page, List<TranslationOcrLine> lines, ui.Rect crop, Uint8List original});

Future<_Sample>? _sample;

Future<_Sample> _makeSample() async {
  // A balloon at a real size on a real-size page (1200 px wide): the lettering's size follows the page and the
  // original text, so a page that is all balloon would letter far smaller than a real page does. The preview shows
  // only the part around the balloon.
  const w = 1200.0, h = 880.0, k = 1.6;
  const crop = ui.Rect.fromLTWH((w - 300 * k) / 2, (h - 220 * k) / 2, 300 * k, 220 * k);
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  c.drawRect(
    const ui.Rect.fromLTWH(0, 0, w, h),
    ui.Paint()..shader = ui.Gradient.linear(crop.topLeft, crop.bottomRight, const [ui.Color(0xFFEDE4D3), ui.Color(0xFFC9BCA6)]),
  );
  final balloon = ui.Rect.fromLTWH(crop.left + 18 * k, crop.top + 22 * k, 264 * k, 176 * k);
  c.drawOval(balloon, ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  c.drawOval(
    balloon,
    ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 3 * k
      ..color = const ui.Color(0xFF1A1A1A),
  );
  const size = 26.0 * k;
  final painter = TextPainter(
    text: const TextSpan(
      text: '今日は\nいい天気\nですね',
      style: TextStyle(fontSize: size, color: ui.Color(0xFF111111), height: 1.25),
    ),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
  )..layout(minWidth: 200 * k, maxWidth: 200 * k);
  final at = ui.Offset(balloon.center.dx - 100 * k, balloon.center.dy - painter.height / 2);
  painter.paint(c, at);
  final lines = <TranslationOcrLine>[];
  final parts = ['今日は', 'いい天気', 'ですね'];
  final metrics = painter.computeLineMetrics();
  for (var i = 0; i < metrics.length && i < parts.length; i++) {
    final m = metrics[i];
    final top = at.dy + m.baseline - size * 0.88;
    lines.add(TranslationOcrLine((at.dx + m.left) / w, top / h, m.width / w, size / h, parts[i], 0.95));
  }
  painter.dispose();
  final image = await rec.endRecording().toImage(w.toInt(), h.toInt());
  final png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  image.dispose();
  return (page: png, lines: lines, crop: crop, original: await _cropPng(png, crop));
}

/// The [crop] part of a PNG, as a PNG.
Future<Uint8List> _cropPng(Uint8List png, ui.Rect crop) async {
  final codec = await ui.instantiateImageCodec(png);
  final frame = await codec.getNextFrame();
  codec.dispose();
  final rec = ui.PictureRecorder();
  ui.Canvas(rec).drawImageRect(frame.image, crop, ui.Rect.fromLTWH(0, 0, crop.width, crop.height), ui.Paint());
  frame.image.dispose();
  final picture = rec.endRecording();
  final out = await picture.toImage(crop.width.round(), crop.height.round());
  picture.dispose();
  final bytes = (await out.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  out.dispose();
  return bytes;
}

class _MangaLetteringPreviewState extends State<MangaLetteringPreview> {
  Uint8List? _original;
  Uint8List? _lettered;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _render();
  }

  @override
  void didUpdateWidget(MangaLetteringPreview old) {
    super.didUpdateWidget(old);
    if (old.style.signature != widget.style.signature || old.text != widget.text) _render();
  }

  Future<void> _render() async {
    final run = ++_run;
    final sample = await (_sample ??= _makeSample());
    const renderer = FlutterMangaRenderer();
    final layout = await renderer.layout(sample.page, lines: sample.lines, mode: TranslationReadingMode.manga, minConfidence: 0);
    final png = await renderer.render(
      sample.page,
      balloons: layout.balloons,
      texts: [for (final _ in layout.balloons) widget.text],
      lines: layout.lines,
      target: 'en',
      mode: TranslationReadingMode.manga,
      style: widget.style,
      skipEffects: false,
    );
    final lettered = await _cropPng(png, sample.crop);
    if (!mounted || run != _run) return;
    setState(() {
      _original = sample.original;
      _lettered = lettered;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Widget picture(Uint8List? bytes) => AspectRatio(
      aspectRatio: 300 / 220,
      child: bytes == null ? const SizedBox.shrink() : Image.memory(bytes, gaplessPlayback: true, fit: BoxFit.cover),
    );
    if (widget.compact) {
      return ClipRRect(borderRadius: BorderRadius.circular(8), child: SizedBox(width: 64, child: picture(_lettered)));
    }
    final label = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: settingsSecondaryLabel(context));
    return Semantics(
      label: '${l10n.translationPreviewOriginal} → ${widget.text}',
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: settingsCardColor(context), borderRadius: BorderRadius.circular(20)),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(12), child: picture(_original))),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(CupertinoIcons.chevron_right_circle_fill, size: 22, color: settingsSecondaryLabel(context)),
                ),
                Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(12), child: picture(_lettered))),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: Text(l10n.translationPreviewOriginal, style: label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center)),
                // Under the arrow between the two pictures.
                const SizedBox(width: 34),
                Expanded(child: Text(l10n.translationPreviewLettered, style: label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
