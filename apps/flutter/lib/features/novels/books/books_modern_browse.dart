/// Modern Browse in Books: shelves from the installed novel sources (Popular, Latest), Project Gutenberg's popular
/// books and one shelf per saved OPDS server, in the order Customize Browse keeps. The ids are `books_popular`,
/// `books_latest`, `books_gutenberg` and `books_opds:<server source id>`.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../domain/novels/gutenberg.dart';
import '../../browse/modern_shelves.dart' show ModernSectionHeader;
import '../../settings/browse_layout.dart' show BrowseSectionEntry, BrowseSourceInfo;
import '../../../sources/novel/novel_models.dart' show NovelItem;
import '../../../sources/novel/novel_repo.dart' show InstalledNovelPlugin;
import '../browse/novel_hub.dart';
import '../browse/novel_source_browse.dart' show openNovelFromListing;
import '../novels_routes.dart';
import 'book_catalog_client.dart';
import 'book_publication_sheet.dart';
import 'book_servers.dart';
import 'book_widgets.dart';
import '../../../l10n/l10n.dart';

abstract final class BooksSection {
  static const popular = 'books_popular';
  static const latest = 'books_latest';
  static const gutenberg = 'books_gutenberg';
  static const opdsPrefix = 'books_opds:';

  static int? opdsId(String id) => id.startsWith(opdsPrefix) ? int.tryParse(id.substring(opdsPrefix.length)) : null;
}

/// The first installed, visible novel source: the one the Popular and Latest shelves read.
final booksShelfSourceProvider = Provider<InstalledNovelPlugin?>((ref) {
  final hidden = ref.watch(novelHiddenSourcesProvider);
  return ref.watch(novelInstalledSortedProvider).where((p) => !hidden.contains(p.id)).firstOrNull;
});

/// The sections Customize Browse lists for Books.
final booksBrowseEntriesProvider = Provider<List<BrowseSectionEntry>>((ref) {
  final source = ref.watch(booksShelfSourceProvider);
  final servers = ref.watch(bookServerStoreProvider).servers;
  final l10n = currentL10n();
  return [
    if (source != null) ...[
      BrowseSectionEntry(id: BooksSection.popular, title: l10n.novelsBooksPopularOn(source.name), icon: CupertinoIcons.star, isShelf: true),
      BrowseSectionEntry(id: BooksSection.latest, title: l10n.novelsBooksLatestOn(source.name), icon: CupertinoIcons.clock, isShelf: true),
    ],
    BrowseSectionEntry(
      id: BooksSection.gutenberg,
      title: l10n.novelsBooksPopularGutenberg,
      icon: CupertinoIcons.book_fill,
      isShelf: true,
    ),
    for (final s in servers)
      BrowseSectionEntry(id: '${BooksSection.opdsPrefix}${s.sourceId}', title: s.name, icon: CupertinoIcons.cloud, isShelf: true),
  ];
});

/// The novel sources a Books pin or the all-sources grid can open.
final booksPinSourcesProvider = Provider<List<BrowseSourceInfo>>((ref) {
  final hidden = ref.watch(novelHiddenSourcesProvider);
  return [
    for (final p in ref.watch(novelInstalledSortedProvider))
      if (!hidden.contains(p.id)) BrowseSourceInfo(id: '${p.id}', name: p.name),
  ];
});

typedef _NovelShelfKey = ({int source, bool latest});

final _novelShelfProvider = FutureProvider.autoDispose.family<List<_ShelfBook>, _NovelShelfKey>((ref, key) async {
  final plugin = await ref.read(novelHubProvider).plugin(key.source);
  final items = await plugin.popularNovels(1, showLatest: key.latest);
  return [for (final i in items.take(18)) _ShelfBook(title: i.name, subtitle: '', cover: i.cover, item: i)];
});

final _gutenbergShelfProvider = FutureProvider.autoDispose<List<BookEntry>>((ref) async {
  final feed = await BookCatalogContext.gutenberg().client.feed(Gutenberg.popularUrl);
  return [for (final e in Gutenberg.entries(feed).take(18)) BookEntry.gutenberg(e)];
});

final _opdsShelfProvider = FutureProvider.autoDispose.family<List<BookEntry>, int>((ref, sourceId) async {
  final store = ref.read(bookServerStoreProvider.notifier);
  final server = store.server(sourceId);
  if (server == null) return const [];
  final client = store.clientFor(server);
  final feed = await client.feed(client.startUrl);
  final publications = feed.publications.isNotEmpty ? feed.publications : [for (final g in feed.groups) ...g.publications];
  return [for (final p in publications.take(18)) BookEntry.publication(p)];
});

class _ShelfBook {
  const _ShelfBook({required this.title, required this.subtitle, required this.cover, this.item});
  final String title;
  final String subtitle;
  final String? cover;
  final Object? item;
}

/// One Books section of Modern Browse.
class BooksModernSection extends ConsumerWidget {
  const BooksModernSection({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    switch (id) {
      case BooksSection.popular:
      case BooksSection.latest:
        final source = ref.watch(booksShelfSourceProvider);
        if (source == null) return const SizedBox.shrink();
        final latest = id == BooksSection.latest;
        final key = (source: source.id, latest: latest);
        return _Shelf<_ShelfBook>(
          title: latest ? context.l10n.novelsBooksLatestOn(source.name) : context.l10n.novelsBooksPopularOn(source.name),
          state: ref.watch(_novelShelfProvider(key)),
          onRetry: () => ref.invalidate(_novelShelfProvider(key)),
          onSeeAll: () => pushNovelPage(context, NovelRoutes.source(source.id)),
          cell: (book) => BookShelfCell(
            title: book.title,
            subtitle: book.subtitle,
            coverUrl: book.cover,
            onTap: () {
              final item = book.item;
              if (item is! NovelItem) return;
              final novelId = openNovelFromListing(ref, item, source.id);
              if (novelId != null) pushNovelDetails(context, novelId);
            },
          ),
        );
      case BooksSection.gutenberg:
        final catalog = BookCatalogContext.gutenberg();
        return _Shelf<BookEntry>(
          title: context.l10n.novelsBooksPopularGutenberg,
          caption: context.l10n.novelsBooksGutenbergSubtitle,
          state: ref.watch(_gutenbergShelfProvider),
          onRetry: () => ref.invalidate(_gutenbergShelfProvider),
          onSeeAll: () => pushNovelPage(context, NovelRoutes.gutenberg),
          cell: (entry) => _entryCell(context, entry, catalog),
        );
      default:
        final sourceId = BooksSection.opdsId(id);
        if (sourceId == null) return const SizedBox.shrink();
        final store = ref.watch(bookServerStoreProvider);
        final server = store.servers.where((s) => s.sourceId == sourceId).firstOrNull;
        if (server == null) return const SizedBox.shrink();
        final catalog = BookCatalogContext(
          sourceId: sourceId,
          name: server.name,
          client: ref.read(bookServerStoreProvider.notifier).clientFor(server),
        );
        return _Shelf<BookEntry>(
          title: server.name,
          caption: server.preset.title,
          state: ref.watch(_opdsShelfProvider(sourceId)),
          onRetry: () => ref.invalidate(_opdsShelfProvider(sourceId)),
          onSeeAll: () => pushNovelPage(context, NovelRoutes.bookServer(sourceId)),
          cell: (entry) => _entryCell(context, entry, catalog),
        );
    }
  }

  Widget _entryCell(BuildContext context, BookEntry entry, BookCatalogContext catalog) => BookShelfCell(
    title: entry.title,
    subtitle: entry.authorLine,
    coverUrl: entry.thumbnail ?? entry.cover,
    client: catalog.client,
    onTap: () => showBookPublicationSheet(context, entry: entry, context: catalog),
  );
}

class _Shelf<T> extends StatelessWidget {
  const _Shelf({
    required this.title,
    required this.state,
    required this.cell,
    required this.onRetry,
    required this.onSeeAll,
    this.caption,
  });
  final String title;
  final String? caption;
  final AsyncValue<List<T>> state;
  final Widget Function(T item) cell;
  final VoidCallback onRetry;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return state.when(
      loading: () => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ModernSectionHeader(title: title, caption: caption),
          SizedBox(
            height: BookShelfCell.width * 1.5 + 40,
            child: const Center(child: CupertinoActivityIndicator()),
          ),
        ],
      ),
      error: (error, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onRetry,
          child: Text(
            context.l10n.novelsBooksShelfFailed(title),
            style: IosType.footnote.copyWith(color: palette.secondaryText),
          ),
        ),
      ),
      data: (items) {
        if (items.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ModernSectionHeader(title: title, caption: caption, onSeeAll: onSeeAll),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [for (final i in items) Padding(padding: const EdgeInsets.only(right: 12), child: cell(i))],
              ),
            ),
          ],
        );
      },
    );
  }
}
