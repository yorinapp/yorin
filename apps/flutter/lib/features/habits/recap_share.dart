/// A recap or the year as a picture to share (iOS `RecapShareCard`, `YearShareCard`): a 360 x 450 point canvas
/// rendered at 3x (a 1080 x 1350 post). Sharing goes through [ImageSharer]; wire it to `share_plus`.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/widgets/source_image.dart';
import '../../l10n/l10n.dart';
import 'habit_dates.dart';
import 'habit_widgets.dart';
import 'recap_models.dart';
import 'year_review.dart';

/// Shares a PNG (wiring: `share_plus`, `SharePlus.instance.share(ShareParams(files: [XFile.fromData(png,
/// mimeType: 'image/png', name: '$name.png')]))`). [text] goes with the image, as iOS `ImageExport.share(_:name:text:)`
/// passes it (the share card's title and link).
abstract interface class ImageSharer {
  Future<void> share(Uint8List png, {required String name, String? text});
}

class _NoSharer implements ImageSharer {
  const _NoSharer();

  @override
  Future<void> share(Uint8List png, {required String name, String? text}) async {}
}

/// Override with the platform implementation.
final imageSharerProvider = Provider<ImageSharer>((ref) => const _NoSharer());

const shareCanvas = Size(360, 450);
const shareScale = 3.0;
const shareCoverCount = 5;

/// A file-name-safe version of [name].
String shareFileName(String name) => name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-');

IconData headlineIcon(String icon) => switch (icon) {
      'trophy' => CupertinoIcons.rosette,
      'trend' => CupertinoIcons.graph_square_fill,
      'night' => CupertinoIcons.moon_stars_fill,
      'sunrise' => CupertinoIcons.sunrise_fill,
      'hooked' => CupertinoIcons.heart_fill,
      'flame' => CupertinoIcons.flame_fill,
      'seal' => CupertinoIcons.checkmark_seal_fill,
      'explorer' => CupertinoIcons.compass_fill,
      'weekend' => CupertinoIcons.house_fill,
      'up' => CupertinoIcons.arrow_up_right,
      'leaf' => CupertinoIcons.leaf_arrow_circlepath,
      _ => CupertinoIcons.book_fill,
    };

/// The gradient behind both cards.
BoxDecoration shareBackground(Color accent) {
  final dark = Color.lerp(accent, const Color(0xFF000000), 0.6)!;
  return BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [accent, dark]));
}

const _white = Color(0xFFFFFFFF);

Widget _shareNumber(String value, String unit, {double? change}) => Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: _white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, maxLines: 1, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: _white, fontFeatures: [FontFeature.tabularFigures()])),
          ),
          Row(
            children: [
              Text(unit, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: _white.withValues(alpha: 0.8))),
              if (change != null) ...[
                const SizedBox(width: 4),
                Text(changeText(change), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: _white.withValues(alpha: 0.9))),
              ],
            ],
          ),
        ],
      ),
    );

/// A cover on the card, a tinted block while it has none.
Widget shareCover(ImageProvider? image, double width) => ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: AspectRatio(
        aspectRatio: 2 / 3,
        child: image == null
            ? ColoredBox(color: _white.withValues(alpha: 0.22))
            : Image(image: image, fit: BoxFit.cover),
      ),
    );

class RecapShareCard extends StatelessWidget {
  const RecapShareCard({super.key, required this.recap, required this.covers, required this.accent});

  final Recap recap;

  /// Loaded covers by manga id.
  final Map<int, ImageProvider> covers;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final headline = recap.headlines.isEmpty ? null : recap.headlines.first;
    final isWeek = recap.period.kind == RecapKind.week;
    return SizedBox(
      width: shareCanvas.width,
      height: shareCanvas.height,
      child: DecoratedBox(
        decoration: shareBackground(accent),
        child: DefaultTextStyle(
          style: const TextStyle(color: _white, decoration: TextDecoration.none),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 14,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(isWeek ? context.l10n.habitsMyWeekInManga : context.l10n.habitsMyMonthInManga,
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.3, color: _white.withValues(alpha: 0.8))),
                          Text(recap.period.title(), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                    const Icon(CupertinoIcons.book_fill, size: 22, color: _white),
                  ],
                ),
                if (headline != null)
                  Row(
                    children: [
                      Icon(headlineIcon(headline.icon), size: 19, color: _white),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(headline.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(child: _shareNumber('${recap.totals.chapters}', context.l10n.habitsUnitChapters(recap.totals.chapters), change: recap.badge(recap.chaptersChange))),
                    Expanded(child: _shareNumber(durationText(recap.totals.time), context.l10n.habitsUnitRead, change: recap.badge(recap.timeChange))),
                    Expanded(child: _shareNumber('${recap.totals.series}', context.l10n.habitsUnitSeries(recap.totals.series), change: recap.badge(recap.seriesChange))),
                  ],
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 8,
                  children: [
                    for (var i = 0; i < recap.topSeries.take(shareCoverCount).length; i++)
                      Column(
                        spacing: 4,
                        children: [
                          SizedBox(width: i == 0 ? 64 : 52, child: shareCover(covers[recap.topSeries[i].mangaId], i == 0 ? 64 : 52)),
                          Text(context.l10n.habitsChaptersShort(recap.topSeries[i].chapters), style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: _white.withValues(alpha: 0.8))),
                        ],
                      ),
                  ],
                ),
                const Spacer(),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 12,
                  children: [
                    Expanded(child: DayBars(chapters: [for (final d in recap.days) d.chapters], tint: _white.withValues(alpha: 0.9), height: 38)),
                    if (recap.genres.isNotEmpty)
                      SizedBox(
                        width: 110,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          spacing: 3,
                          children: [
                            for (final g in recap.genres.take(3))
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                                decoration: ShapeDecoration(color: _white.withValues(alpha: 0.16), shape: const StadiumBorder()),
                                child: Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The year in review as a picture, on the recap share card's canvas and gradient. [compact] fits the page's width
/// without the cover strip.
class YearShareCard extends StatelessWidget {
  const YearShareCard({super.key, required this.review, required this.covers, required this.accent, this.compact = false});

  final YearReview review;
  final Map<int, ImageProvider> covers;
  final Color accent;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final busiest = review.busiestDay;
    final body = DefaultTextStyle(
      style: const TextStyle(color: _white, decoration: TextDecoration.none),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
          spacing: 14,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.l10n.habitsMyYearInManga, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.3, color: _white.withValues(alpha: 0.8))),
                      Text('${review.year}', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
                const Icon(CupertinoIcons.book_fill, size: 22, color: _white),
              ],
            ),
            Row(spacing: 8, children: [
              Expanded(child: _shareNumber('${review.chapters}', context.l10n.habitsUnitChapters(review.chapters))),
              Expanded(child: _shareNumber(durationText(review.time), context.l10n.habitsUnitRead)),
            ]),
            Row(spacing: 8, children: [
              Expanded(child: _shareNumber('${review.longestStreak}', context.l10n.habitsUnitDayStreak(review.longestStreak))),
              Expanded(child: _shareNumber('${review.seriesCount}', context.l10n.habitsUnitSeries(review.seriesCount))),
            ]),
            if (busiest != null)
              Row(
                children: [
                  const Icon(CupertinoIcons.flame_fill, size: 13, color: _white),
                  const SizedBox(width: 6),
                  Text(context.l10n.habitsBusiestDayLine(HabitDates.monthDay(busiest.date), busiest.chapters), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ],
              ),
            if (!compact) ...[
              const Spacer(),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 8,
                children: [
                  for (var i = 0; i < review.topSeries.length; i++)
                    Column(
                      spacing: 4,
                      children: [
                        SizedBox(width: i == 0 ? 64 : 52, child: shareCover(covers[review.topSeries[i].mangaId], i == 0 ? 64 : 52)),
                        Text(context.l10n.habitsChaptersShort(review.topSeries[i].chapters), style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: _white.withValues(alpha: 0.8))),
                      ],
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
    final decorated = DecoratedBox(decoration: shareBackground(accent), child: body);
    if (compact) return SizedBox(width: double.infinity, child: decorated);
    return SizedBox(width: shareCanvas.width, height: shareCanvas.height, child: decorated);
  }
}

/// Renders [card] off screen and shares it, with [text] beside the image when given (see [renderCardImage]).
Future<void> shareCardImage({
  required BuildContext context,
  required WidgetRef ref,
  required Widget card,
  required List<ImageProvider> images,
  required String name,
  String? text,
}) async {
  final png = await renderCardImage(context: context, card: card, images: images);
  if (png == null) return;
  await ref.read(imageSharerProvider).share(png, name: shareFileName(name), text: text);
}

/// Renders [card] off screen to PNG bytes. The card is mounted for a moment in an overlay at a far-off position, its
/// covers decoded first, then captured at [shareScale]. Null when it could not be drawn.
Future<Uint8List?> renderCardImage({
  required BuildContext context,
  required Widget card,
  required List<ImageProvider> images,
}) async {
  final overlay = Overlay.of(context, rootOverlay: true);
  final key = GlobalKey();
  for (final image in images) {
    try {
      await precacheImage(image, context);
    } catch (_) {}
  }
  if (!context.mounted) return null;
  final entry = OverlayEntry(
    builder: (_) => Positioned(
      left: -shareCanvas.width * 3,
      top: 0,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: RepaintBoundary(key: key, child: card),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  try {
    // Two frames: layout, then paint with the decoded covers.
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    final boundary = key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: shareScale);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  } finally {
    entry.remove();
  }
}

/// A cover as an image provider for the card, or null without a cover.
ImageProvider? shareCoverProvider(String? url, Map<String, String> headers) =>
    url == null || url.isEmpty ? null : sourceImageProvider(url, headers: headers, cacheWidth: 200);
