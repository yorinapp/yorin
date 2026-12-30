/// The Search tab in the Novels mode (iOS `NovelSearchView`, `NovelSearchModel`): "In your library", the Books
/// catalogues (Open Library, Google Books, AniList's light novels), then one section per installed novel plugin,
/// ordered by how each source answered (`NovelSearchOrder`). Typing searches 400 ms after it pauses, from two
/// characters.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'search_logic.dart' show SourceSearch;

import '../../data/db/providers.dart';
import '../../data/db/repositories/novel_repository.dart' show LibraryNovel;
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/states.dart';
import '../../domain/novels/book_catalogs.dart';
import '../../sources/novel/novel_models.dart';
import '../../sources/novel/novel_site.dart';
import '../novels/books/book_metadata_client.dart';
import '../novels/books/book_sheet.dart' show showCatalogBookSheet;
import '../novels/browse/novel_hub.dart';
import '../novels/browse/novel_source_browse.dart' show openNovelFromListing;
import '../novels/details/novel_catalog_service.dart' show NovelCoverLookup;
import '../novels/library/novel_components.dart';
import '../novels/novels_routes.dart';
import 'search_widgets.dart';
import '../../design/widgets/grouped_section.dart';
import '../../l10n/l10n.dart';

/// Typing searches once it pauses this long (iOS `.task(id: query)` with a 400 ms sleep).
const novelSearchDebounce = Duration(milliseconds: 400);

sealed class NovelSourceSearchState {
  const NovelSourceSearchState();
}

class NovelSourceSearching extends NovelSourceSearchState {
  const NovelSourceSearching();
}

class NovelSourceFound extends NovelSourceSearchState {
  const NovelSourceFound(this.items);
  final List<NovelItem> items;
}

class NovelSourceFailed extends NovelSourceSearchState {
  const NovelSourceFailed(this.failure);
  final NovelLoadFailure failure;
}

/// One plugin's section.
class NovelSearchSection {
  const NovelSearchSection({required this.id, required this.name, required this.state});
  final int id;
  final String name;
  final NovelSourceSearchState state;

  NovelSearchStanding get standing => switch (state) {
        NovelSourceSearching() => NovelSearchStanding.loading,
        NovelSourceFound(:final items) => items.isEmpty ? NovelSearchStanding.empty : NovelSearchStanding.results,
        NovelSourceFailed(:final failure) =>
          failure.challenge == null ? NovelSearchStanding.failed : NovelSearchStanding.needsCheck,
      };

  NovelSearchSection withState(NovelSourceSearchState state) => NovelSearchSection(id: id, name: name, state: state);
}

/// The Books group: idle before a search, loading, the catalogues' answer, or a failure message.
sealed class NovelBooksState {
  const NovelBooksState();
}

class NovelBooksIdle extends NovelBooksState {
  const NovelBooksIdle();
}

class NovelBooksLoading extends NovelBooksState {
  const NovelBooksLoading();
}

class NovelBooksDone extends NovelBooksState {
  const NovelBooksDone(this.results);
  final BookSearchResults results;
}

class NovelBooksFailed extends NovelBooksState {
  const NovelBooksFailed(this.message);
  final String message;
}

/// What the search asks: the installed plugins, one plugin's search, the catalogues and the library.
class NovelSearchBackend {
  const NovelSearchBackend({
    required this.sources,
    required this.searchSource,
    required this.searchBooks,
    required this.library,
    required this.failureOf,
  });

  final List<({int id, String name})> Function() sources;
  final Future<List<NovelItem>> Function(int sourceId, String term) searchSource;
  final Future<BookSearchResults> Function(String term) searchBooks;
  final List<LibraryNovel> Function() library;
  final NovelLoadFailure Function(int sourceId, Object error) failureOf;
}

/// iOS `NovelSearchModel`.
class NovelSearchModel extends ChangeNotifier {
  NovelSearchModel(this.backend);
  final NovelSearchBackend backend;

  List<LibraryNovel> library = const [];
  List<NovelSearchSection> sections = const [];
  NovelBooksState books = const NovelBooksIdle();
  int _generation = 0;
  String _term = '';

  /// The sources in the order their answers came in.
  final List<int> _arrival = [];
  bool _disposed = false;

  /// The sections in display order: results first (as they arrived), then loading, checks, failures, no results.
  List<NovelSearchSection> get orderedSections {
    final order = novelSearchOrder([for (final s in sections) (id: s.id, standing: s.standing)], _arrival);
    return [for (final id in order) sections.firstWhere((s) => s.id == id)];
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> search(String text) async {
    final mine = ++_generation;
    final term = text.trim();
    _term = term;
    _arrival.clear();
    if (term.length < 2) {
      library = const [];
      sections = const [];
      books = const NovelBooksIdle();
      _changed();
      return;
    }
    books = const NovelBooksLoading();
    final booksTask = () async {
      NovelBooksState state;
      try {
        state = NovelBooksDone(await backend.searchBooks(term));
      } catch (error) {
        state = NovelBooksFailed('$error');
      }
      if (mine != _generation) return;
      books = state;
      _changed();
    }();
    final needle = term.toLowerCase();
    library = [for (final item in backend.library()) if (item.novel.title.toLowerCase().contains(needle)) item];
    sections = [
      for (final source in backend.sources())
        NovelSearchSection(id: source.id, name: source.name, state: const NovelSourceSearching()),
    ];
    _changed();
    await Future.wait([for (final s in sections) _run(s.id, term, mine), booksTask]);
  }

  /// Asks one source; its section is filled in place when the answer comes (and only if the search is current).
  Future<void> _run(int sourceId, String term, int mine) async {
    NovelSourceSearchState state;
    try {
      state = NovelSourceFound(await backend.searchSource(sourceId, term));
    } catch (error) {
      state = NovelSourceFailed(backend.failureOf(sourceId, error));
    }
    if (mine != _generation || !sections.any((s) => s.id == sourceId)) return;
    sections = [for (final s in sections) s.id == sourceId ? s.withState(state) : s];
    _arrival
      ..remove(sourceId)
      ..add(sourceId);
    _changed();
  }

  /// Runs one source's search again, in place (Retry, or after its check was confirmed in the browser).
  Future<void> retry(int sourceId) async {
    if (!sections.any((s) => s.id == sourceId)) return;
    sections = [for (final s in sections) s.id == sourceId ? s.withState(const NovelSourceSearching()) : s];
    _changed();
    await _run(sourceId, _term, _generation);
  }
}

NovelSearchBackend novelSearchBackend(WidgetRef ref) {
  final hub = ref.read(novelHubProvider);
  return NovelSearchBackend(
    sources: () => [for (final p in ref.read(novelInstalledSortedProvider)) (id: p.id, name: p.name)],
    // Every source search has a 25 s timeout, so a hung one fails alone instead of spinning forever.
    searchSource: (id, term) async => (await hub.plugin(id)).searchNovels(term, 1).timeout(SourceSearch.timeout),
    searchBooks: (term) => ref.read(bookMetadataClientProvider).search(term).timeout(SourceSearch.timeout),
    library: () => ref.read(novelRepositoryProvider).library(),
    failureOf: (id, error) =>
        NovelLoadFailure.from(error, site: hub.effectiveSite(id) ?? hub.source(id)?.site),
  );
}

/// The page: the scope capsules ([header]), then "Search novels" below two characters, else the sections.
class NovelSearchView extends ConsumerStatefulWidget {
  const NovelSearchView({super.key, required this.query, this.header});

  /// What is in the field; searched 400 ms after it last changed.
  final String query;
  final Widget? header;

  @override
  ConsumerState<NovelSearchView> createState() => _NovelSearchViewState();
}

class _NovelSearchViewState extends ConsumerState<NovelSearchView> {
  late final NovelSearchModel _model = NovelSearchModel(novelSearchBackend(ref))..addListener(_changed);
  Timer? _debounce;

  /// The installed plugins read again on appear (iOS `.task { await app.novels.refresh() }`), so plugins installed
  /// elsewhere are searched; a search waits for it.
  late final Future<void> _refreshed = Future<void>(() async {
    if (!mounted) return;
    ref.invalidate(novelPluginScanProvider);
    await ref.read(novelPluginScanProvider.future);
  }).catchError((Object _) {});

  @override
  void initState() {
    super.initState();
    unawaited(_refreshed);
    _schedule();
  }

  @override
  void didUpdateWidget(NovelSearchView old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) _schedule();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _model.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _schedule() {
    _debounce?.cancel();
    final query = widget.query;
    _debounce = Timer(novelSearchDebounce, () async {
      await _refreshed;
      if (mounted && query == widget.query) _model.search(query);
    });
  }

  /// "Confirm in browser": the check page, then that source again.
  Future<void> _confirm(int sourceId, Uri url) async {
    await openNovelWebPage(ref, url, check: true);
    if (mounted) await _model.retry(sourceId);
  }

  Future<void> _openItem(NovelItem item, int sourceId) async {
    final id = openNovelFromListing(ref, item, sourceId);
    if (id != null && mounted) pushNovelDetails(context, id);
  }

  @override
  Widget build(BuildContext context) {
    final short = widget.query.trim().length < 2;
    final ordered = _model.orderedSections;
    final empty = [for (final s in ordered) if (s.standing == NovelSearchStanding.empty) s.name];
    final children = <Widget>[];
    void section(Widget child) {
      if (children.isNotEmpty) children.add(const SizedBox(height: 35));
      children.add(child);
    }

    if (short) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 60),
          child: EmptyStateView(
            icon: CupertinoIcons.search,
            title: context.l10n.browseSearchNovels,
            message: context.l10n.browseSearchNovelsMessage,
          ),
        ),
      );
    } else {
      if (_model.library.isNotEmpty) {
        section(InsetSection(
          header: context.l10n.browseInYourLibrary,
          separatorIndent: Spacing.l + 40 + 12,
          children: [
            for (final item in _model.library)
              if (item.novel.id case final id?)
                PressableRow(
                  onTap: () => pushNovelDetails(context, id),
                  child: NovelSearchRow(
                    title: item.novel.title,
                    subtitle: item.novel.author,
                    cover: NovelCover.novel(item.novel, radius: 4),
                    chevron: true,
                  ),
                ),
          ],
        ));
      }
      final books = _booksSection(context);
      if (books != null) section(books);
      for (final s in ordered) {
        if (s.standing == NovelSearchStanding.empty) continue;
        section(_sourceSection(context, s));
      }
      if (empty.isNotEmpty) {
        section(InsetSection(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 12),
              child: Text(
                context.l10n.browseNoResultsIn(empty.join(', ')),
                style: IosType.footnote.copyWith(color: context.novelsMuted),
              ),
            ),
          ],
        ));
      }
    }
    return ListView(
      padding: EdgeInsets.only(top: widget.header == null ? 20 : 19, bottom: 24).plusBottomInset(context),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        if (widget.header case final header?) ...[header, const SizedBox(height: 35)],
        ...children,
      ],
    );
  }

  Widget _spinner() => const SizedBox(height: 44, child: Center(child: CupertinoActivityIndicator()));

  /// One source's section: its results, a spinner, "Needs a quick check" or a compact failure with Retry.
  Widget _sourceSection(BuildContext context, NovelSearchSection section) {
    final palette = context.palette;
    final muted = context.novelsMuted;
    final List<Widget> rows = switch (section.state) {
      NovelSourceSearching() => [_spinner()],
      NovelSourceFailed(:final failure) when failure.challenge != null => [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(CupertinoIcons.checkmark_shield, size: 17, color: palette.primary),
                    const SizedBox(width: 8),
                    Text(context.l10n.browseNeedsCheck, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  context.l10n.browseNeedsCheckMessage,
                  style: IosType.footnote.copyWith(color: muted),
                ),
                const SizedBox(height: 8),
                BorderedButton(
                  label: context.l10n.browseConfirmInBrowser,
                  onPressed: () => _confirm(section.id, failure.challenge!),
                ),
              ],
            ),
          ),
        ],
      NovelSourceFailed(:final failure) => [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 6),
            child: Row(
              children: [
                Icon(CupertinoIcons.exclamationmark_triangle, size: 15, color: muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    context.l10n.browseCouldNotSearch(failure.message),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.footnote.copyWith(color: muted),
                  ),
                ),
                const SizedBox(width: 8),
                BorderedButton(label: context.l10n.commonRetry, onPressed: () => _model.retry(section.id)),
              ],
            ),
          ),
        ],
      NovelSourceFound(:final items) => [
          for (final item in items.take(10))
            PressableRow(
              onTap: () => _openItem(item, section.id),
              child: NovelSearchRow(
                title: item.name,
                cover: NovelCover(
                  title: item.name,
                  coverUrl: item.cover,
                  radius: 4,
                  lookup: NovelCoverLookup.card(sourceId: section.id, path: item.path, name: item.name),
                ),
              ),
            ),
        ],
    };
    return InsetSection(header: section.name, separatorIndent: Spacing.l + 40 + 12, children: rows);
  }

  /// The "Books" group: what the book catalogues know, each opening its sheet with Find a copy.
  Widget? _booksSection(BuildContext context) {
    final muted = context.novelsMuted;
    switch (_model.books) {
      case NovelBooksIdle():
        return null;
      case NovelBooksLoading():
        return InsetSection(header: context.l10n.browseBooks, children: [_spinner()]);
      case NovelBooksFailed(:final message):
        return InsetSection(
          header: context.l10n.browseBooks,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(CupertinoIcons.exclamationmark_triangle, size: 15, color: muted),
                  const SizedBox(width: 6),
                  Expanded(child: Text(message, style: IosType.footnote.copyWith(color: muted))),
                ],
              ),
            ),
          ],
        );
      case NovelBooksDone(:final results):
        return InsetSection(
          header: context.l10n.browseBooks,
          footer: results.failed.isEmpty ? null : context.l10n.browseDidNotAnswer(results.failed.join(', ')),
          separatorIndent: Spacing.l + 40 + 12,
          children: [
            if (results.books.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 12),
                child: Text(context.l10n.browseNoResultsShort, style: IosType.body.copyWith(color: muted)),
              ),
            for (final book in results.books.take(10))
              PressableRow(
                onTap: () => showCatalogBookSheet(context, book),
                child: NovelSearchRow(
                  title: book.title,
                  subtitle: _bookSubtitle(book),
                  cover: NovelCover(title: book.title, coverUrl: book.coverUrl, radius: 4),
                ),
              ),
          ],
        );
    }
  }

  static String _bookSubtitle(CatalogBook book) =>
      [?book.authors.firstOrNull, if (book.year != null) '${book.year}'].join(' · ');
}

/// A result row (iOS `NovelSearchRow`): a 40-point cover, the title on up to two lines and a caption.
class NovelSearchRow extends StatelessWidget {
  const NovelSearchRow({super.key, required this.title, this.subtitle, required this.cover, this.chevron = false});
  final String title;
  final String? subtitle;
  final Widget cover;

  /// A `NavigationLink` row's disclosure chevron.
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final sub = subtitle;
    return Semantics(
      container: true,
      label: [title, if (sub != null && sub.isNotEmpty) sub].join(', '),
      excludeSemantics: true,
      child: Row(
        children: [
          SizedBox(width: 40, child: cover),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                if (sub != null && sub.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(sub, style: IosType.caption.copyWith(color: context.novelsMuted)),
                ],
              ],
            ),
          ),
          if (chevron) ...[
            const SizedBox(width: 8),
            Icon(CupertinoIcons.chevron_right, size: 14, color: palette.secondaryText.withValues(alpha: 0.6)),
          ],
        ],
      ),
    );
  }
}

/// SwiftUI's `.buttonStyle(.bordered)` at its regular size: the accent on a tinted capsule, at least 44 tall to tap.
class BorderedButton extends StatelessWidget {
  const BorderedButton({super.key, required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: ShapeDecoration(color: palette.primary.withValues(alpha: 0.15), shape: const StadiumBorder()),
              child: Text(label, style: IosType.body.copyWith(color: palette.primary)),
            ),
          ),
        ),
      ),
    );
  }
}
