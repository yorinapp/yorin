/// A book of a catalog (iOS `BookPublicationSheet`): cover, title, authors, summary, and Add to library (the EPUB, else
/// the PDF).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/providers.dart';
import '../../../design/theme.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../domain/novels/gutenberg.dart';
import '../../../domain/novels/opds.dart';
import '../library/novel_components.dart';
import '../novels_routes.dart';
import 'book_catalog_client.dart';
import 'book_import.dart';
import 'book_widgets.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../l10n/l10n.dart';

Future<void> showBookPublicationSheet(BuildContext host, {required BookEntry entry, required BookCatalogContext context}) =>
    showBookSheet<void>(
      host,
      title: host.l10n.novelsBooksSheetTitle,
      builder: (_) => BookPublicationSheet(entry: entry, context: context, outer: host),
    );

class BookPublicationSheet extends ConsumerStatefulWidget {
  const BookPublicationSheet({super.key, required this.entry, required this.context, required this.outer});
  final BookEntry entry;
  final BookCatalogContext context;

  /// The context of the screen under the sheet, which navigates when a book opens.
  final BuildContext outer;

  @override
  ConsumerState<BookPublicationSheet> createState() => _BookPublicationSheetState();
}

enum _Detail { loading, ready, failed }

class _BookPublicationSheetState extends ConsumerState<BookPublicationSheet> {
  late final BookEntry _entry = widget.entry;
  var _detail = _Detail.ready;
  String? _detailError;
  var _working = false;
  String? _addError;
  int? _novelId;
  double? _fraction;

  BookCatalogContext get _catalog => widget.context;

  @override
  void initState() {
    super.initState();
    if (_entry.publication == null) _detail = _Detail.loading;
    _load();
  }

  Future<void> _load() async {
    final number = _entry.gutenbergNumber;
    if (number != null && _entry.publication == null) {
      try {
        final feed = await _catalog.client.feed(Gutenberg.detailUrl(number));
        if (feed.publications.isEmpty) {
          _set(() {
            _detail = _Detail.failed;
            _detailError = context.l10n.novelsBooksGutenbergNoFile;
          });
        } else {
          final publication = feed.publications.first;
          _set(() {
            _entry.publication = publication;
            final blurb = publication.summary == null ? null : Gutenberg.summary(publication.summary!);
            _entry.summary = blurb ?? _entry.summary;
            if (publication.authors.isNotEmpty) _entry.authors = [for (final a in publication.authors) Gutenberg.displayName(a)];
            _detail = _Detail.ready;
          });
        }
      } catch (e) {
        _set(() {
          _detail = _Detail.failed;
          _detailError = BookCatalogError.from(e).message;
        });
      }
    }
    final stored = ref.read(novelRepositoryProvider).bySource(_catalog.sourceId, _entry.id);
    _set(() => _novelId = stored?.id);
  }

  void _set(VoidCallback f) {
    if (mounted) setState(f);
  }

  Future<void> _add() async {
    final choice = _entry.choice;
    if (choice == null || _working) return;
    setState(() {
      _working = true;
      _addError = null;
      _fraction = null;
    });
    try {
      final imported = await ref.read(bookImportProvider).add(
            entry: _entry,
            choice: choice,
            context: _catalog,
            progress: (received, total) {
              if (total != null && total > 0) _set(() => _fraction = received / total);
            },
          );
      HapticFeedback.mediumImpact();
      _set(() {
        _novelId = imported.novelId;
        _working = false;
      });
    } catch (e) {
      _set(() {
        _addError = BookCatalogError.from(e).message;
        _working = false;
      });
    }
  }

  void _openBook(int id) {
    final outer = widget.outer;
    Navigator.of(context).pop();
    if (outer.mounted) pushNovelDetails(outer, id);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final choice = _entry.choice;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20).plusBottomInset(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 110, child: BookCover(url: _entry.cover ?? _entry.thumbnail, title: _entry.title, client: _catalog.client)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_entry.title, style: novelSerif(20).copyWith(fontWeight: FontWeight.w600, color: palette.onSurface)),
                    if (_entry.authorLine.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(_entry.authorLine, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                    ],
                    const SizedBox(height: 6),
                    switch (_detail) {
                      _Detail.loading => const CupertinoActivityIndicator(radius: 8),
                      _Detail.failed => const SizedBox.shrink(),
                      _Detail.ready => choice != null
                          ? Align(alignment: Alignment.centerLeft, child: BookPill(choice.format == OpdsBookFormat.epub ? 'EPUB' : 'PDF'))
                          : Text(context.l10n.novelsBooksNoEpubPdfShort, style: IosType.caption.copyWith(color: palette.secondaryText)),
                    },
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_novelId != null) ...[
            BookAccentButton(label: context.l10n.novelsBooksOpen, icon: CupertinoIcons.book_fill, onPressed: () => _openBook(_novelId!)),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(CupertinoIcons.check_mark_circled_solid, size: 14, color: palette.secondaryText),
                const SizedBox(width: 6),
                Text(context.l10n.novelsBooksInLibrary, style: IosType.footnote.copyWith(color: palette.secondaryText)),
              ],
            ),
          ] else
            BookAccentButton(
              label: _working
                  ? (_fraction == null ? context.l10n.novelsBooksDownloading : context.l10n.novelsBooksDownloadingPercent((_fraction! * 100).round()))
                  : context.l10n.novelsBooksAddToLibrary,
              icon: CupertinoIcons.add,
              busy: _working,
              onPressed: choice == null ? null : _add,
            ),
          if (_addError != null) ...[const SizedBox(height: 8), BookWarning(_addError!)],
          if (_entry.summary != null) ...[
            const SizedBox(height: 16),
            Text(_entry.summary!, style: IosType.body.copyWith(color: palette.secondaryText)),
          ],
          if (_detail == _Detail.failed && _detailError != null) ...[const SizedBox(height: 16), BookWarning(_detailError!)],
          const SizedBox(height: 16),
          Text(context.l10n.novelsBooksFrom(_catalog.name), style: IosType.footnote.copyWith(color: palette.secondaryText)),
        ],
      ),
    );
  }
}
