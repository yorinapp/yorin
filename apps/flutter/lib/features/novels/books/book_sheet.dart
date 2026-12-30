/// A book of the catalogues (iOS `BookSheet`, `BookFindCopyView`): cover, blurb and ids, and Find a copy, which asks
/// Project Gutenberg, the book servers and the installed plugins for it.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../design/haptics.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../domain/novels/book_catalogs.dart';
import '../browse/novel_hub.dart';
import '../library/novel_components.dart';
import '../novels_routes.dart';
import 'book_find_copy_model.dart';
import 'book_widgets.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../l10n/l10n.dart';

Future<void> showCatalogBookSheet(BuildContext host, CatalogBook book) => showBookSheet<void>(
      host,
      title: host.l10n.novelsBooksSheetTitle,
      builder: (_) => BookSheet(book: book, outer: host),
    );

class BookSheet extends StatefulWidget {
  const BookSheet({super.key, required this.book, required this.outer});
  final CatalogBook book;
  final BuildContext outer;

  @override
  State<BookSheet> createState() => _BookSheetState();
}

class _BookSheetState extends State<BookSheet> {
  var _lookedOnce = false;

  @override
  void initState() {
    super.initState();
    // Find a copy starts 600 ms after the sheet opens (iOS: a sheet raised in the same beat as its parent is
    // dropped); the button then reads "Look again".
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (mounted && !_lookedOnce) _find();
    });
  }

  CatalogBook get _book => widget.book;

  Future<void> _find() async {
    setState(() => _lookedOnce = true);
    await showBookSheet<void>(
      context,
      title: context.l10n.novelsBooksFindCopy,
      mediumDetent: false,
      builder: (_) => BookFindCopyView(book: _book, onOpened: _close, outer: widget.outer),
    );
  }

  void _close() {
    if (mounted) Navigator.of(context).maybePop();
  }

  String? get _detailLine {
    final parts = [if (_book.year != null) '${_book.year}', if (_book.isbn != null) 'ISBN ${_book.isbn}'];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  String get _sources {
    final names = [
      if (_book.openLibrary != null) 'Open Library',
      if (_book.google != null) 'Google Books',
      if (_book.anilist != null) 'AniList',
    ];
    return names.isEmpty ? context.l10n.novelsBooksTheCatalogues : names.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20).plusBottomInset(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 110, child: BookCover(url: _book.coverUrl, title: _book.title)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_book.title, style: novelSerif(20).copyWith(fontWeight: FontWeight.w600, color: palette.onSurface)),
                    if (_book.authors.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(_book.authors.join(', '), style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                    ],
                    if (_detailLine != null) ...[
                      const SizedBox(height: 6),
                      Text(_detailLine!, style: IosType.caption.copyWith(color: palette.secondaryText)),
                    ],
                    if (_book.lightNovel) ...[
                      const SizedBox(height: 6),
                      BookPill(context.l10n.novelsBooksLightNovel),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          BookAccentButton(label: _lookedOnce ? context.l10n.novelsBooksLookAgain : context.l10n.novelsBooksFindCopy, icon: CupertinoIcons.search, onPressed: _find),
          if (_book.description != null) ...[
            const SizedBox(height: 16),
            Text(_book.description!, style: IosType.body.copyWith(color: palette.secondaryText)),
          ],
          const SizedBox(height: 16),
          Text(
            context.l10n.novelsBooksDetailsFrom(_sources),
            style: IosType.footnote.copyWith(color: palette.secondaryText),
          ),
        ],
      ),
    );
  }
}

/// The places asked for a copy, each with what it found; Add puts the copy in the library.
class BookFindCopyView extends ConsumerStatefulWidget {
  const BookFindCopyView({super.key, required this.book, required this.onOpened, required this.outer});
  final CatalogBook book;
  final VoidCallback onOpened;
  final BuildContext outer;

  @override
  ConsumerState<BookFindCopyView> createState() => _BookFindCopyViewState();
}

class _BookFindCopyViewState extends ConsumerState<BookFindCopyView> {
  late final BookFindCopyModel _model = BookFindCopyModel(widget.book)..addListener(_changed);

  @override
  void initState() {
    super.initState();
    _model.start(ref);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _model
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  Future<void> _passCheck(CopyPlace place, Uri url) async {
    await openNovelWebPage(ref, url, check: true);
    if (mounted) await _model.retry(place, ref);
  }

  void _open(int id) {
    final outer = widget.outer;
    Navigator.of(context).pop();
    widget.onOpened();
    if (outer.mounted) pushNovelDetails(outer, id);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final book = widget.book;
    return ListView(
      padding: EdgeInsets.only(top: Spacing.m, bottom: MediaQuery.paddingOf(context).bottom + Spacing.xl),
      children: [
        GroupedSection(children: [
          Padding(
            padding: const EdgeInsets.all(Spacing.l),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(book.title, style: IosType.headline.copyWith(color: palette.onSurface)),
                if (book.authors.isNotEmpty) Text(book.authors.join(', '), style: IosType.subheadline.copyWith(color: palette.secondaryText)),
              ],
            ),
          ),
        ]),
        for (final place in _model.places)
          GroupedSection(
            header: place.name,
            children: _placeRows(place),
          ),
        if (_model.addError != null)
          Padding(padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.l), child: BookWarning(_model.addError!)),
        if (_model.finished && _model.copies.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.l),
            child: Text(
              context.l10n.novelsBooksNoCopyFound,
              style: IosType.footnote.copyWith(color: palette.secondaryText),
            ),
          ),
      ],
    );
  }

  Widget _status(BuildContext context, String title, String message, List<Widget> actions) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.all(Spacing.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
          const SizedBox(height: 4),
          Text(message, style: IosType.footnote.copyWith(color: palette.secondaryText)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: actions),
        ],
      ),
    );
  }

  Widget _small(BuildContext context, String label, VoidCallback onTap) => CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        minimumSize: const Size(44, 32),
        color: context.palette.onSurface.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        onPressed: onTap,
        child: Text(label, style: IosType.footnote.semibold.copyWith(color: context.novelsAccentText)),
      );

  List<Widget> _placeRows(CopyPlace place) {
    final palette = context.palette;
    final state = _model.states[place.id];
    switch (state) {
      case null || PlaceSearching():
        return [
          SizedBox(
            height: 44,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
              child: Row(children: [
                const CupertinoActivityIndicator(radius: 8),
                const SizedBox(width: 10),
                Text(context.l10n.novelsBooksLooking, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
              ]),
            ),
          ),
        ];
      case PlaceFailed(:final message):
        return [
          Padding(padding: const EdgeInsets.all(Spacing.l), child: BookWarning(message)),
        ];
      case PlaceCheck(:final message, :final url):
        return [
          _status(context, context.l10n.novelsBooksNeedsCheck(place.name), message, [
            _small(context, context.l10n.novelsBooksPassCheck, () => _passCheck(place, url)),
            _small(context, context.l10n.novelsBooksTryAgain, () => _model.retry(place, ref)),
          ]),
        ];
      case PlaceBlocked(:final message, :final url):
        return [
          _status(context, context.l10n.novelsBooksRefused(place.name), message, [
            _small(context, context.l10n.novelsBooksTryAgain, () => _model.retry(place, ref)),
            if (url != null) _small(context, context.l10n.novelsBooksOpenInBrowser, () => launchUrl(url, mode: LaunchMode.externalApplication)),
          ]),
        ];
      case PlaceFound(:final copies):
        if (copies.isEmpty) {
          return [
            SizedBox(
              height: 44,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(context.l10n.novelsBooksNoCopyHere, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                ),
              ),
            ),
          ];
        }
        return [for (final copy in copies) _row(copy)];
    }
  }

  Widget _row(BookCopy copy) {
    final palette = context.palette;
    final detail = [if (copy.authors.isNotEmpty) copy.authors.join(', '), if (copy.format != null) copy.format!].join(' · ');
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 8),
        child: Row(
          children: [
            SizedBox(width: 40, child: BookCover(url: copy.cover, title: copy.title, radius: 4)),
            const SizedBox(width: Spacing.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(copy.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                  if (detail.isNotEmpty)
                    Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: palette.secondaryText)),
                ],
              ),
            ),
            const SizedBox(width: Spacing.s),
            _action(copy),
          ],
        ),
      ),
    );
  }

  Widget _action(BookCopy copy) {
    final id = copy.novelId;
    if (id != null) return _small(context, context.l10n.novelsBooksOpen, () => _open(id));
    if (_model.adding == copy.id) return const SizedBox(width: 44, height: 44, child: CupertinoActivityIndicator());
    return NovelCapsuleButton(
      title: context.l10n.novelsBooksAdd,
      onPressed: !copy.canAdd || _model.adding != null
          ? null
          : () async {
              if (await _model.add(copy, ref) != null) Haptics.play(HapticEvent.success);
            },
    );
  }
}
