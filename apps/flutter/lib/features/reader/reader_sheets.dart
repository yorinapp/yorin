/// The reader's menus and sheets as iOS has them: the reading mode menu, the chapter list sheet
/// (`ReaderChapterList`), J2K's long tap page actions (a confirmation dialog) and the page bookmark's note alert.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../data/settings/setting_keys.dart';
import '../../domain/manga.dart';
import '../../l10n/l10n.dart';
import '../details/chapter_row.dart';
import '../settings/settings_format.dart';
import '../settings/settings_providers.dart';
import 'page_bookmarks.dart';
import 'reader_args.dart';
import 'reader_chrome.dart';
import 'reader_controller.dart';
import 'reader_settings_sheet.dart';
import 'reading_mode.dart';
import '../../design/widgets/yorin_alert.dart';

/// The reading mode menu (iOS `Menu` of `Button(mode.title, systemImage:)`): every mode with its symbol.
List<YorinMenuEntry> readingModeMenuEntries(L10n l10n, ValueChanged<ReadingMode> onPick) => [
      for (final mode in ReadingMode.values)
        YorinMenuAction(
          label: mode.label(l10n),
          icon: readingModeIcon(mode),
          symbol: readingModeSymbol(mode).symbol,
          onTap: () => onPick(mode),
        ),
    ];

/// The chapter list (iOS `ReaderChapterList`) in a sheet at half height: newest first, the open chapter marked and
/// scrolled to, a bookmark button on each row. Completes with the index of the chapter picked.
Future<int?> showChapterListSheet(BuildContext context, ReaderArgs args, int current) =>
    Navigator.of(context, rootNavigator: true).push(ReaderSheetRoute<int>(
      builder: (context) => _ChapterList(args: args, current: current),
    ));

/// The chapter list on its own, for the iPad side panel's Chapters tab (iOS `ReaderSidePanel` shows the same
/// `ReaderChapterList`): [onPick] gets the index of the chapter tapped.
class ReaderChapterListView extends StatelessWidget {
  const ReaderChapterListView({super.key, required this.args, required this.current, required this.onPick});
  final ReaderArgs args;
  final int current;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) => _ChapterList(args: args, current: current, onPick: onPick);
}

class _ChapterList extends ConsumerStatefulWidget {
  const _ChapterList({required this.args, required this.current, this.onPick});
  final ReaderArgs args;
  final int current;

  /// Outside a sheet (the side panel): what a tap on a chapter does, instead of closing the sheet with it.
  final ValueChanged<int>? onPick;

  @override
  ConsumerState<_ChapterList> createState() => _ChapterListState();
}

class _ChapterListState extends ConsumerState<_ChapterList> {
  /// A row with its title, subtitle and separator, as iOS lays out the plain list.
  static const _rowHeight = 65.0;
  ScrollController? _scroll;
  ScrollController? _own;
  Map<String, ({bool read, bool bookmark})> _marks = const {};

  ReaderNotifier get _reader => ref.read(readerProvider(widget.args).notifier);

  @override
  void initState() {
    super.initState();
    _reader.chapterMarks().then((marks) {
      if (mounted) setState(() => _marks = marks);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final scroll = _scroll;
      if (scroll == null || !scroll.hasClients) return;
      final viewport = scroll.position.viewportDimension;
      final target = widget.current * _rowHeight - (viewport - _rowHeight) / 2;
      scroll.jumpTo(target.clamp(0, scroll.position.maxScrollExtent));
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The sheet's own controller, so the list grows and closes the sheet as on iOS; a controller of its own when
    // the list is not in a sheet.
    _scroll = ReaderSheetScroll.of(context) ?? (_own ??= ScrollController());
  }

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  Future<void> _toggle(int index) async {
    final chapter = widget.args.chapters[index];
    final next = await _reader.toggleBookmarkOf(chapter);
    if (next == null || !mounted) return;
    setState(() => _marks = {..._marks, chapter.url: (read: _marks[chapter.url]?.read ?? false, bookmark: next)});
  }

  @override
  Widget build(BuildContext context) {
    final chapters = widget.args.chapters;
    // iOS: a plain List on the theme's surface (the background tinted 7.5% toward the primary colour), which is also
    // the sheet's presentation background; separators inset 16 points on both sides, above the first row too.
    final background = context.palette.surface;
    final separator = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(height: 0.5, color: CupertinoColors.separator.resolveFrom(context)),
    );
    final pattern = ref.watch(stringSettingProvider(SettingKeys.dateFormat));
    final locale = View.of(context).platformDispatcher.locale;
    return ReaderSheetScaffold(
        title: context.l10n.readerShortcutChapters,
        background: background,
        handle: widget.onPick == null,
        scrollController: _scroll,
        child: ColoredBox(
          color: background,
          child: ListView.builder(
            controller: _scroll,
            padding: EdgeInsets.zero.plusBottomInset(context),
            itemCount: chapters.length,
            itemBuilder: (context, index) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (index == 0) separator,
                _row(context, index, pattern: pattern, locale: locale),
                separator,
              ],
            ),
          ),
        ),
    );
  }

  /// J2K's reader chapter subtitle (iOS `ReaderChapterList.subtitle`): the upload date in General › Date format
  /// (the system's abbreviated style when unset) and the scanlator, joined by bullets.
  static String _subtitle(SourceChapter chapter, String pattern, Locale locale) => [
        if (chapter.dateUpload > 0)
          switch (DateTime.fromMillisecondsSinceEpoch(chapter.dateUpload)) {
            final date when pattern.isEmpty => formatChapterDateFor(date, locale),
            final date => formattedDate(date, pattern),
          },
        if (chapter.scanlator case final s? when s.trim().isNotEmpty) s.trim(),
      ].join(' • ');

  Widget _row(BuildContext context, int index, {required String pattern, required Locale locale}) {
    final palette = context.palette;
    final chapter = widget.args.chapters[index];
    final current = index == widget.current;
    final marks = _marks[chapter.url];
    final bookmarked = current ? ref.watch(readerProvider(widget.args)).bookmarked : (marks?.bookmark ?? false);
    // J2K's chapter colour: the text colour, faded once read.
    final color = (marks?.read ?? false) && !current ? palette.onSurface.withValues(alpha: 0.45) : palette.onSurface;
    final subtitle = _subtitle(chapter, pattern, locale);
    // A full leading swipe toggles the bookmark (iOS `.swipeActions(edge: .leading, allowsFullSwipe: true)`).
    return Dismissible(
      key: ValueKey(('bookmark', chapter.url)),
      direction: DismissDirection.startToEnd,
      dismissThresholds: const {DismissDirection.startToEnd: 0.5},
      confirmDismiss: (_) async {
        await _toggle(index);
        return false;
      },
      background: ColoredBox(
        color: palette.primary,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: 22),
            // iOS: a Label, so the icon with its title under it.
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 2,
              children: [
                // SF `bookmark.slash` (CupertinoIcons has no slashed bookmark): the outline with a slash across it.
                Stack(alignment: Alignment.center, children: [
                  Icon(CupertinoIcons.bookmark, color: palette.onPrimary, size: 20),
                  if (bookmarked)
                    Transform.rotate(
                      angle: -0.785,
                      child: Container(width: 24, height: 1.6, color: palette.onPrimary),
                    ),
                ]),
                Text(
                  bookmarked ? context.l10n.readerRemoveBookmark : context.l10n.readerBookmark,
                  style: IosType.caption.medium.copyWith(color: palette.onPrimary),
                ),
              ],
            ),
          ),
        ),
      ),
      child: _rowBody(context, index, chapter, current, bookmarked, color, subtitle, palette),
    );
  }

  Widget _rowBody(
    BuildContext context,
    int index,
    SourceChapter chapter,
    bool current,
    bool bookmarked,
    Color color,
    String subtitle,
    Palette palette,
  ) {
    return ColoredBox(
      color: current ? palette.primary.withValues(alpha: 0.14) : palette.surface,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _rowHeight - 0.5),
        child: Row(children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onPick != null ? widget.onPick!(index) : Navigator.of(context).pop(index),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 0, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Row(spacing: 6, children: [
                      if (current) Icon(CupertinoIcons.book_fill, size: 14, color: palette.primary),
                      Flexible(
                        child: Text(
                          chapter.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: (current ? IosType.body.semibold.copyWith(fontStyle: FontStyle.italic) : IosType.body).copyWith(color: color),
                        ),
                      ),
                    ]),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosType.caption.copyWith(
                          color: color.withValues(alpha: color.a * 0.75),
                          fontStyle: current ? FontStyle.italic : null,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Semantics(
            button: true,
            label: bookmarked ? context.l10n.readerRemoveBookmark : context.l10n.readerBookmark,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _toggle(index),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 16, 0),
                child: SizedBox.square(
                  dimension: 36,
                  child: Icon(
                    bookmarked ? CupertinoIcons.bookmark_fill : CupertinoIcons.bookmark,
                    // iOS: an 18 pt semibold symbol.
                    size: 18,
                    weight: 600,
                    color: bookmarked ? palette.primary : palette.onSurface.withValues(alpha: 0.45),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// J2K's long tap page actions (iOS `ReaderCaptureLayer.pageActions`, a confirmation dialog titled "Page n"): what
/// can be done with the page pressed. Completes with the action's id.
/// J2K's long tap actions for a page (iOS `ReaderCaptureLayer.pageActions`): Select text, Bookmark page, Share page,
/// Save to Photos, Set as cover, Stylised screenshot, the social action ([socialTitle], Friends builds) and the long
/// screenshot from the page (the long strip) or of part of it (paged). Returns the action's id.
Future<String?> showPageActionsSheet(
  BuildContext context, {
  required int page,
  required bool webtoon,
  String? socialTitle,
}) =>
    showCupertinoModalPopup<String>(
      context: context,
      builder: (sheet) {
        // The page menu reads the same in every theme and accent: label-coloured actions.
        final label = CupertinoColors.label.resolveFrom(sheet);
        final l10n = sheet.l10n;
        Widget action(String id, String title) => CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(sheet, id),
              child: Text(title, style: TextStyle(color: label)),
            );
        return CupertinoActionSheet(
          title: Text(l10n.readerPageLabel(page + 1)),
          actions: [
            action('text', l10n.readerShortcutSelectText),
            action('bookmark', l10n.readerShortcutBookmarkPage),
            action('share', l10n.readerShortcutSharePage),
            action('save', l10n.readerPageActionSave),
            action('cover', l10n.readerPageActionSetCover),
            action('stylise', l10n.readerShortcutStylisedScreenshot),
            if (socialTitle != null) action('social', socialTitle),
            action('long', webtoon ? l10n.readerPageActionLongFromHere : l10n.readerPageActionCapturePart),
          ],
          cancelButton: CupertinoActionSheetAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(sheet),
            child: Text(l10n.commonCancel, style: TextStyle(color: label)),
          ),
        );
      },
    );

/// The note of a page bookmark (iOS `PageBookmarkLayer`'s alert); null when cancelled.
Future<String?> showBookmarkNoteDialog(BuildContext context, {required int page}) {
  final field = TextEditingController();
  return showCupertinoDialog<String>(
    context: context,
    builder: (dialog) => YorinAlertDialog(
      title: Text(dialog.l10n.readerBookmarkPageTitle(page + 1)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(dialog.l10n.readerBookmarkPageMessage),
          const SizedBox(height: 12),
          CupertinoTextField(controller: field, placeholder: dialog.l10n.readerBookmarkPageNote, maxLength: PageBookmark.noteLimit, autofocus: true),
        ],
      ),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(dialog.l10n.commonCancel)),
        CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(dialog, field.text.trim()), child: Text(dialog.l10n.commonSave)),
      ],
    ),
  ).whenComplete(field.dispose);
}
