/// Discover for Books (iOS `BookDiscoverSections`): trending light novels (AniList), trending books (Open Library) and
/// Project Gutenberg's popular books, as sections of the Books Browse list. A book opens its sheet with Find a copy;
/// a Gutenberg book opens its page with Add to library, since that is already a copy. A row that does not load says so
/// and the others stay.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../domain/novels/book_catalogs.dart';
import '../../../domain/novels/gutenberg.dart';
import 'book_catalog_client.dart';
import 'book_metadata_client.dart';
import 'book_publication_sheet.dart';
import 'book_sheet.dart';
import 'book_widgets.dart';
import '../../../l10n/l10n.dart';

sealed class ShelfState<T> {
  const ShelfState();
}

class ShelfLoading<T> extends ShelfState<T> {
  const ShelfLoading();
}

class ShelfLoaded<T> extends ShelfState<T> {
  const ShelfLoaded(this.items);
  final List<T> items;
}

class ShelfFailed<T> extends ShelfState<T> {
  const ShelfFailed(this.message);
  final String message;
}

class BookDiscoverState {
  const BookDiscoverState({
    this.lightNovels = const ShelfLoading(),
    this.books = const ShelfLoading(),
    this.gutenberg = const ShelfLoading(),
  });

  final ShelfState<CatalogBook> lightNovels;
  final ShelfState<CatalogBook> books;
  final ShelfState<BookEntry> gutenberg;

  BookDiscoverState copyWith({ShelfState<CatalogBook>? lightNovels, ShelfState<CatalogBook>? books, ShelfState<BookEntry>? gutenberg}) =>
      BookDiscoverState(lightNovels: lightNovels ?? this.lightNovels, books: books ?? this.books, gutenberg: gutenberg ?? this.gutenberg);
}

class BookDiscoverNotifier extends Notifier<BookDiscoverState> {
  bool _started = false;

  @override
  BookDiscoverState build() => const BookDiscoverState();

  Future<void> load() async {
    if (_started) return;
    _started = true;
    await Future.wait([_row(BookDiscoverRow.aniList), _row(BookDiscoverRow.openLibrary), _gutenberg()]);
  }

  Future<void> reload() {
    _started = false;
    state = const BookDiscoverState();
    return load();
  }

  Future<void> _row(BookDiscoverRow row) async {
    ShelfState<CatalogBook> shelf;
    try {
      shelf = ShelfLoaded(await ref.read(bookMetadataClientProvider).discover(row));
    } catch (e) {
      shelf = ShelfFailed('$e');
    }
    if (!ref.mounted) return;
    state = row == BookDiscoverRow.aniList ? state.copyWith(lightNovels: shelf) : state.copyWith(books: shelf);
  }

  Future<void> _gutenberg() async {
    ShelfState<BookEntry> shelf;
    try {
      final feed = await BookCatalogContext.gutenberg().client.feed(Gutenberg.popularUrl);
      shelf = ShelfLoaded([for (final e in Gutenberg.entries(feed).take(18)) BookEntry.gutenberg(e)]);
    } catch (e) {
      shelf = ShelfFailed(BookCatalogError.from(e).message);
    }
    if (!ref.mounted) return;
    state = state.copyWith(gutenberg: shelf);
  }
}

final bookDiscoverProvider = NotifierProvider<BookDiscoverNotifier, BookDiscoverState>(BookDiscoverNotifier.new);

/// iOS `BookDiscoverSections`: the three shelves, as sections of the Books Browse list (`NovelBrowseView`). There
/// is no search field: native Books Browse has none.
class BookDiscoverSections extends ConsumerStatefulWidget {
  const BookDiscoverSections({super.key});

  @override
  ConsumerState<BookDiscoverSections> createState() => _BookDiscoverSectionsState();
}

class _BookDiscoverSectionsState extends ConsumerState<BookDiscoverSections> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) ref.read(bookDiscoverProvider.notifier).load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(bookDiscoverProvider);
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _bookShelf(context, l10n.novelsBooksTrendingLightNovels, l10n.novelsBooksFromAniList, state.lightNovels),
        _bookShelf(context, l10n.novelsBooksTrendingBooks, l10n.novelsBooksFromOpenLibrary, state.books),
        _gutenbergShelf(context, state.gutenberg),
      ],
    );
  }

  Widget _shelf(BuildContext context, String title, String? footer, List<Widget> cells) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.l, 6), child: SectionHeaderText(title)),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(Spacing.l, 8, Spacing.l, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [for (final c in cells) Padding(padding: const EdgeInsets.only(right: 12), child: c)],
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.l, 0),
              child: Text(footer, style: IosType.footnote.copyWith(color: palette.secondaryText)),
            ),
        ],
      ),
    );
  }

  Widget _skeleton(BuildContext context, String title) {
    final palette = context.palette;
    return _shelf(context, title, null, [
      for (var i = 0; i < 5; i++)
        SizedBox(
          width: BookShelfCell.width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 2 / 3,
                child: DecoratedBox(decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(8))),
              ),
              const SizedBox(height: 6),
              Container(height: 10, color: palette.onSurface.withValues(alpha: 0.08)),
            ],
          ),
        ),
    ]);
  }

  // iOS: `Section(title) { Label("Didn't load: …") }`, a card with the warning in it.
  Widget _failed(BuildContext context, String title, String message) => GroupedSection(
        header: title,
        children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 12), child: BookWarning(context.l10n.novelsBooksDidntLoad(message))),
        ],
      );

  Widget _bookShelf(BuildContext context, String title, String footer, ShelfState<CatalogBook> state) => switch (state) {
        ShelfLoading() => _skeleton(context, title),
        ShelfLoaded(:final items) when items.isEmpty => const SizedBox.shrink(),
        ShelfLoaded(:final items) => _shelf(context, title, footer, [
            for (final book in items)
              BookShelfCell(
                title: book.title,
                subtitle: [if (book.authors.isNotEmpty) book.authors.first, if (book.year != null) '${book.year}'].join(' · '),
                coverUrl: book.coverUrl,
                onTap: () => showCatalogBookSheet(context, book),
              ),
          ]),
        ShelfFailed(:final message) => _failed(context, title, message),
      };

  Widget _gutenbergShelf(BuildContext context, ShelfState<BookEntry> state) {
    final title = context.l10n.novelsBooksPopularGutenberg;
    return switch (state) {
      ShelfLoading() => _skeleton(context, title),
      ShelfLoaded(:final items) when items.isEmpty => const SizedBox.shrink(),
      ShelfLoaded(:final items) => _shelf(context, title, context.l10n.novelsBooksGutenbergSubtitle, [
          for (final entry in items)
            BookShelfCell(
              title: entry.title,
              subtitle: entry.authorLine,
              coverUrl: entry.thumbnail,
              onTap: () => showBookPublicationSheet(context, entry: entry, context: BookCatalogContext.gutenberg()),
            ),
        ]),
      ShelfFailed() => const SizedBox.shrink(),
    };
  }
}
