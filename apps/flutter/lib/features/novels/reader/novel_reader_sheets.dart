/// The reader's sheets (iOS `NovelReaderSheets`): Contents, Bookmarks and Highlights of the open book, and the search
/// in the book (results grouped by chapter, each with the match in context).
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/search_field.dart';
import '../../../domain/novels/novel_book_search.dart';
import '../../../domain/novels/novel_contents.dart';
import '../../sources/sheet_frame.dart';
import '../details/novel_contents_rows.dart';
import '../library/novel_components.dart';
import 'novel_annotations.dart';
import 'novel_reader_model.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../l10n/l10n.dart';

/// The four highlight colours of the shared reader (0 yellow, 1 green, 2 blue, 3 pink).
abstract final class NovelHighlightColour {
  static const _colours = [Color(0xFFF2D15B), Color(0xFF6FCF97), Color(0xFF6FB1F2), Color(0xFFF29BC2)];
  static const _names = ['yellow', 'green', 'blue', 'pink'];

  static Color colour(int index) => _colours[index.clamp(0, 3)];
  static String name(int index) => _names[index.clamp(0, 3)];
}

/// Shows the Contents, Bookmarks and Highlights sheet over the reader. It closes when [NovelReaderModel.sheet] is
/// cleared by a row that opens something.
Future<void> showNovelReaderSheet(BuildContext context, NovelReaderModel model) async {
  await showCupertinoModalPopup<void>(
    context: context,
    barrierColor: const Color(0x66000000),
    builder: (sheet) => ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        if (model.sheet == null) {
          // A row opened a chapter: close from the next frame.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (sheet.mounted && Navigator.of(sheet).canPop()) Navigator.of(sheet).pop();
          });
        }
        return SheetFrame(
          title: model.novel?.title ?? context.l10n.novelsReaderContents,
          heightFactor: 0.85,
          child: _ReaderSheetBody(model: model),
        );
      },
    ),
  );
  model.closeSheet();
}

class _ReaderSheetBody extends StatefulWidget {
  const _ReaderSheetBody({required this.model});
  final NovelReaderModel model;

  @override
  State<_ReaderSheetBody> createState() => _ReaderSheetBodyState();
}

class _ReaderSheetBodyState extends State<_ReaderSheetBody> {
  final _folded = <String>{};
  final _query = TextEditingController();
  final _scroll = ScrollController();

  NovelReaderModel get model => widget.model;

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String? get _currentRowId {
    final id = model.chapter?.id;
    if (id == null) return null;
    return model.isBook ? NovelContents.nodeFor(id, model.contentsTree)?.id : 'c$id';
  }

  List<NovelContentsRow> get _rows => model.isBook
      ? NovelContentsRows.book(model.contentsTree, folded: _folded, query: _query.text, wordsPerMinute: model.wordsPerMinute)
      : NovelContentsRows.web(model.chapters,
          folded: const {}, query: _query.text, newestFirst: false, filter: NovelChapterFilter.all);

  @override
  Widget build(BuildContext context) {
    final tab = model.sheet ?? NovelReaderTab.contents;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.s, Spacing.l, Spacing.s),
          child: SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<NovelReaderTab>(
              groupValue: tab,
              children: {for (final t in NovelReaderTab.values) t: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(t.title(context.l10n)))},
              onValueChanged: (t) {
                if (t != null) model.openSheet(t);
              },
            ),
          ),
        ),
        Expanded(
          child: switch (tab) {
            NovelReaderTab.contents => _contents(context),
            NovelReaderTab.bookmarks => _bookmarks(context),
            NovelReaderTab.highlights => _highlights(context),
          },
        ),
      ],
    );
  }

  // MARK: Contents

  Widget _contents(BuildContext context) {
    final rows = _rows;
    final current = _currentRowId;
    return Column(
      children: [
        SearchFieldRow(controller: _query, placeholder: context.l10n.novelsReaderSearchContents, onChanged: (_) => setState(() {})),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    _query.text.isEmpty ? context.l10n.novelsReaderNoContents : context.l10n.novelsReaderNoChaptersMatch,
                    style: IosType.body.copyWith(color: context.novelsMuted),
                  ),
                )
              : ListView.builder(
                  controller: _scroll,
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final row = rows[i];
                    return PressableRow(
                      padding: EdgeInsets.zero,
                      minHeight: 44,
                      onTap: () {
                        if (row.chapterId != null) {
                          model.openChapterById(row.chapterId!);
                        } else if (row.foldable) {
                          _toggle(row);
                        }
                      },
                      child: NovelContentsRowView(row: row, isCurrent: row.id == current, onFold: () => _toggle(row)),
                    );
                  },
                ),
        ),
      ],
    );
  }

  void _toggle(NovelContentsRow row) => setState(() => _folded.contains(row.id) ? _folded.remove(row.id) : _folded.add(row.id));

  // MARK: Bookmarks and highlights

  List<NovelAnnotation> _ordered(List<NovelAnnotation> list) {
    int position(NovelAnnotation a) {
      final at = model.chapters.indexWhere((c) => c.url == a.chapterUrl);
      return at < 0 ? 1 << 30 : at;
    }

    return [...list]..sort((a, b) => position(a) != position(b) ? position(a).compareTo(position(b)) : a.createdAt.compareTo(b.createdAt));
  }

  Widget _meta(BuildContext context, NovelAnnotation a) => Text(
        '${model.chapterName(a.chapterUrl)} · ${NovelContentsRows.dateText(a.createdAt)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: IosType.caption.copyWith(color: context.novelsMuted),
      );

  Widget _dismissible(NovelAnnotation a, Widget child) => Dismissible(
        key: ValueKey('a${a.id}'),
        direction: DismissDirection.endToStart,
        background: Container(
          color: const Color(0xFFE5483D),
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          child: const Icon(CupertinoIcons.delete, color: Color(0xFFFFFFFF)),
        ),
        onDismissed: (_) => model.deleteAnnotation(a),
        child: child,
      );

  Widget _empty(BuildContext context, String title, String detail) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: Spacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: IosType.headline.copyWith(color: context.palette.onSurface)),
            const SizedBox(height: 6),
            Text(detail, textAlign: TextAlign.center, style: IosType.footnote.copyWith(color: context.novelsMuted)),
          ],
        ),
      );

  Widget _bookmarks(BuildContext context) {
    final palette = context.palette;
    final notes = _ordered([for (final a in model.annotations) if (a.kind == NovelAnnotationKind.bookmark) a]);
    final wholeChapters = [for (final c in model.chapters) if (c.bookmark) c];
    if (notes.isEmpty && wholeChapters.isEmpty) {
      return Align(
        alignment: Alignment.topCenter,
        child: _empty(context, context.l10n.novelsReaderNoBookmarks, context.l10n.novelsReaderNoBookmarksDetail),
      );
    }
    return ListView(
      children: [
        for (final a in notes)
          _dismissible(
            a,
            PressableRow(
              onTap: () => model.openAnnotation(a),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    a.text.isEmpty ? model.chapterName(a.chapterUrl) : a.text,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.body.copyWith(color: palette.onSurface, fontFamily: 'serif'),
                  ),
                  const SizedBox(height: 3),
                  _meta(context, a),
                ],
              ),
            ),
          ),
        // Chapters bookmarked as a whole (the chapter list's bookmark) keep working as they did.
        for (final c in wholeChapters)
          PressableRow(
            onTap: () {
              if (c.id != null) model.openChapterById(c.id!);
            },
            child: Row(
              children: [
                Icon(CupertinoIcons.bookmark_fill, size: 16, color: palette.onSurface),
                const SizedBox(width: 10),
                Expanded(child: Text(c.name, style: IosType.body.copyWith(color: palette.onSurface))),
              ],
            ),
          ),
      ],
    );
  }

  Widget _highlights(BuildContext context) {
    final palette = context.palette;
    final list = _ordered([for (final a in model.annotations) if (a.kind == NovelAnnotationKind.highlight) a]);
    if (list.isEmpty) {
      return Align(
        alignment: Alignment.topCenter,
        child: _empty(context, context.l10n.novelsReaderNoHighlights, context.l10n.novelsReaderNoHighlightsDetail),
      );
    }
    return ListView(
      children: [
        for (final a in list)
          _dismissible(
            a,
            Semantics(
              label: context.l10n.novelsReaderHighlightLabel(NovelHighlightColour.name(a.color), a.text),
              child: PressableRow(
                onTap: () => model.openAnnotation(a),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(width: 4, decoration: BoxDecoration(color: NovelHighlightColour.colour(a.color), borderRadius: BorderRadius.circular(2))),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(a.text, maxLines: 4, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface, fontFamily: 'serif')),
                            if (a.note.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(CupertinoIcons.doc_text, size: 13, color: palette.secondaryText),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(a.note, maxLines: 3, overflow: TextOverflow.ellipsis, style: IosType.footnote.copyWith(color: palette.secondaryText)),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 4),
                            _meta(context, a),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Search in the book: results grouped by chapter, each with the match in context. A book searches every chapter, a
/// web novel the downloaded ones and the open one (it says so).
Future<void> showNovelSearchSheet(BuildContext context, NovelReaderModel model) async {
  await showCupertinoModalPopup<void>(
    context: context,
    barrierColor: const Color(0x66000000),
    builder: (sheet) => ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        if (!model.searchOpen) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (sheet.mounted && Navigator.of(sheet).canPop()) Navigator.of(sheet).pop();
          });
        }
        return SheetFrame(title: context.l10n.novelsReaderSearch, child: _SearchBody(model: model));
      },
    ),
  );
  if (model.searchOpen) model.closeSearchSheet();
}

class _SearchBody extends StatefulWidget {
  const _SearchBody({required this.model});
  final NovelReaderModel model;

  @override
  State<_SearchBody> createState() => _SearchBodyState();
}

class _SearchBodyState extends State<_SearchBody> {
  late final TextEditingController _controller = TextEditingController(text: widget.model.query);
  Timer? _debounce;

  NovelReaderModel get model => widget.model;

  @override
  void initState() {
    super.initState();
    if (NovelBookSearch.isValid(model.query) && model.results.isEmpty && !model.searching) model.searchChanged(model.query);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _changed(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), () => model.searchChanged(text));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final muted = context.novelsMuted;
    final l10n = context.l10n;
    final status = !NovelBookSearch.isValid(_controller.text)
        ? l10n.novelsReaderSearchMinChars(NovelBookSearch.minQuery)
        : model.searching
            ? l10n.novelsReaderSearchingProgress(model.searchDone, model.searchTotal)
            : model.results.isEmpty
                ? l10n.novelsReaderNoMatchesSearched
                : null;
    return Column(
      children: [
        SearchFieldRow(controller: _controller, placeholder: l10n.novelsReaderSearchInBook, onChanged: _changed, onSubmitted: model.searchChanged),
        Expanded(
          child: ListView(
            children: [
              if (status != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s).plusBottomInset(context),
                  child: Row(
                    children: [
                      if (model.searching && NovelBookSearch.isValid(_controller.text)) ...[
                        const CupertinoActivityIndicator(),
                        const SizedBox(width: 10),
                      ],
                      Expanded(child: Text(status, style: IosType.body.copyWith(color: muted))),
                    ],
                  ),
                ),
              if (model.searchFailed > 0 && !model.searching)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
                  child: Text(l10n.novelsReaderSearchFailed(model.searchFailed), style: IosType.footnote.copyWith(color: muted)),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.xs, Spacing.l, Spacing.m),
                child: Text(model.searchScope, style: IosType.footnote.copyWith(color: muted)),
              ),
              for (final result in model.results)
                GroupedSection(
                  header: result.name,
                  children: [
                    for (final hit in result.hits)
                      PressableRow(
                        onTap: () => model.pick(hit, result.chapterId),
                        child: Semantics(
                          label: '${hit.before}${hit.hit}${hit.after}',
                          excludeSemantics: true,
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(text: hit.before),
                                TextSpan(text: hit.hit, style: TextStyle(fontWeight: FontWeight.w700, color: context.novelsAccentText)),
                                TextSpan(text: hit.after),
                              ],
                            ),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: IosType.subheadline.copyWith(color: palette.onSurface, fontFamily: 'serif'),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}
