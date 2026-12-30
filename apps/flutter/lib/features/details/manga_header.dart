import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/chips.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../domain/manga.dart';
import '../../l10n/l10n.dart';
import 'title_action_bar.dart' show TitleActionBar;

/// The top of the details page (iOS `MangaHeader`): the cover beside title, author, artist, status and source, then
/// the action bar, the description and the genres, 14 points apart.
class MangaHeader extends StatelessWidget {
  const MangaHeader({
    super.key,
    required this.manga,
    required this.sourceName,
    this.headers = const {},
    this.coverUrl,
    this.actions,
    this.displayTitle,
    this.otherTitle,
  });

  /// The title shown (iOS `manga.displayTitle`: the English one under "English titles"); the source's when null.
  final String? displayTitle;

  /// The other name under the title, when the page layout's "other title" is on (iOS `TitlePageLayout.otherTitle`).
  final String? otherTitle;

  final SourceManga manga;
  final String sourceName;
  final Map<String, String> headers;

  /// A custom cover instead of the source's.
  final String? coverUrl;

  /// The title's button bar (`TitleActionBar`), between the cover row and the description.
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    // SwiftUI's subheadline line: 15 points on a 20-point line.
    final secondary = IosType.subheadline.copyWith(color: palette.secondaryText, height: 20 / 15);
    final primary = IosType.subheadline.copyWith(color: palette.onSurface, height: 20 / 15);
    // iOS `adaptiveLineLimit`: the title's 4 and the other title's 2 lines wrap freely at accessibility sizes.
    final stacked = TitleActionBar.accessibilitySize(context);
    final cover = SizedBox(
      width: 118,
      child: ExcludeSemantics(child: _HeaderCover(url: coverUrl ?? manga.thumbnailUrl, headers: headers)),
    );
    // The refresh spinner is the chapter header's; the header has none (iOS `MangaHeader`).
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Selectable, as `.textSelection(.enabled)`.
        _Selectable(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(
              header: true,
              child: Text(displayTitle ?? manga.title,
                  maxLines: stacked ? null : 4,
                  overflow: stacked ? null : TextOverflow.ellipsis,
                  style: IosType.title3.bold.copyWith(color: palette.onSurface, height: 25 / 20)),
            ),
            if (otherTitle case final other?)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(other,
                    maxLines: stacked ? null : 2,
                    overflow: stacked ? null : TextOverflow.ellipsis,
                    style: IosType.subheadline.copyWith(color: palette.secondaryText)),
              ),
          ]),
        ),
        if (manga.author case final author? when author.isNotEmpty)
          _InfoLine(icon: CupertinoIcons.person, symbol: 'person', text: author, style: primary),
        if (manga.artist case final artist? when artist.isNotEmpty && artist != manga.author)
          _InfoLine(icon: CupertinoIcons.paintbrush, symbol: 'paintbrush', text: artist, style: primary),
        _InfoLine(
          icon: statusIcon(manga.status),
          symbol: statusSymbol(manga.status),
          text: statusTitle(manga.status, l10n: context.l10n),
          style: secondary,
        ),
        _InfoLine(icon: CupertinoIcons.compass, symbol: 'safari', text: sourceName, style: secondary),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // `AdaptiveStack`: at accessibility text sizes the details go under the cover, at full width.
        if (stacked) ...[
          cover,
          const SizedBox(height: 14),
          info,
        ] else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [cover, const SizedBox(width: 14), Expanded(child: info)],
          ),
        if (actions case final bar?) ...[
          const SizedBox(height: 14),
          bar,
        ],
        if (manga.description case final text? when text.trim().isNotEmpty) ...[
          const SizedBox(height: 14),
          MangaDescription(text: text.trim()),
        ],
        if (manga.genres.isNotEmpty) ...[
          const SizedBox(height: 14),
          ChipRow(labels: manga.genres),
        ],
      ],
    );
  }
}

/// Text the user can select and copy, with the iOS handles and menu (SwiftUI `.textSelection(.enabled)`).
class _Selectable extends StatelessWidget {
  const _Selectable({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => SelectableRegion(
        selectionControls: cupertinoTextSelectionHandleControls,
        contextMenuBuilder: (context, state) => CupertinoAdaptiveTextSelectionToolbar.buttonItems(
          buttonItems: state.contextMenuButtonItems,
          anchors: state.contextMenuAnchors,
        ),
        child: child,
      );
}

/// The header's cover: 8-point corners and a soft shadow (black 25%, radius 8, 4 down), as iOS draws it.
class _HeaderCover extends StatelessWidget {
  const _HeaderCover({required this.url, required this.headers});
  final String? url;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Radii.cover),
          boxShadow: [BoxShadow(color: const Color(0xFF000000).withValues(alpha: 0.25), blurRadius: 16, offset: const Offset(0, 4))],
        ),
        child: CoverImage(url: url, headers: headers, framed: false),
      );
}

/// The status's name in [l10n] (the device's language when null).
String statusTitle(MangaStatus status, {L10n? l10n}) {
  final s = l10n ?? currentL10n();
  return switch (status) {
    MangaStatus.unknown => s.detailsStatusUnknown,
    MangaStatus.ongoing => s.detailsStatusOngoing,
    MangaStatus.completed => s.detailsStatusCompleted,
    MangaStatus.licensed => s.detailsStatusLicensed,
    MangaStatus.publishingFinished => s.detailsStatusPublishingFinished,
    MangaStatus.cancelled => s.detailsStatusCancelled,
    MangaStatus.onHiatus => s.detailsStatusOnHiatus,
  };
}

/// The status's SF Symbol (iOS `MangaStatus.systemImage`).
String statusSymbol(MangaStatus status) => switch (status) {
      MangaStatus.ongoing => 'clock',
      MangaStatus.completed || MangaStatus.publishingFinished => 'checkmark.circle',
      MangaStatus.cancelled => 'xmark.circle',
      MangaStatus.onHiatus => 'pause.circle',
      MangaStatus.licensed => 'dollarsign.circle',
      _ => 'questionmark.circle',
    };

IconData statusIcon(MangaStatus status) => switch (status) {
      MangaStatus.ongoing => CupertinoIcons.clock,
      MangaStatus.completed || MangaStatus.publishingFinished => CupertinoIcons.checkmark_circle,
      MangaStatus.cancelled => CupertinoIcons.xmark_circle,
      MangaStatus.onHiatus => CupertinoIcons.pause_circle,
      MangaStatus.licensed => CupertinoIcons.money_dollar_circle,
      _ => CupertinoIcons.question_circle,
    };

/// A header detail (`HeaderLabelStyle`): the symbol in an 18-point column, 6 from the text, on the text's first
/// line; 6 points between lines; never cut short.
class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text, required this.style, this.symbol});
  final IconData icon;

  /// The SF Symbol iOS shows (`Label(_, systemImage:)` at `.subheadline`); [icon] where iOS can't draw it.
  final String? symbol;
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 18,
              height: 20,
              child: Center(
                child: symbol == null
                    ? Icon(icon, size: 17, color: style.color)
                    : SfSymbol(
                        symbol!,
                        size: IosType.subheadline.fontSize!,
                        color: style.color,
                        placeholder: Icon(icon, size: 17, color: style.color),
                      ),
              ),
            ),
            const SizedBox(width: 6),
            // A `Label` has no line limit (iOS `HeaderLabelStyle`).
            Expanded(child: Text(text, style: style)),
          ],
        ),
      );
}

/// The description (iOS `MangaDescription`): three lines with "More", growing to the full text; short ones show
/// whole without a button.
class MangaDescription extends StatefulWidget {
  const MangaDescription({super.key, required this.text});
  final String text;

  static const collapsedLines = 3;

  @override
  State<MangaDescription> createState() => _MangaDescriptionState();
}

class _MangaDescriptionState extends State<MangaDescription> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final style = DefaultTextStyle.of(context).style.merge(IosType.subheadline.copyWith(color: palette.onSurface));
    return LayoutBuilder(builder: (context, box) {
      final painter = TextPainter(
        text: TextSpan(text: widget.text, style: style),
        maxLines: MangaDescription.collapsedLines,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: box.maxWidth);
      final expandable = painter.didExceedMaxLines;
      painter.dispose();
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            alignment: Alignment.topCenter,
            child: Text(
              widget.text,
              style: style,
              maxLines: _expanded ? null : MangaDescription.collapsedLines,
              overflow: _expanded ? null : TextOverflow.ellipsis,
            ),
          ),
          if (expandable)
            CupertinoButton(
              padding: const EdgeInsets.only(top: 4),
              minimumSize: const Size(44, 30),
              // Flush with the text, as SwiftUI's borderless button: centred in its 44-point tap target it sat a few
              // points in.
              alignment: Alignment.centerLeft,
              onPressed: () => setState(() => _expanded = !_expanded),
              child: Text(_expanded ? context.l10n.detailsDescriptionLess : context.l10n.detailsDescriptionMore,
                  style: IosType.subheadline.semibold.copyWith(color: palette.primary)),
            ),
        ],
      );
    });
  }
}

/// J2K's header backdrop (iOS `MangaHeaderBackdrop`): the cover blurred and faint over the page background, fading
/// into it toward the bottom. The details page lays it [height] tall from [overhang] above the header's top, so it
/// reaches under the navigation bar and status bar; other pages fill their header with it.
class MangaHeaderBackdrop extends StatelessWidget {
  const MangaHeaderBackdrop({super.key, required this.url, this.headers = const {}});
  final String? url;
  final Map<String, String> headers;

  /// How far the backdrop reaches above the header.
  static const overhang = 240.0;
  static const height = overhang + 300;

  /// The blur's soft edges are kept off the visible area: the cover is drawn this much larger on every side.
  static const _bleed = 60.0;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: palette.background),
            if (url != null)
              // The fade is part of the blur's filter (a colour matrix after it) rather than an Opacity around
              // it: the same pixels with one offscreen layer less on every scroll frame.
              ClipRect(
                  child: LayoutBuilder(builder: (context, box) {
                    final width = box.maxWidth + 2 * _bleed;
                    final height = box.maxHeight + 2 * _bleed;
                    return OverflowBox(
                      minWidth: width,
                      maxWidth: width,
                      minHeight: height,
                      maxHeight: height,
                      child: ImageFiltered(
                        imageFilter: ImageFilter.compose(
                          outer: fadeFilter(context.isDark ? 0.45 : 0.4),
                          inner: ImageFilter.blur(sigmaX: 18, sigmaY: 18, tileMode: TileMode.clamp),
                        ),
                        child: ClipRect(
                          child: FittedBox(
                            fit: BoxFit.cover,
                            child: SizedBox(
                              width: 200,
                              child: CoverImage(url: url, headers: headers, radius: 0, framed: false),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, 0.55, 1],
                  colors: [
                    palette.background.withValues(alpha: 0.15),
                    palette.background.withValues(alpha: 0.35),
                    palette.background,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
