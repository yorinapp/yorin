/// "Share as image" (iOS `ShareCardSheet`, `ShareCardContent`, `ShareCardViews`, `ChipFlow`): the manga's card in
/// three looks, swiped through in a preview, in post (4:5) or story (9:16) shape, drawn on a 360 point wide canvas
/// and rendered at 3x (1080 pixels wide), then shared.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/records.dart';
import '../../data/db/repositories/track_repository.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../data/settings/settings_providers.dart';
import '../../data/tracking/tracker_id.dart';
import '../../data/tracking/tracking_manager.dart';
import '../../design/haptics.dart';
import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/source_image.dart';
import '../../domain/manga.dart';
import '../browse/source_sections.dart' show languageName;
import '../habits/recap_share.dart' show renderCardImage, shareCardImage;
import '../reader/reader_platform.dart' show ReaderPlatform, readerPlatformProvider;
import '../reader/stylised_shot.dart' show ExportNoticePill;
import '../../l10n/l10n.dart';
import 'details_database.dart';
import 'manga_header.dart' show statusIcon, statusTitle;

// Content -------------------------------------------------------------------------------------------------------------

/// The first tracker score, as the tracker shows it ("8", "85", "★★★★").
class ShareCardScore {
  const ShareCardScore(this.tracker, this.value);
  final String tracker;
  final String value;
}

/// What a share card shows about a manga, gathered from the details page (iOS `ShareCardContent`).
class ShareCardContent {
  ShareCardContent({
    required SourceManga manga,
    required List<ChapterRecord> chapters,
    required this.sourceName,
    String? language,
    this.score,
    this.cover,
    this.url,
  })  : title = manga.title,
        author = [manga.author, manga.artist].map((s) => s?.trim()).firstWhere((s) => s != null && s.isNotEmpty, orElse: () => null),
        status = manga.status,
        chapterCount = chapters.length,
        latestChapter = latest(chapters)?.name,
        genres = cleanGenres(manga.genres),
        // "Other" (the local source) says nothing on a card.
        language = language == null || language.isEmpty || language == 'other' ? null : languageName(language),
        description = _nonEmpty(manga.description == null ? null : cleaned(manga.description!));

  final String title;
  final String? author;
  final MangaStatus status;
  final int chapterCount;
  final String? latestChapter;
  final List<String> genres;
  final String sourceName;
  final String? language;
  final String? description;
  final ShareCardScore? score;
  final ImageProvider? cover;
  final Uri? url;

  static String? _nonEmpty(String? s) => s == null || s.isEmpty ? null : s;

  /// The text that goes with the image: the title and its link.
  String get linkText => [title, if (url != null) url.toString()].join('\n');

  /// The newest chapter in the source's order (source order 0 is the newest).
  static ChapterRecord? latest(List<ChapterRecord> chapters) =>
      chapters.isEmpty ? null : chapters.reduce((a, b) => b.sourceOrder < a.sourceOrder ? b : a);

  /// Genres trimmed, without empty entries or repeats (case-insensitive), in their order.
  static List<String> cleanGenres(List<String> genres) {
    final seen = <String>{};
    return [
      for (final g in genres.map((g) => g.trim()))
        if (g.isNotEmpty && seen.add(g.toLowerCase())) g,
    ];
  }

  /// Whitespace and blank lines collapsed, so a description sits as one paragraph.
  static String cleaned(String text) => text.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).join(' ');

  /// At most [limit] characters, cut at a word with an ellipsis.
  static String excerpt(String text, int limit) {
    final t = cleaned(text);
    if (t.length <= limit) return t;
    final cut = t.substring(0, limit);
    final space = cut.lastIndexOf(' ');
    final word = space < 0 ? cut : cut.substring(0, space);
    return '${word.replaceAll(RegExp(r'^[\s\p{P}]+|[\s\p{P}]+$', unicode: true), '')}…';
  }
}

/// The card's look.
enum ShareCardStyle {
  poster,
  minimal,
  glass;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        poster => l10n.detailsShareStylePoster,
        minimal => l10n.detailsShareStyleMinimal,
        glass => l10n.detailsShareStyleGlass,
      };
}

/// The card's shape: a feed post (4:5) or a story (9:16), both 1080 pixels wide.
enum ShareCardFormat {
  post(Size(360, 450), 5, 150),
  story(Size(360, 640), 8, 280);

  const ShareCardFormat(this.canvas, this.maxGenres, this.descriptionLimit);

  /// The title shown in the format picker.
  String label(L10n l10n) => switch (this) {
        post => l10n.detailsShareFormatPost,
        story => l10n.detailsShareFormatStory,
      };

  /// Laid out on a 360 point wide canvas, rendered at 3x.
  final Size canvas;

  /// How many genre chips fit.
  final int maxGenres;

  /// How long a description fits.
  final int descriptionLimit;
}

abstract final class ShareCardKeys {
  static const style = StringKey('share_card_style', SettingKind.string, 'poster', synced: false);
  static const format = StringKey('share_card_format', SettingKind.string, 'post', synced: false);
  static const description = BoolKey('share_card_description', SettingKind.bool, true, synced: false);
  static const score = BoolKey('share_card_score', SettingKind.bool, true, synced: false);
}

// Card ----------------------------------------------------------------------------------------------------------------

const _white = Color(0xFFFFFFFF);
const _black = Color(0xFF000000);
const _brandName = 'Yorin';
const _logo = AssetImage('assets/icons/IconPreviewYorin.png');
const _serif = 'Newsreader';

/// A manga's share card in one of three looks, all keyed to the theme's accent colour (iOS `ShareCardView`).
class ShareCardView extends StatelessWidget {
  const ShareCardView({
    super.key,
    required this.content,
    required this.style,
    required this.format,
    required this.accent,
    this.showDescription = true,
    this.showScore = true,
  });

  final ShareCardContent content;
  final ShareCardStyle style;
  final ShareCardFormat format;
  final Color accent;
  final bool showDescription;
  final bool showScore;

  bool get isStory => format == ShareCardFormat.story;

  String? get description {
    final text = content.description;
    return !showDescription || text == null ? null : ShareCardContent.excerpt(text, format.descriptionLimit);
  }

  ShareCardScore? get score => showScore ? content.score : null;

  List<String> get genres => content.genres.take(format.maxGenres).toList();

  /// "MangaDex · English".
  String get sourceLine => [content.sourceName, ?content.language].where((s) => s.isNotEmpty).join(' · ');

  String chaptersText(L10n l10n) => l10n.detailsShareChapters(content.chapterCount);

  /// The accent when it reads on dark backgrounds, else white.
  Color get accentOnDark => contrastRatio(accent, const Color(0xFF141414)) >= 3 ? accent : _white;

  /// The accent when it reads on the light paper, else near black.
  Color get accentOnLight => contrastRatio(accent, const Color(0xFFF5F5F5)) >= 3 ? accent : const Color(0xFF1F1F1F);

  @override
  Widget build(BuildContext context) {
    final card = switch (style) {
      ShareCardStyle.poster => _PosterCard(this),
      ShareCardStyle.minimal => _MinimalCard(this),
      ShareCardStyle.glass => _GlassCard(this),
    };
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
      child: DefaultTextStyle(
        style: TextStyle(
          fontFamily: CupertinoTheme.of(context).textTheme.textStyle.fontFamily,
          color: style == ShareCardStyle.minimal ? const Color(0xFF1A1A1A) : _white,
          decoration: TextDecoration.none,
          fontSize: 12,
        ),
        child: SizedBox.fromSize(size: format.canvas, child: ClipRect(child: card)),
      ),
    );
  }
}

class _PosterCard extends StatelessWidget {
  const _PosterCard(this.card);
  final ShareCardView card;

  @override
  Widget build(BuildContext context) {
    final content = card.content;
    final tint = card.accentOnDark;
    final story = card.isStory;
    return Stack(
      fit: StackFit.expand,
      children: [
        _CardBackdrop(image: content.cover, size: card.format.canvas, blur: 30, fallback: tint),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_black.withValues(alpha: 0.2), _black.withValues(alpha: 0.45), _black.withValues(alpha: 0.92)],
              stops: const [0, 0.4, 0.82],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment.topCenter,
              radius: 260 / card.format.canvas.shortestSide,
              colors: [tint.withValues(alpha: 0.35), tint.withValues(alpha: 0)],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
          child: Column(
            children: [
              Row(children: [
                _BrandMark(size: 18),
                const Spacer(),
                _CardPill(text: statusTitle(content.status, l10n: context.l10n), icon: statusIcon(content.status), tint: _white),
              ]),
              const Spacer(),
              const SizedBox(height: 10),
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [BoxShadow(color: _black.withValues(alpha: 0.55), blurRadius: 22, offset: const Offset(0, 12))],
                ),
                child: _CardCoverArt(image: content.cover, width: story ? 164 : 112, radius: 10, tint: tint),
              ),
              SizedBox(height: story ? 26 : 16),
              Text(
                content.title,
                textAlign: TextAlign.center,
                maxLines: story ? 3 : 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: story ? 27 : 21, fontWeight: FontWeight.w800, letterSpacing: -0.3, height: 1.15),
              ),
              if (content.author case final author?)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    author.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, letterSpacing: 1.4, color: _white.withValues(alpha: 0.65)),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
                  _CardPill(text: card.chaptersText(context.l10n), icon: CupertinoIcons.book, tint: _white),
                  if (content.latestChapter case final latest?) _CardPill(text: latest, icon: CupertinoIcons.sparkles, tint: _white),
                  if (card.score case final score?) _CardPill(text: score.value, icon: CupertinoIcons.star_fill, tint: tint),
                ]),
              ),
              if (card.genres.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: _ChipFlow(
                    texts: card.genres,
                    maxRows: story ? 2 : 1,
                    centered: true,
                    chip: (t) => _CardChip(text: t),
                  ),
                ),
              if (story && card.description != null)
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 16, 6, 0),
                    child: Text(
                      card.description!,
                      textAlign: TextAlign.center,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, height: 1.35, color: _white.withValues(alpha: 0.75)),
                    ),
                  ),
                ),
              const Spacer(),
              const SizedBox(height: 12),
              _CardFooter(source: card.sourceLine),
            ],
          ),
        ),
      ],
    );
  }
}

class _MinimalCard extends StatelessWidget {
  const _MinimalCard(this.card);
  final ShareCardView card;

  static const _ink = Color(0xFF1A1A1A);

  @override
  Widget build(BuildContext context) {
    final content = card.content;
    final tint = card.accentOnLight;
    final story = card.isStory;
    final paper = Color.lerp(const Color(0xFFF7F4EE), card.accent, 0.035)!;
    Widget titleBlock() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              content.title,
              maxLines: story ? 3 : 4,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontFamily: _serif, fontSize: story ? 26 : 21, fontWeight: FontWeight.w600, height: 1.15, color: _ink),
            ),
            if (content.author case final author?) ...[
              const SizedBox(height: 5),
              Text(author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _ink.withValues(alpha: 0.55))),
            ],
          ],
        );
    Widget fact(String text, IconData icon) => Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: 13, child: Icon(icon, size: 10.5, color: tint)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: _ink.withValues(alpha: 0.72))),
            ),
          ]),
        );
    final facts = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      fact(statusTitle(content.status, l10n: context.l10n), statusIcon(content.status)),
      fact(card.chaptersText(context.l10n), CupertinoIcons.book),
      if (content.latestChapter case final latest?) fact(latest, CupertinoIcons.sparkles),
    ]);
    Widget cover(double width, double blur, double y) => DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            boxShadow: [BoxShadow(color: _black.withValues(alpha: 0.18), blurRadius: blur, offset: Offset(0, y))],
          ),
          child: _CardCoverArt(image: content.cover, width: width, radius: 6, tint: tint),
        );
    return ColoredBox(
      color: paper,
      child: Padding(
        padding: const EdgeInsets.all(26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DefaultTextStyle.merge(
              style: TextStyle(fontSize: 9.5, color: _ink.withValues(alpha: 0.5)),
              child: Row(children: [
                Text(_brandName.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 3)),
                const Spacer(),
                Flexible(
                  child: Text(card.sourceLine, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
                ),
              ]),
            ),
            const SizedBox(height: 18),
            if (story) ...[
              Center(child: cover(164, 16, 8)),
              const SizedBox(height: 22),
              titleBlock(),
              const SizedBox(height: 7),
              facts,
            ] else
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                cover(112, 12, 6),
                const SizedBox(width: 16),
                Expanded(
                  child: SizedBox(
                    height: 168,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Flexible(child: titleBlock()),
                      const Spacer(),
                      facts,
                    ]),
                  ),
                ),
              ]),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Container(width: 28, height: 3, decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(2))),
            ),
            if (card.description case final description?)
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Text(
                    description,
                    maxLines: story ? 5 : 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontFamily: _serif, fontSize: 12, height: 1.35, color: _ink.withValues(alpha: 0.78)),
                  ),
                ),
              ),
            if (card.genres.isNotEmpty) _ChipFlow(texts: card.genres, maxRows: 2, chip: (t) => _CardChip(text: t, outline: tint)),
            const Spacer(),
            const SizedBox(height: 12),
            Container(height: 0.5, color: _ink.withValues(alpha: 0.1)),
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(children: [
                if (card.score case final score?)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(CupertinoIcons.star_fill, size: 10.5, color: tint),
                    const SizedBox(width: 4),
                    Text(context.l10n.detailsShareScoreOn(score.value, score.tracker), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: tint)),
                  ]),
                const Spacer(),
                _BrandGlyph(size: 16),
                const SizedBox(width: 6),
                Text(context.l10n.detailsShareReadOnBrand(_brandName), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _ink)),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassCard extends StatelessWidget {
  const _GlassCard(this.card);
  final ShareCardView card;

  @override
  Widget build(BuildContext context) {
    final content = card.content;
    final tint = card.accentOnDark;
    final story = card.isStory;
    final size = card.format.canvas;
    final panel = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _white.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _white.withValues(alpha: 0.22), width: 0.8),
        boxShadow: [BoxShadow(color: _black.withValues(alpha: 0.35), blurRadius: 24, offset: const Offset(0, 12))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                boxShadow: [BoxShadow(color: _black.withValues(alpha: 0.5), blurRadius: 14, offset: const Offset(0, 8))],
              ),
              child: _CardCoverArt(image: content.cover, width: story ? 124 : 92, radius: 10, tint: tint),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _CardPill(text: statusTitle(content.status, l10n: context.l10n), icon: statusIcon(content.status), tint: tint),
                const SizedBox(height: 6),
                Text(content.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: story ? 24 : 19, fontWeight: FontWeight.w700, height: 1.15)),
                if (content.author case final author?) ...[
                  const SizedBox(height: 6),
                  Text(author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: _white.withValues(alpha: 0.65))),
                ],
              ]),
            ),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: _GlassTile(value: '${content.chapterCount}', label: context.l10n.detailsShareChaptersTile)),
            if (content.latestChapter case final latest?) ...[
              const SizedBox(width: 8),
              Expanded(child: _GlassTile(value: latest, label: context.l10n.detailsShareLatestTile)),
            ],
            if (card.score case final score?) ...[
              const SizedBox(width: 8),
              Expanded(child: _GlassTile(value: score.value, label: score.tracker, icon: CupertinoIcons.star_fill, tint: tint)),
            ],
          ]),
          if (card.genres.isNotEmpty) ...[
            const SizedBox(height: 14),
            _ChipFlow(texts: card.genres, maxRows: story ? 3 : 1, chip: (t) => _CardChip(text: t)),
          ],
          if (card.description case final description?) ...[
            const SizedBox(height: 14),
            Flexible(
              child: Text(description,
                  maxLines: story ? 6 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, height: 1.3, color: _white.withValues(alpha: 0.72))),
            ),
          ],
        ],
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        _CardBackdrop(image: content.cover, size: size, blur: 26, fallback: tint),
        ColoredBox(color: _black.withValues(alpha: 0.5)),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment.bottomRight,
              radius: 320 / size.shortestSide,
              colors: [tint.withValues(alpha: 0.5), tint.withValues(alpha: 0)],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment.topLeft,
              radius: 240 / size.shortestSide,
              colors: [_white.withValues(alpha: 0.12), _white.withValues(alpha: 0)],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(children: [
            Row(children: [
              _BrandMark(size: 18),
              const Spacer(),
              Flexible(child: _CardPill(text: card.sourceLine, icon: CupertinoIcons.compass, tint: _white)),
            ]),
            const Spacer(),
            const SizedBox(height: 12),
            Flexible(flex: 20, child: panel),
            const Spacer(),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(context.l10n.detailsShareReadOn, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: _white.withValues(alpha: 0.6))),
              const SizedBox(width: 6),
              const Text(_brandName, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
              const SizedBox(width: 6),
              Container(width: 5, height: 5, decoration: BoxDecoration(color: tint, shape: BoxShape.circle)),
            ]),
          ]),
        ),
      ],
    );
  }
}

// Pieces --------------------------------------------------------------------------------------------------------------

/// The cover filling the canvas, blurred and a little more saturated, its soft edges kept outside the canvas.
class _CardBackdrop extends StatelessWidget {
  const _CardBackdrop({required this.image, required this.size, required this.blur, required this.fallback});
  final ImageProvider? image;
  final Size size;
  final double blur;
  final Color fallback;

  static const _saturation = 1.25;
  static ColorFilter get _saturate {
    const s = _saturation;
    const r = 0.2126 * (1 - s), g = 0.7152 * (1 - s), b = 0.0722 * (1 - s);
    return const ColorFilter.matrix(<double>[
      r + s, g, b, 0, 0, //
      r, g + s, b, 0, 0, //
      r, g, b + s, 0, 0, //
      0, 0, 0, 1, 0,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final image = this.image;
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [this.fallback.withValues(alpha: 0.7), _black],
        ),
      ),
    );
    if (image == null) {
      return fallback;
    }
    return ClipRect(
      child: OverflowBox(
        maxWidth: size.width + blur * 4,
        maxHeight: size.height + blur * 4,
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: blur / 2, sigmaY: blur / 2, tileMode: TileMode.clamp),
          child: ColorFiltered(
            colorFilter: _saturate,
            child: Image(
              image: image,
              fit: BoxFit.cover,
              width: size.width + blur * 4,
              height: size.height + blur * 4,
              errorBuilder: (context, _, _) => fallback,
            ),
          ),
        ),
      ),
    );
  }
}

/// The cover at 2:3 with a hairline edge, or an accent placeholder.
class _CardCoverArt extends StatelessWidget {
  const _CardCoverArt({required this.image, required this.width, required this.radius, required this.tint});
  final ImageProvider? image;
  final double width;
  final double radius;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final image = this.image;
    final shape = RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius));
    return SizedBox(
      width: width,
      height: width * 1.5,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: ShapeDecoration(
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(radius),
            side: BorderSide(color: _white.withValues(alpha: 0.16), width: 0.5),
          ),
        ),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: shape),
          child: image != null
              ? Image(image: image, fit: BoxFit.cover, errorBuilder: (context, _, _) => placeholder)
              : placeholder,
        ),
      ),
    );
  }

  Widget get placeholder => DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [tint, tint.withValues(alpha: 0.4)],
                    ),
                  ),
                  child: Center(child: Icon(CupertinoIcons.book_fill, size: width / 4, color: _white.withValues(alpha: 0.8))),
                );
}

/// The app's mark: the Crescent O icon.
class _BrandGlyph extends StatelessWidget {
  const _BrandGlyph({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => ClipRSuperellipse(
        borderRadius: BorderRadius.circular(size * 0.3),
        child: Image(image: _logo, width: size, height: size, fit: BoxFit.cover),
      );
}

/// The mark with the app's name beside it.
class _BrandMark extends StatelessWidget {
  const _BrandMark({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        _BrandGlyph(size: size),
        const SizedBox(width: 6),
        Text(_brandName, style: TextStyle(fontSize: size * 0.68, fontWeight: FontWeight.w700)),
      ]);
}

/// A small capsule with an icon, for status and counts.
class _CardPill extends StatelessWidget {
  const _CardPill({required this.text, required this.icon, required this.tint});
  final String text;
  final IconData icon;
  final Color tint;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
        decoration: ShapeDecoration(
          color: _white.withValues(alpha: 0.14),
          shape: StadiumBorder(side: BorderSide(color: _white.withValues(alpha: 0.14), width: 0.5)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 9.5, color: tint),
          const SizedBox(width: 4),
          Flexible(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: _white)),
          ),
        ]),
      );
}

/// A genre chip: glass on the dark looks, an accent outline on the paper.
class _CardChip extends StatelessWidget {
  const _CardChip({required this.text, this.outline});
  final String text;
  final Color? outline;

  static const textStyle = TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600);
  static const padding = EdgeInsets.symmetric(horizontal: 8, vertical: 4);

  @override
  Widget build(BuildContext context) {
    final outline = this.outline;
    return Container(
      padding: padding,
      decoration: ShapeDecoration(
        color: outline == null ? _white.withValues(alpha: 0.1) : outline.withValues(alpha: 0.07),
        shape: StadiumBorder(
          side: BorderSide(
            color: outline == null ? _white.withValues(alpha: 0.22) : outline.withValues(alpha: 0.45),
            width: outline == null ? 0.5 : 0.6,
          ),
        ),
      ),
      child: Text(text, maxLines: 1, style: textStyle.copyWith(color: outline ?? _white)),
    );
  }
}

/// Chips in rows, wrapping, up to [maxRows]; chips past it are left out (iOS `ChipFlow`).
class _ChipFlow extends StatelessWidget {
  const _ChipFlow({required this.texts, required this.chip, this.maxRows = 2, this.centered = false});
  final List<String> texts;
  final Widget Function(String) chip;
  final int maxRows;
  final bool centered;

  static const _spacing = 5.0;

  double _width(String text, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: _CardChip.textStyle),
      maxLines: 1,
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final width = painter.width + _CardChip.padding.horizontal + 1;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final scaler = MediaQuery.textScalerOf(context);
        final rows = <List<String>>[];
        var current = <String>[];
        var width = 0.0;
        for (final text in texts) {
          final w = _width(text, scaler);
          final needed = current.isEmpty ? w : width + _spacing + w;
          if (needed > constraints.maxWidth && current.isNotEmpty) {
            rows.add(current);
            if (rows.length >= maxRows) break;
            current = [];
            width = 0;
          }
          width = current.isEmpty ? w : width + _spacing + w;
          current.add(text);
        }
        if (current.isNotEmpty && rows.length < maxRows) rows.add(current);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const SizedBox(height: _spacing),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var j = 0; j < rows[i].length; j++) ...[
                    if (j > 0) const SizedBox(width: _spacing),
                    Flexible(child: chip(rows[i][j])),
                  ],
                ],
              ),
            ],
          ],
        );
      });
}

class _GlassTile extends StatelessWidget {
  const _GlassTile({required this.value, required this.label, this.icon, this.tint = _white});
  final String value;
  final String label;
  final IconData? icon;
  final Color tint;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: _white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (icon != null) ...[Icon(icon, size: 11, color: tint), const SizedBox(width: 3)],
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value, maxLines: 1, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
              ),
            ),
          ]),
          const SizedBox(height: 2),
          Text(label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 8, fontWeight: FontWeight.w600, letterSpacing: 0.8, color: _white.withValues(alpha: 0.55))),
        ]),
      );
}

/// The poster's bottom line: where it is from, and where to read it.
class _CardFooter extends StatelessWidget {
  const _CardFooter({required this.source});
  final String source;

  @override
  Widget build(BuildContext context) {
    final caption = TextStyle(fontSize: 7.5, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: _white.withValues(alpha: 0.5));
    return Column(children: [
      Container(height: 0.5, color: _white.withValues(alpha: 0.16)),
      const SizedBox(height: 10),
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(context.l10n.detailsShareSourceCaption, style: caption),
            const SizedBox(height: 2),
            Text(source, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(context.l10n.detailsShareReadOnCaption, style: caption),
          const SizedBox(height: 2),
          Row(mainAxisSize: MainAxisSize.min, children: [
            _BrandGlyph(size: 13),
            const SizedBox(width: 5),
            const Text(_brandName, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
          ]),
        ]),
      ]),
    ]);
  }
}

// Sheet ---------------------------------------------------------------------------------------------------------------

/// The first tracker entry with a score, as the tracker shows it.
ShareCardScore? shareCardScore(List<TrackRecord> tracks, TrackingManager? tracking) {
  if (tracking == null) return null;
  for (final track in tracks) {
    if (track.score <= 0) continue;
    final tracker = TrackerId.fromId(track.syncId);
    if (tracker == null) continue;
    try {
      final choices = tracking.scoreChoices(tracker);
      final index = tracking.scoreIndex(track.score, tracker);
      if (index <= 0 || index >= choices.length) continue;
      return ShareCardScore(tracker.title, choices[index]);
    } catch (_) {
      continue;
    }
  }
  return null;
}

/// The body of the "Share as image" sheet: the carousel of looks, the look buttons, the format and options, and
/// Save / Share. [bar] is the sheet's inline title bar (with Done).
class ShareCardSheetBody extends ConsumerStatefulWidget {
  const ShareCardSheetBody({
    super.key,
    required this.manga,
    required this.mangaId,
    required this.chapters,
    required this.sourceName,
    required this.language,
    required this.url,
    required this.coverUrl,
    required this.headers,
    required this.bar,
  });

  final SourceManga manga;
  final int? mangaId;
  final List<ChapterRecord> chapters;
  final String sourceName;
  final String? language;
  final Uri? url;
  final String? coverUrl;
  final Map<String, String> headers;
  final Widget bar;

  @override
  ConsumerState<ShareCardSheetBody> createState() => _ShareCardSheetBodyState();
}

class _ShareCardSheetBodyState extends ConsumerState<ShareCardSheetBody> {
  late final PageController _pages;
  late ShareCardStyle _style;
  late ShareCardFormat _format;
  late bool _showDescription;
  late bool _showScore;
  ShareCardScore? _score;
  ImageProvider? _cover;
  bool _busy = false;

  /// iOS `ExportNotice`: "Saved to Photos", or why saving failed, shown for two seconds.
  String? _notice;
  bool _noticeFailed = false;
  Timer? _noticeTimer;

  @override
  void initState() {
    super.initState();
    final store = ref.read(settingsStoreProvider).value;
    _style = ShareCardStyle.values.firstWhere((s) => s.name == store?.get(ShareCardKeys.style), orElse: () => ShareCardStyle.poster);
    _format = ShareCardFormat.values.firstWhere((f) => f.name == store?.get(ShareCardKeys.format), orElse: () => ShareCardFormat.post);
    _showDescription = store?.get(ShareCardKeys.description) ?? true;
    _showScore = store?.get(ShareCardKeys.score) ?? true;
    _pages = PageController(initialPage: _style.index);
    final url = widget.coverUrl;
    if (url != null && url.isNotEmpty) _cover = sourceImageProvider(url, headers: widget.headers);
    _loadScore();
  }

  Future<void> _loadScore() async {
    final id = widget.mangaId;
    if (id == null) return;
    try {
      final db = await ref.read(appDatabaseProvider.future);
      final tracks = TrackRepository(db).tracksOf(id);
      TrackingManager? tracking;
      try {
        tracking = ref.read(trackingManagerProvider.notifier);
      } catch (_) {}
      final score = shareCardScore(tracks, tracking);
      if (mounted && score != null) setState(() => _score = score);
    } catch (_) {}
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _pages.dispose();
    super.dispose();
  }

  void _store<T extends Object>(SettingKey<T> key, T value) => ref.read(settingsStoreProvider).value?.set(key, value);

  ShareCardContent get _content => ShareCardContent(
        manga: widget.manga,
        chapters: widget.chapters,
        sourceName: widget.sourceName,
        language: widget.language,
        score: _score,
        cover: _cover,
        url: widget.url,
      );

  ShareCardView _card(ShareCardStyle style) => ShareCardView(
        content: _content,
        style: style,
        format: _format,
        accent: context.palette.primary,
        showDescription: _showDescription,
        showScore: _showScore,
      );

  void _select(ShareCardStyle style) {
    HapticFeedback.selectionClick();
    setState(() => _style = style);
    _store(ShareCardKeys.style, style.name);
    _pages.animateToPage(style.index, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
  }

  /// Renders the card shown at 1080 pixels wide and hands it to the share sheet with the title and link (iOS
  /// `share()`: `ImageExport.share(image, name:, text: content.linkText)`).
  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await shareCardImage(
        context: context,
        ref: ref,
        card: _card(_style),
        images: [?_cover, _logo],
        name: '${widget.manga.title} ${_style.label(context.l10n)}',
        text: _content.linkText,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// iOS `save()`: renders the card and saves it to Photos, then shows "Saved to Photos" or the error.
  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final png = await renderCardImage(context: context, card: _card(_style), images: [?_cover, _logo]);
      if (png == null || !mounted) return;
      final error = await ref.read(readerPlatformProvider).savePage(png);
      if (mounted) {
        final message = switch (error) {
          null => context.l10n.readerToastSavedToPhotos,
          ReaderPlatform.saveUnavailable => context.l10n.readerToastSaveFailed,
          _ => error,
        };
        _showNotice(message, failed: error != null);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// `exportNotice`: the capsule with a success or failure haptic and an announcement, gone after two seconds.
  void _showNotice(String text, {required bool failed}) {
    _noticeTimer?.cancel();
    Haptics.play(failed ? HapticEvent.failure : HapticEvent.success);
    SemanticsService.sendAnnouncement(View.of(context), text, Directionality.of(context));
    setState(() {
      _notice = text;
      _noticeFailed = failed;
    });
    _noticeTimer = Timer(const Duration(seconds: 2), () => mounted ? setState(() => _notice = null) : null);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final canvas = _format.canvas;
    final height = _format == ShareCardFormat.story ? 440.0 : 380.0;
    final scale = height / canvas.height;
    final descriptionAvailable = (widget.manga.description ?? '').trim().isNotEmpty;
    final cardFill = palette.card(dark: context.isDark);
    Widget toggle(String label, bool value, bool enabled, ValueChanged<bool> onChanged) => SizedBox(
          height: 31,
          child: Row(children: [
            Expanded(
              child: Text(label,
                  style: IosType.subheadline.copyWith(color: enabled ? palette.onSurface : palette.secondaryText)),
            ),
            CupertinoSwitch(value: value, onChanged: enabled ? onChanged : null, activeTrackColor: palette.primary),
          ]),
        );
    return Column(children: [
      widget.bar,
      Expanded(
        child: Stack(children: [
          ListView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              child: SizedBox(
                height: height + 30,
                child: PageView(
                  controller: _pages,
                  onPageChanged: (i) {
                    setState(() => _style = ShareCardStyle.values[i]);
                    _store(ShareCardKeys.style, ShareCardStyle.values[i].name);
                  },
                  children: [
                    for (final style in ShareCardStyle.values)
                      Center(
                        child: Semantics(
                          label: context.l10n.detailsShareCardPreview(style.label(context.l10n)),
                          hint: context.l10n.detailsShareCardPreviewHint,
                          child: ExcludeSemantics(
                            child: Container(
                              width: canvas.width * scale,
                              height: height,
                              decoration: ShapeDecoration(
                                shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(18)),
                                shadows: [BoxShadow(color: _black.withValues(alpha: 0.25), blurRadius: 14, offset: const Offset(0, 8))],
                              ),
                              child: ClipRSuperellipse(
                                borderRadius: BorderRadius.circular(18),
                                child: FittedBox(fit: BoxFit.contain, child: _card(style)),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final style in ShareCardStyle.values)
                  Semantics(
                    button: true,
                    selected: style == _style,
                    child: GestureDetector(
                      onTap: () => _select(style),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: ShapeDecoration(shape: const StadiumBorder(), color: style == _style ? palette.primary : cardFill),
                        child: Text(style.label(context.l10n),
                            style: IosType.subheadline.semibold.copyWith(color: style == _style ? palette.onPrimary : palette.onSurface)),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(children: [
                SizedBox(
                  width: double.infinity,
                  child: CupertinoSlidingSegmentedControl<ShareCardFormat>(
                    groupValue: _format,
                    children: {for (final f in ShareCardFormat.values) f: Text(f.label(context.l10n))},
                    onValueChanged: (f) {
                      if (f == null) return;
                      setState(() => _format = f);
                      _store(ShareCardKeys.format, f.name);
                    },
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: ShapeDecoration(color: cardFill, shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(16))),
                  child: Column(children: [
                    toggle(context.l10n.detailsShareDescription, _showDescription, descriptionAvailable, (v) {
                      setState(() => _showDescription = v);
                      _store(ShareCardKeys.description, v);
                    }),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Container(height: 0.5, color: palette.separator),
                    ),
                    toggle(_score == null ? context.l10n.detailsShareTrackerScore : context.l10n.detailsShareScoreOf(_score!.tracker), _showScore, _score != null, (v) {
                      setState(() => _showScore = v);
                      _store(ShareCardKeys.score, v);
                    }),
                  ]),
                ),
              ]),
            ),
          ],
        ),
          if (_notice case final notice?)
            Positioned(
              top: 8,
              left: 20,
              right: 20,
              child: IgnorePointer(child: Center(child: ExportNoticePill(text: notice, failed: _noticeFailed))),
            ),
        ]),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(20, 10, 20, 8 + math.max(0, MediaQuery.paddingOf(context).bottom - 34)),
        child: Row(children: [
          Expanded(
            child: _SheetAction(label: context.l10n.commonSave, icon: CupertinoIcons.arrow_down_to_line, onTap: _save, filled: false),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _SheetAction(label: context.l10n.readerShare, icon: CupertinoIcons.share, onTap: _share, filled: true),
          ),
        ]),
      ),
    ]);
  }
}

/// A large bordered / bordered-prominent button (`.controlSize(.large)`, semibold).
class _SheetAction extends StatelessWidget {
  const _SheetAction({required this.label, required this.icon, required this.onTap, required this.filled});
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final fg = filled ? palette.onPrimary : palette.primary;
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(44, 50),
      onPressed: onTap,
      child: Container(
        height: 50,
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          color: filled ? palette.primary : palette.primary.withValues(alpha: 0.15),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 6),
          Text(label, style: IosType.body.semibold.copyWith(color: fg)),
        ]),
      ),
    );
  }
}
