import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../design/theme.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../l10n/l10n.dart';
import '../../sources/manga_source.dart';
import '../details/details_screen.dart';
import '../library/title_aliases.dart' show titleAliasesProvider;
import '../reader/reader_args.dart';
import 'recents_hooks.dart';
import 'recents_logic.dart';
import 'recents_options.dart';
import 'row_swipe_actions.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/yorin_page_route.dart';

/// Opens a manga's details inside the current tab.
void openRecentManga(BuildContext context, MangaRecord manga) {
  Navigator.of(context).push(
    YorinPageRoute<void>(builder: (_) => MangaDetailsScreen(sourceId: manga.source, manga: manga.sourceManga)),
  );
}

/// Opens [chapter] in the reader (a manga's details when there is no chapter, as for a row of a new addition).
void openRecentChapter(BuildContext context, WidgetRef ref, MangaRecord manga, ChapterRecord? chapter) {
  final mangaId = manga.id;
  if (chapter == null || mangaId == null) return openRecentManga(context, manga);
  final all = visibleChapters(ref.read(chapterRepositoryProvider).chaptersOf(mangaId), manga, keeping: chapter.id);
  final index = all.indexWhere((c) => c.id == chapter.id);
  if (index < 0) return openRecentManga(context, manga);
  context.push(
    Routes.reader,
    extra: ReaderArgs(
      sourceId: manga.source,
      manga: manga.sourceManga,
      chapters: [for (final c in all) c.sourceChapter],
      chapterIndex: index,
      mangaId: mangaId,
    ),
  );
}

/// The actions a row's swipes and menu run; the screen supplies them from its model.
class RecentRowActions {
  const RecentRowActions({
    required this.setRead,
    required this.removeFromHistory,
    required this.removeAllHistory,
  });

  final void Function(List<ChapterRecord> chapters, bool read) setRead;
  final void Function(ChapterRecord chapter) removeFromHistory;
  final void Function(MangaRecord manga) removeAllHistory;
}

/// What a row shows, from J2K's display options.
class RecentRowStyle {
  const RecentRowStyle({
    this.showTitleFirst = true,
    this.showUpdatedTime = true,
    this.downloads = RecentsDownloadButtons.all,
    this.removeHistory = true,
  });

  factory RecentRowStyle.of(RecentsOptions o) => RecentRowStyle(
        showTitleFirst: o.showTitleFirst,
        showUpdatedTime: o.showUpdatedTime,
        downloads: o.showDownloads,
        removeHistory: o.showRemoveHistory,
      );

  final bool showTitleFirst;
  final bool showUpdatedTime;
  final RecentsDownloadButtons downloads;
  final bool removeHistory;
}

/// One Recents row (J2K's `RecentMangaHolder`): cover, title with library and tracking badges, the chapter (dimmed
/// once read), its status, a download button and the folded chapters.
class RecentRow extends ConsumerWidget {
  const RecentRow({
    super.key,
    required this.item,
    required this.expanded,
    required this.style,
    required this.tracked,
    required this.actions,
    required this.onToggle,
  });

  final RecentItem item;
  final bool expanded;
  final RecentRowStyle style;
  final bool tracked;
  final RecentRowActions actions;
  final VoidCallback onToggle;

  /// J2K shows at most 10 folded chapters: the first and last five around "and N more".
  static const maxExtra = 10;

  List<RecentChapter?> get _visibleExtra {
    final extra = item.extra;
    if (extra.length <= maxExtra + 1) return extra;
    return [...extra.take(maxExtra ~/ 2), null, ...extra.skip(extra.length - maxExtra ~/ 2)];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    // iOS redraws only the rows whose observed download state changes: watch just this row's states, so a progress
    // tick of one chapter does not rebuild every row on the tab. The current downloads object is read for actions.
    ref.watch(recentsDownloadsProvider.select((d) => RowDownloadStates.of(d, item)));
    final downloads = ref.read(recentsDownloadsProvider);
    final chapter = item.chapter;
    final removable = item.kind == RecentKind.read && style.removeHistory
        ? (item.lastReadChapter ?? chapter)
        : null;

    bool showsDownload(ChapterRecord c) {
      if (!downloads.supports(item.manga)) return false;
      return style.downloads.shows(read: c.read, downloaded: downloads.indicator(c).countsAsDownloaded);
    }

    Widget row = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _main(context, ref, downloads, showsDownload),
        // iOS: the folded chapters come in with `.motionAnimation` (opacity and a move from the top). Most rows
        // fold nothing: they skip the reveal's animated size and switcher.
        if (item.extra.isNotEmpty)
          _ExpandReveal(
            expanded: expanded,
            // Shown only while expanded (the reveal keeps the last one as it folds away).
            child: !expanded
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(left: 60),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final extra in _visibleExtra)
                          if (extra != null)
                            _subRow(context, ref, downloads, extra, showsDownload)
                          else
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Text(
                                context.l10n.recentsAndMore(item.extra.length - maxExtra),
                                style: IosType.footnote.copyWith(color: palette.secondaryText),
                              ),
                            ),
                      ],
                    ),
                  ),
          ),
      ],
    );

    // iOS `.swipeActions`: Read / Unread on the leading edge; Remove (history) and Download on the trailing one.
    final leading = [
      if (chapter != null)
        RowSwipeAction(
          label: chapter.read ? context.l10n.detailsSwipeUnread : context.l10n.detailsSwipeRead,
          icon: chapter.read ? CupertinoIcons.eye_slash : CupertinoIcons.eye,
          color: palette.primary,
          onTap: () => actions.setRead([chapter], !chapter.read),
        ),
    ];
    final trailing = [
      if (removable != null)
        RowSwipeAction(
          label: context.l10n.commonRemove,
          icon: CupertinoIcons.trash,
          // iOS 26 draws the destructive Remove in the tint colour, not red (`ios-sim/recents-swipe-light`).
          color: palette.primary,
          onTap: () => actions.removeFromHistory(removable),
        ),
      if (chapter != null && downloads.supports(item.manga))
        RowSwipeAction(
          label: context.l10n.detailsDownload,
          icon: CupertinoIcons.arrow_down_circle,
          color: CupertinoColors.systemGrey,
          onTap: () => downloads.toggle(chapter, item.manga),
        ),
    ];

    // iOS `.contextMenu`: the row lifts with Open manga, Mark as read, Mark all as read and Remove all history.
    return RowSwipeActions(
      leading: leading,
      trailing: trailing,
      child: ColoredBox(
        color: palette.background,
        child: YorinContextMenu(
          // The lifted row is a card in the grouped-cell colour, its icons in the tint (`ios-sim/recents-long-light`).
          cornerRadius: 16,
          previewBackground: palette.card(dark: context.isDark),
          iconTint: palette.primary,
          entries: () => [
            YorinMenuAction(label: context.l10n.recentsOpenManga, icon: CupertinoIcons.book, symbol: 'book', onTap: () => openRecentManga(context, item.manga)),
            if (chapter != null)
              YorinMenuAction(
                label: chapter.read ? context.l10n.detailsMarkAsUnread : context.l10n.detailsMarkAsRead,
                icon: CupertinoIcons.eye,
                symbol: 'eye',
                onTap: () => actions.setRead([chapter], !chapter.read),
              ),
            if (item.extra.isNotEmpty && item.kind == RecentKind.update)
              YorinMenuAction(
                label: context.l10n.recentsMarkAllAsRead,
                icon: CupertinoIcons.eye_fill,
                symbol: 'eye.fill',
                onTap: () => actions.setRead([?chapter, for (final e in item.extra) e.chapter], true),
              ),
            if (item.kind == RecentKind.read && style.removeHistory)
              YorinMenuAction(
                label: context.l10n.recentsRemoveAllHistory,
                icon: CupertinoIcons.trash,
                symbol: 'trash',
                destructive: true,
                onTap: () => actions.removeAllHistory(item.manga),
              ),
          ],
          child: row,
        ),
      ),
    );
  }

  Widget _main(BuildContext context, WidgetRef ref, RecentsDownloads downloads, bool Function(ChapterRecord) showsDownload) {
    final palette = context.palette;
    final chapter = item.chapter;
    final MangaSource? source = ref.watch(sourceByIdProvider(item.manga.source));
    final body = RecentsLogic.body(item, expanded: expanded, showUpdatedTime: style.showUpdatedTime, l10n: context.l10n);
    final spoken = [
      // iOS `item.manga.displayTitle`: the English title while "English titles" is on.
      ref.watch(titleAliasesProvider).display(item.manga.title),
      if (chapter != null)
        [
          chapter.name,
          // iOS `AccessibilityText.chapter`: read or unread, bookmarked, then the download state.
          chapter.read ? context.l10n.detailsSpokenRead : context.l10n.detailsSpokenUnread,
          if (chapter.bookmark) context.l10n.detailsSpokenBookmarked,
          if (showsDownload(chapter)) ?downloads.indicator(chapter).spokenIn(context.l10n),
        ].join(', '),
      body.replaceAll('\n', ', '),
      if (item.manga.favorite) context.l10n.recentsSpokenInLibrary,
      if (tracked) context.l10n.recentsSpokenTracked,
    ].join(', ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: spoken,
              hint: chapter == null ? context.l10n.recentsOpensSeriesHint : context.l10n.detailsChapterOpenHint,
              excludeSemantics: true,
              customSemanticsActions: {
                CustomSemanticsAction(label: context.l10n.recentsOpenManga): () => openRecentManga(context, item.manga),
                if (chapter != null)
                  CustomSemanticsAction(label: chapter.read ? context.l10n.detailsMarkAsUnread : context.l10n.detailsMarkAsRead): () =>
                      actions.setRead([chapter], !chapter.read),
                // iOS: the download button's action is one of the row's, not an element of its own.
                if (chapter != null && showsDownload(chapter))
                  CustomSemanticsAction(label: downloads.indicator(chapter).actionTitleIn(context.l10n)): () =>
                      downloads.toggle(chapter, item.manga),
                if (item.kind == RecentKind.read && style.removeHistory && (item.lastReadChapter ?? chapter) != null)
                  CustomSemanticsAction(label: context.l10n.recentsRemoveFromHistory): () =>
                      actions.removeFromHistory((item.lastReadChapter ?? chapter)!),
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => openRecentChapter(context, ref, item.manga, chapter),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      onTap: () => openRecentManga(context, item.manga),
                      child: SizedBox(
                        width: 48,
                        height: 68,
                        child: CoverImage(url: item.manga.thumbnailUrl, headers: source?.headers ?? const {}, radius: 6),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // iOS `VStack(spacing: 2)`: 2 points between every line.
                          if (style.showTitleFirst || chapter == null) ...[
                            _mangaTitle(context, ref, IosType.subheadline.semibold),
                            if (chapter != null) ...[
                              const SizedBox(height: 2),
                              _chapterName(context, chapter, IosType.subheadline),
                            ],
                          ] else ...[
                            _chapterName(context, chapter, IosType.subheadline.semibold),
                            const SizedBox(height: 2),
                            _mangaTitle(context, ref, IosType.subheadline),
                          ],
                          const SizedBox(height: 2),
                          Text(
                            body,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: IosType.caption.copyWith(color: palette.secondaryText),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Column(
            children: [
              if (chapter != null && showsDownload(chapter))
                ExcludeSemantics(
                  child: DownloadButton(
                    indicator: downloads.indicator(chapter),
                    onPressed: () => downloads.toggle(chapter, item.manga),
                  ),
                ),
              if (item.extra.isNotEmpty)
                Semantics(
                  button: true,
                  label: expanded ? context.l10n.recentsShowFewerChapters : context.l10n.recentsShowMoreChapters,
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onToggle,
                    child: SizedBox(
                      width: 32,
                      height: 28,
                      child: AnimatedRotation(
                        turns: expanded ? 0.5 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: Icon(CupertinoIcons.chevron_down, size: 13, color: palette.secondaryText),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _mangaTitle(BuildContext context, WidgetRef ref, TextStyle font) {
    final palette = context.palette;
    final title = ref.watch(titleAliasesProvider).display(item.manga.title);
    return Row(
      children: [
        Flexible(
          child: Opacity(
            opacity: item.chapter?.read == true ? 0.45 : 1,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: font.copyWith(color: palette.onSurface),
            ),
          ),
        ),
        // At-a-glance state: in the library, tracked.
        if (item.manga.favorite) ...[
          const SizedBox(width: 4),
          Semantics(label: context.l10n.detailsInLibrary, child: BooksVerticalIcon(size: 12, color: palette.primary)),
        ],
        if (tracked) ...[
          const SizedBox(width: 4),
          Icon(CupertinoIcons.arrow_2_circlepath, size: 12, color: palette.primary, semanticLabel: context.l10n.detailsTracked),
        ],
      ],
    );
  }

  /// J2K's chapter colours: dimmed when read, accent when bookmarked.
  Widget _chapterName(BuildContext context, ChapterRecord chapter, TextStyle font) {
    final palette = context.palette;
    return Opacity(
      opacity: chapter.read ? 0.45 : 1,
      child: Row(
        children: [
          if (chapter.bookmark) ...[
            Icon(CupertinoIcons.bookmark_fill, size: 11, color: palette.primary),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              chapter.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: font.copyWith(color: chapter.bookmark ? palette.primary : palette.onSurface),
            ),
          ),
        ],
      ),
    );
  }

  String? _subtitle(L10n l10n, RecentChapter extra) {
    if (extra.lastRead != null) return l10n.recentsReadAgo(RecentsLogic.timeSpan(extra.lastRead!, l10n: l10n));
    final scanlator = extra.chapter.scanlator;
    return scanlator != null && scanlator.isNotEmpty ? scanlator : null;
  }

  Widget _subRow(
    BuildContext context,
    WidgetRef ref,
    RecentsDownloads downloads,
    RecentChapter extra,
    bool Function(ChapterRecord) showsDownload,
  ) {
    final palette = context.palette;
    final subtitle = _subtitle(context.l10n, extra);
    return Semantics(
      button: true,
      // iOS `AccessibilityText.chapter`: read or unread, bookmarked, the subtitle, then the download state.
      label: [
        extra.chapter.name,
        extra.chapter.read ? context.l10n.detailsSpokenRead : context.l10n.detailsSpokenUnread,
        if (extra.chapter.bookmark) context.l10n.detailsSpokenBookmarked,
        ?subtitle,
        if (showsDownload(extra.chapter)) ?downloads.indicator(extra.chapter).spokenIn(context.l10n),
      ].join(', '),
      excludeSemantics: true,
      customSemanticsActions: {
        CustomSemanticsAction(label: extra.chapter.read ? context.l10n.detailsMarkAsUnread : context.l10n.detailsMarkAsRead): () =>
            actions.setRead([extra.chapter], !extra.chapter.read),
      },
      child: YorinContextMenu(
        cornerRadius: 8,
        onTap: () => openRecentChapter(context, ref, item.manga, extra.chapter),
        entries: () => [
          YorinMenuAction(
            label: extra.chapter.read ? context.l10n.detailsMarkAsUnread : context.l10n.detailsMarkAsRead,
            icon: CupertinoIcons.eye,
            symbol: 'eye',
            onTap: () => actions.setRead([extra.chapter], !extra.chapter.read),
          ),
          if (extra.lastRead != null && style.removeHistory)
            YorinMenuAction(
              label: context.l10n.recentsRemoveFromHistory,
              icon: CupertinoIcons.trash,
              symbol: 'trash',
              destructive: true,
              onTap: () => actions.removeFromHistory(extra.chapter),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _chapterName(context, extra.chapter, IosType.footnote),
                    if (subtitle != null)
                      Text(subtitle, style: IosType.caption2.copyWith(color: palette.secondaryText)),
                  ],
                ),
              ),
              if (showsDownload(extra.chapter))
                Transform.scale(
                  scale: 0.85,
                  child: DownloadButton(
                    indicator: downloads.indicator(extra.chapter),
                    onPressed: () => downloads.toggle(extra.chapter, item.manga),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The download button of a row (iOS `DownloadButton`): an arrow, a progress ring, a check, or a retry mark.
class DownloadButton extends StatelessWidget {
  const DownloadButton({super.key, required this.indicator, required this.onPressed});

  final DownloadIndicator indicator;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final accent = palette.readableAccent(palette.background);
    final Widget glyph = switch (indicator) {
      DownloadNone() => Icon(CupertinoIcons.arrow_down_circle, size: 22, color: palette.secondaryText),
      DownloadQueued() => Icon(CupertinoIcons.clock, size: 20, color: palette.secondaryText),
      DownloadRunning(:final progress) => SizedBox(
          width: 22,
          height: 22,
          child: CupertinoActivityIndicator.partiallyRevealed(progress: progress.clamp(0.05, 1)),
        ),
      DownloadFailed() => const Icon(CupertinoIcons.exclamationmark_circle, size: 22, color: CupertinoColors.destructiveRed),
      DownloadDone() => Icon(CupertinoIcons.checkmark_circle_fill, size: 22, color: accent),
    };
    return Semantics(
      button: true,
      label: indicator.actionTitleIn(context.l10n),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: SizedBox(width: 32, height: 32, child: Center(child: glyph)),
      ),
    );
  }
}

/// SF Symbols' `books.vertical.fill`, which CupertinoIcons lacks, traced from the simulator: a tall book, a shorter
/// wide one with two bands, the tallest, and a fourth leaning back on it. [size] is the glyph's height; the box stays
/// `size * 1.3` wide (as before), with the glyph (about 1.17 wide for 1 tall) centred in it.
class BooksVerticalIcon extends StatelessWidget {
  const BooksVerticalIcon({super.key, required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(size * 1.3, size), painter: _BooksPainter(color));
}

class _BooksPainter extends CustomPainter {
  _BooksPainter(this.color);
  final Color color;

  /// The glyph's width for a height of 1.
  static const _aspect = 1.17;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final dx = (size.width - h * _aspect) / 2;
    final fill = Paint()..color = color;
    final clear = Paint()..blendMode = BlendMode.clear;
    final radius = Radius.circular(h * 0.04);
    Rect r(double l, double t, double rr, double b) => Rect.fromLTRB(dx + l * h, t * h, dx + rr * h, b * h);
    canvas.saveLayer(Offset.zero & size, Paint());
    // The fourth book leans left onto the third, pivoting on its bottom right corner.
    canvas.save();
    canvas.translate(dx + _aspect * h, h);
    canvas.rotate(-0.1);
    canvas.drawRRect(RRect.fromLTRBR(-0.2 * h, -0.87 * h, 0, 0, radius), fill);
    canvas.restore();
    // A thin gap between the third book and the leaning one, then the books standing up.
    final third = r(0.652, 0, 0.87, 1);
    canvas.drawRRect(RRect.fromRectAndRadius(third.inflate(h * 0.04), radius), clear);
    canvas.drawRRect(RRect.fromRectAndRadius(third, radius), fill);
    canvas.drawRRect(RRect.fromRectAndRadius(r(0, 0.13, 0.217, 1), radius), fill);
    canvas.drawRRect(RRect.fromRectAndRadius(r(0.3, 0.3, 0.61, 1), radius), fill);
    // The second book's two bands.
    for (final y in [0.41, 0.85]) {
      canvas.drawRRect(RRect.fromRectAndRadius(r(0.35, y - 0.03, 0.56, y + 0.03), Radius.circular(h * 0.03)), clear);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BooksPainter old) => old.color != color;
}

/// Shows [child] while [expanded], growing in from the top and fading in (iOS `.transition(.opacity.combined(with:
/// .move(edge: .top)))` under `.motionAnimation`); with Reduce Motion it appears at once.
class _ExpandReveal extends StatelessWidget {
  const _ExpandReveal({required this.expanded, required this.child});
  final bool expanded;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 250);
    return ClipRect(
      child: AnimatedSize(
        duration: duration,
        curve: Curves.easeInOut,
        alignment: Alignment.topCenter,
        child: AnimatedSwitcher(
          duration: duration,
          switchInCurve: Curves.easeOut,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, -0.15), end: Offset.zero).animate(animation),
              child: child,
            ),
          ),
          child: expanded ? KeyedSubtree(key: const ValueKey('open'), child: child) : const SizedBox(key: ValueKey('closed'), width: double.infinity),
        ),
      ),
    );
  }
}

/// What a [RecentRow] draws of the download states: whether its manga downloads, and each of its chapters' states.
/// Equal when nothing the row shows changed.
class RowDownloadStates {
  const RowDownloadStates(this.supported, this.states);

  factory RowDownloadStates.of(RecentsDownloads downloads, RecentItem item) {
    if (!downloads.supports(item.manga)) return const RowDownloadStates(false, []);
    return RowDownloadStates(true, [
      if (item.chapter case final c?) downloads.indicator(c),
      for (final e in item.extra) downloads.indicator(e.chapter),
    ]);
  }

  final bool supported;
  final List<DownloadIndicator> states;

  @override
  bool operator ==(Object other) {
    if (other is! RowDownloadStates || other.supported != supported || other.states.length != states.length) {
      return false;
    }
    for (var i = 0; i < states.length; i++) {
      if (other.states[i] != states[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(supported, Object.hashAll(states));
}
