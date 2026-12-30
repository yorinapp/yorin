import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import '../../data/db/records.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../design/widgets/yorin_nav_bar.dart' show NavBarMetrics;
import '../../domain/manga.dart';
import '../../l10n/l10n.dart';
import '../recents/row_swipe_actions.dart';
import 'chapter_flags.dart';
import 'chapter_swipe.dart';
import 'details_hooks.dart';

/// A chapter (iOS `ChapterRow` in an inset-grouped list row): bookmark glyph and name (semibold while unread, dimmed
/// once read), then date, progress, time estimate and scanlator as one caption line, and the download button. The
/// up-next chapter has a 3-point accent capsule at its leading edge; a selected one a 14% accent tint. Swipe right
/// toggles read (blue), swipe left the bookmark (orange); the page wraps the row in its context menu.
class ChapterRow extends StatelessWidget {
  const ChapterRow({
    super.key,
    required this.chapter,
    required this.title,
    required this.onTap,
    this.onLongPress,
    this.selecting = false,
    this.selected = false,
    this.upNext = false,
    this.download,
    this.onDownload,
    this.onToggleRead,
    this.onToggleBookmark,
    this.onMarkPreviousRead,
    this.swipeRight = ChapterSwipeAction.toggleRead,
    this.swipeLeft = ChapterSwipeAction.toggleBookmark,
    this.estimate,
    this.dateText,
  });

  final ChapterRecord chapter;
  final String title;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selecting;
  final bool selected;
  final bool upNext;

  /// Null when no downloads package is wired: the row has no download button.
  final ChapterDownloadStatus? download;
  final VoidCallback? onDownload;
  final VoidCallback? onToggleRead;
  final VoidCallback? onToggleBookmark;

  /// What a swipe to the right and to the left do (Android's Library settings; the iPhone app's fixed pair by default).
  final ChapterSwipeAction swipeRight;
  final ChapterSwipeAction swipeLeft;

  /// "Mark previous as read", offered to VoiceOver as one of the row's actions.
  final VoidCallback? onMarkPreviousRead;

  /// "~6 min" at the reader's pace, for an unread chapter.
  final String? estimate;

  /// The upload date as the page formats it; [formatChapterDate] when null.
  final String Function(DateTime date)? dateText;

  /// The row's vertical inset in the list: a one-line chapter is 73 points tall, as on iOS 26.
  static const verticalInset = 14.5;

  List<(String, bool)> _parts(L10n l10n) => [
        if (chapter.dateUpload > 0) ((dateText ?? formatChapterDate)(DateTime.fromMillisecondsSinceEpoch(chapter.dateUpload)), false),
        if (ChapterList.progress(chapter, l10n: l10n) case final progress?) (progress, true),
        if (!chapter.read && estimate != null) (estimate!, false),
        if (chapter.scanlator case final s? when s.trim().isNotEmpty) (s.trim(), false),
      ];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    final accent = palette.readableAccent(card);
    final l10n = context.l10n;
    final parts = _parts(l10n);
    final caption = IosType.caption.copyWith(height: 16 / 12);
    final status = download;
    final row = Semantics(
      // iOS `AccessibilityText.chapter`: read state said out loud, the details, then the download state; selection
      // is the selected trait.
      label: spokenLabel(title: title, chapter: chapter, details: [for (final p in parts) p.$1], download: status, l10n: l10n),
      hint: selecting ? null : l10n.detailsChapterOpenHint,
      excludeSemantics: true,
      button: true,
      selected: selected,
      // iOS `chapterActions`: the menu's main actions, so they don't hide behind a long press.
      customSemanticsActions: {
        CustomSemanticsAction(label: chapter.read ? l10n.detailsMarkAsUnread : l10n.detailsMarkAsRead): ?onToggleRead,
        CustomSemanticsAction(label: chapter.bookmark ? l10n.readerRemoveBookmark : l10n.readerBookmark): ?onToggleBookmark,
        if (status != null) CustomSemanticsAction(label: downloadActionTitle(status, l10n: l10n)): ?onDownload,
        CustomSemanticsAction(label: l10n.detailsMarkPreviousAsRead): ?onMarkPreviousRead,
      },
      child: PressableRow(
        onTap: onTap,
        minHeight: 44 + 2 * verticalInset,
        // The inset-grouped row's leading inset: the layout margin (16, 20 on the large iPhones).
        padding: EdgeInsets.fromLTRB(NavBarMetrics.edgeOf(context), verticalInset, 15, verticalInset),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              if (selecting) ...[
                Icon(
                  selected ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                  size: 24,
                  color: selected ? palette.primary : palette.secondaryText,
                ),
                const SizedBox(width: Spacing.m),
              ],
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (chapter.bookmark) ...[
                          Icon(CupertinoIcons.bookmark_fill, size: 12, color: accent),
                          const SizedBox(width: 5),
                        ],
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: (chapter.read ? IosType.subheadline : IosType.subheadline.semibold)
                                .copyWith(color: chapter.read ? palette.secondaryText : palette.onSurface, height: 20 / 15),
                          ),
                        ),
                      ],
                    ),
                    if (parts.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Opacity(
                        opacity: chapter.read ? 0.75 : 1,
                        child: Text.rich(
                          TextSpan(children: [
                            for (var i = 0; i < parts.length; i++) ...[
                              if (i > 0)
                                TextSpan(text: '  •  ', style: TextStyle(color: palette.onSurface.withValues(alpha: 0.3))),
                              TextSpan(
                                text: parts[i].$1,
                                style: parts[i].$2
                                    ? TextStyle(color: accent, fontWeight: FontWeight.w600)
                                    : TextStyle(color: palette.secondaryText),
                              ),
                            ],
                          ]),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: caption,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              if (!selecting && download != null) DownloadButton(status: download!, onPressed: onDownload),
            ],
          ),
        ),
      ),
    );
    final body = onLongPress == null ? row : GestureDetector(onLongPress: onLongPress, child: row);
    // iOS keeps the swipe actions while selecting.
    RowSwipeAction? swipe(ChapterSwipeAction action) => switch (action) {
      ChapterSwipeAction.toggleRead when onToggleRead != null => RowSwipeAction(
        label: chapter.read ? l10n.detailsSwipeUnread : l10n.detailsSwipeRead,
        icon: chapter.read ? CupertinoIcons.eye_slash_fill : CupertinoIcons.eye_fill,
        color: const Color(0xFF007AFF),
        onTap: onToggleRead!,
      ),
      ChapterSwipeAction.toggleBookmark when onToggleBookmark != null => RowSwipeAction(
        label: chapter.bookmark ? l10n.detailsSwipeUnbookmark : l10n.readerBookmark,
        // iOS: `bookmark.slash.fill` when bookmarked, `bookmark.fill` otherwise.
        icon: CupertinoIcons.bookmark_fill,
        symbol: chapter.bookmark ? 'bookmark.slash.fill' : null,
        color: const Color(0xFFFF9500),
        onTap: onToggleBookmark!,
      ),
      // Android's Download swipe: starts, cancels or deletes by the chapter's state, as the download button does.
      ChapterSwipeAction.download when onDownload != null && status != null => RowSwipeAction(
        label: status.state == DownloadState.downloaded ? l10n.detailsDeleteDownload : l10n.detailsDownload,
        icon: status.state == DownloadState.downloaded ? CupertinoIcons.trash_fill : CupertinoIcons.arrow_down_circle_fill,
        color: status.state == DownloadState.downloaded ? const Color(0xFFFF3B30) : const Color(0xFF34C759),
        onTap: onDownload!,
      ),
      _ => null,
    };
    final leading = [?swipe(swipeRight)];
    final trailing = [?swipe(swipeLeft)];
    final swipeable = leading.isNotEmpty || trailing.isNotEmpty;
    final background = Color.alphaBlend(selected ? palette.primary.withValues(alpha: 0.14) : const Color(0x00000000), card);
    return Stack(
      children: [
        swipeable
            // iOS `swipeActions` on both edges: a short swipe leaves the button open to tap, a full one runs it.
            ? RowSwipeActions(
                key: ValueKey('chapter-${chapter.id}'),
                leading: leading,
                trailing: trailing,
                child: ColoredBox(color: background, child: body),
              )
            : ColoredBox(color: background, child: body),
        if (upNext && !selecting)
          Positioned(
            left: 5,
            top: 10,
            bottom: 10,
            child: IgnorePointer(
              child: Container(width: 3, decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder())),
            ),
          ),
      ],
    );
  }
}

/// What VoiceOver says for a chapter row (iOS `AccessibilityText.chapter`): "Chapter 12, unread, bookmarked, 3 pages
/// left, 12 Mar 2024, downloaded".
String spokenLabel({
  required String title,
  required ChapterRecord chapter,
  List<String> details = const [],
  ChapterDownloadStatus? download,
  L10n? l10n,
}) {
  final s = l10n ?? currentL10n();
  return [
    title,
    chapter.read ? s.detailsSpokenRead : s.detailsSpokenUnread,
    if (chapter.bookmark) s.detailsSpokenBookmarked,
    ...details,
    ?(download == null ? null : spokenDownload(download, l10n: s)),
  ].where((part) => part.isNotEmpty).join(', ');
}

/// The download state as VoiceOver says it (iOS `DownloadIndicator.spoken`), null when not downloaded.
String? spokenDownload(ChapterDownloadStatus status, {L10n? l10n}) {
  final s = l10n ?? currentL10n();
  return switch (status.state) {
    DownloadState.none => null,
    DownloadState.queued => s.detailsSpokenDownloadQueued,
    DownloadState.failed => s.detailsSpokenDownloadFailed,
    DownloadState.downloaded => s.detailsSpokenDownloaded,
    DownloadState.downloading => s.detailsSpokenDownloading((status.progress * 100).round()),
  };
}

/// The row's download action (iOS `DownloadIndicator.actionTitle`).
String downloadActionTitle(ChapterDownloadStatus status, {L10n? l10n}) {
  final s = l10n ?? currentL10n();
  return switch (status.state) {
    DownloadState.none || DownloadState.failed => s.detailsDownload,
    DownloadState.queued || DownloadState.downloading => s.detailsCancelDownload,
    DownloadState.downloaded => s.detailsDeleteDownload,
  };
}

/// The download button of a chapter row (iOS `DownloadButton`): an arrow, a spinner while queued, a progress ring
/// while downloading, a retry glyph on failure and a check once downloaded.
class DownloadButton extends StatelessWidget {
  const DownloadButton({super.key, required this.status, required this.onPressed});
  final ChapterDownloadStatus status;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final child = switch (status.state) {
      // `arrow.down.circle` at 22 points: 22 across, where the Cupertino glyph at 22 is 18.
      DownloadState.none => SfSymbol(
          'arrow.down.circle',
          size: 22,
          color: palette.onSurface.withValues(alpha: 0.4),
          placeholder: Icon(CupertinoIcons.arrow_down_circle, size: 22, color: palette.onSurface.withValues(alpha: 0.4)),
        ),
      DownloadState.queued => const CupertinoActivityIndicator(radius: 9),
      // A 20-point ring with the App Store's stop mark in the middle; the progress eases out over 0.25 s.
      DownloadState.downloading => TweenAnimationBuilder<double>(
          tween: Tween(end: status.progress.clamp(0.04, 1.0)),
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
          builder: (context, progress, _) => SizedBox(
            width: 20,
            height: 20,
            child: CustomPaint(painter: DownloadRingPainter(progress, palette.primary)),
          ),
        ),
      DownloadState.failed => const SfSymbol(
          'exclamationmark.circle.fill',
          size: 22,
          color: Color(0xFFFF3B30),
          placeholder: Icon(CupertinoIcons.exclamationmark_circle_fill, size: 22, color: Color(0xFFFF3B30)),
        ),
      DownloadState.downloaded => SfSymbol(
          'checkmark.circle.fill',
          size: 22,
          color: palette.primary,
          placeholder: Icon(CupertinoIcons.checkmark_circle_fill, size: 22, color: palette.primary),
        ),
    };
    return Semantics(
      button: true,
      label: switch (status.state) {
        DownloadState.none => context.l10n.detailsDownload,
        DownloadState.queued => context.l10n.detailsDownloadQueuedCancel,
        DownloadState.downloading => context.l10n.detailsDownloadingCancel,
        DownloadState.failed => context.l10n.detailsDownloadFailedRetry,
        DownloadState.downloaded => context.l10n.readerHandoffDownloaded,
      },
      hint: status.state == DownloadState.downloaded ? context.l10n.detailsDeletesDownloadHint : null,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: SizedBox(width: 36, height: 36, child: Center(child: child)),
      ),
    );
  }
}

/// iOS `DownloadButton`'s ring: a 2.5-point track at 20 % of [color], the progress from the top with round caps, and
/// a 7 x 7 stop square with 1.5-point corners in the centre. Like SwiftUI's `Circle().stroke`, the line is centred
/// on the circle that fills the box.
class DownloadRingPainter extends CustomPainter {
  const DownloadRingPainter(this.progress, this.color);
  final double progress;
  final Color color;

  static const stopSize = 7.0;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = color.withValues(alpha: 0.2);
    canvas.drawArc(rect, 0, 6.2832, false, track);
    canvas.drawArc(rect, -1.5708, 6.2832 * progress, false, track..color = color..strokeCap = StrokeCap.round);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: rect.center, width: stopSize, height: stopSize), const Radius.circular(1.5)),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(DownloadRingPainter old) => old.progress != progress || old.color != color;
}

/// J2K's chapter statuses: the upload date, then the scanlator.
List<String> chapterDetails(SourceChapter chapter) => [
      // In the reader's own time zone, as iOS formats dates.
      if (chapter.dateUpload > 0) formatChapterDate(DateTime.fromMillisecondsSinceEpoch(chapter.dateUpload)),
      if (chapter.scanlator case final s? when s.trim().isNotEmpty) s.trim(),
    ];

/// ICU select keys of the short month names ([L10n.libraryMonthShort]).
const _months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];

/// "Nov 30, 2026", the iOS medium date style in US English.
String formatChapterDate(DateTime date, {L10n? l10n}) {
  final s = l10n ?? currentL10n();
  return s.detailsDateMonthFirst(s.libraryMonthShort(_months[date.month - 1]), date.day, '${date.year}');
}

/// The iOS abbreviated date style (`date.formatted(date: .abbreviated, time: .omitted)`) for [locale]: month first
/// ("Dec 15, 2026") in the US and the few places that write it so, day first ("15 Dec 2026") elsewhere.
String formatChapterDateFor(DateTime date, Locale? locale, {L10n? l10n}) {
  final s = l10n ?? currentL10n();
  const monthFirst = {'US', 'CA', 'PH', 'FM', 'MH', 'PW', 'AS', 'GU', 'MP', 'PR', 'UM', 'VI'};
  final country = locale?.countryCode;
  if (country == null || monthFirst.contains(country)) return formatChapterDate(date, l10n: s);
  return s.detailsDateDayFirst(s.libraryMonthShort(_months[date.month - 1]), date.day, '${date.year}');
}
