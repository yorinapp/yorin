/// "Find a copy" of a catalogue book (iOS `BookFindCopyModel`): Project Gutenberg, each book server and each installed
/// plugin are asked one place at a time (so the sheet fills in as they answer), results are matched with
/// [BookCatalogs.isCopy], and a copy is added with that place's own add, then the book's ids are saved on the novel.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/novel_records.dart';
import '../../../data/db/providers.dart';
import '../../../domain/novels/book_catalogs.dart';
import '../../../domain/novels/gutenberg.dart';
import '../../../domain/novels/novel_ids.dart';
import '../../../domain/novels/opds.dart';
import '../../../sources/novel/novel_models.dart';
import '../browse/novel_hub.dart';
import '../details/novel_refresher.dart';
import 'book_catalog_client.dart';
import 'book_import.dart';
import 'book_servers.dart';
import '../../../l10n/l10n.dart';

enum CopyPlaceKind { gutenberg, opds, plugin }

class CopyPlace {
  const CopyPlace({required this.kind, required this.sourceId, required this.name});
  final CopyPlaceKind kind;
  final int sourceId;
  final String name;

  String get id => '${kind.name}:$sourceId';
}

/// One result of a place that is the book looked for.
class BookCopy {
  BookCopy({
    required this.place,
    required this.key,
    required this.title,
    this.authors = const [],
    this.cover,
    this.format,
    required this.canAdd,
    this.novelId,
    this.entry,
    this.item,
  });

  final CopyPlace place;

  /// Gutenberg: the ebook number; a server: the entry's library url; a plugin: the novel's path.
  final String key;
  final String title;
  final List<String> authors;
  final String? cover;

  /// "EPUB" or "PDF" for a catalog book.
  final String? format;
  final bool canAdd;

  /// The library entry, when the copy is in the library already.
  int? novelId;
  final BookEntry? entry;
  final NovelItem? item;

  String get id => '${place.id}/$key';
}

sealed class PlaceState {
  const PlaceState();
}

class PlaceSearching extends PlaceState {
  const PlaceSearching();
}

class PlaceFound extends PlaceState {
  const PlaceFound(this.copies);
  final List<BookCopy> copies;
}

class PlaceFailed extends PlaceState {
  const PlaceFailed(this.message);
  final String message;
}

/// The site refused with its own block page: Try again, or open it in the browser.
class PlaceBlocked extends PlaceState {
  const PlaceBlocked(this.message, this.url);
  final String message;
  final Uri? url;
}

/// A browser check: "Pass the check" opens the in-app browser at the address, then the place is asked again.
class PlaceCheck extends PlaceState {
  const PlaceCheck(this.message, this.url);
  final String message;
  final Uri url;
}

class BookFindCopyModel extends ChangeNotifier {
  BookFindCopyModel(this.book);

  final CatalogBook book;
  List<CopyPlace> places = const [];
  final Map<String, PlaceState> states = {};
  String? adding;
  String? addError;
  bool _started = false;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Project Gutenberg, every book server and every installed plugin, in that order.
  static List<CopyPlace> placesOf(WidgetRef ref) => [
        CopyPlace(kind: CopyPlaceKind.gutenberg, sourceId: NovelIds.gutenbergSourceId, name: 'Project Gutenberg'),
        for (final s in ref.read(bookServerStoreProvider).servers) CopyPlace(kind: CopyPlaceKind.opds, sourceId: s.sourceId, name: s.name),
        for (final p in ref.read(novelInstalledSortedProvider)) CopyPlace(kind: CopyPlaceKind.plugin, sourceId: p.id, name: p.name),
      ];

  bool get finished => places.isNotEmpty && !states.values.any((s) => s is PlaceSearching);

  List<BookCopy> get copies => [
        for (final place in places)
          if (states[place.id] case PlaceFound(:final copies)) ...copies,
      ];

  Future<void> start(WidgetRef ref) async {
    if (_started) return;
    _started = true;
    places = placesOf(ref);
    for (final place in places) {
      states[place.id] = const PlaceSearching();
    }
    _notify();
    await Future.wait([for (final place in places) _ask(place, ref)]);
  }

  Future<void> _ask(CopyPlace place, WidgetRef ref) async {
    PlaceState state;
    try {
      state = PlaceFound(await _find(place, ref));
    } catch (e) {
      state = failure(e, place: place, ref: ref);
    }
    states[place.id] = state;
    _notify();
  }

  /// Asks one place again (after a refusal or a failure).
  Future<void> retry(CopyPlace place, WidgetRef ref) async {
    if (!states.containsKey(place.id)) return;
    states[place.id] = const PlaceSearching();
    _notify();
    await _ask(place, ref);
  }

  static PlaceState failure(Object error, {CopyPlace? place, WidgetRef? ref}) {
    if (place != null && ref != null && place.kind == CopyPlaceKind.plugin) {
      final site = ref.read(novelHubProvider).effectiveSite(place.sourceId);
      final failed = NovelLoadFailure.from(error, site: site);
      if (failed.challenge != null) return PlaceCheck(failed.message, failed.challenge!);
      if (failed.blocked != null) return PlaceBlocked(failed.message, failed.blocked);
      return PlaceFailed(failed.message);
    }
    return PlaceFailed(BookCatalogError.from(error).message);
  }

  Future<List<BookCopy>> _find(CopyPlace place, WidgetRef ref) => switch (place.kind) {
        CopyPlaceKind.gutenberg => _findGutenberg(place, ref),
        CopyPlaceKind.opds => _findServer(place, ref),
        CopyPlaceKind.plugin => _findPlugin(place, ref),
      };

  int? _stored(WidgetRef ref, int sourceId, String url) => ref.read(novelRepositoryProvider).bySource(sourceId, url)?.id;

  Future<List<BookCopy>> _findGutenberg(CopyPlace place, WidgetRef ref) async {
    final query = BookCatalogs.copyQuery(book, withAuthor: true);
    final feed = await BookCatalogContext.gutenberg().client.feed(Gutenberg.searchUrl(query));
    final out = <BookCopy>[];
    for (final found in Gutenberg.entries(feed)) {
      if (!BookCatalogs.isCopy(book, title: found.title, authors: [?found.author])) continue;
      final entry = BookEntry.gutenberg(found);
      out.add(BookCopy(
        place: place,
        key: entry.id,
        title: found.title,
        authors: entry.authors,
        cover: entry.thumbnail,
        canAdd: true,
        novelId: _stored(ref, place.sourceId, entry.id),
        entry: entry,
      ));
    }
    return out;
  }

  Future<List<BookCopy>> _findServer(CopyPlace place, WidgetRef ref) async {
    final store = ref.read(bookServerStoreProvider.notifier);
    final server = store.server(place.sourceId);
    if (server == null) throw BookCatalogError.message(currentL10n().novelsBooksServerRemovedError);
    final client = store.clientFor(server);
    final root = await client.feed(client.startUrl);
    final query = BookCatalogs.copyQuery(book, withAuthor: false);
    final url = await client.searchUrl(root.search, query);
    if (url == null) throw BookCatalogError.message(currentL10n().novelsBooksServerNoSearch);
    final feed = await client.feed(url);
    final found = [...feed.publications, for (final g in feed.groups) ...g.publications];
    final out = <BookCopy>[];
    for (final publication in found) {
      if (!BookCatalogs.isCopy(book, title: publication.title, authors: publication.authors)) continue;
      final entry = BookEntry.publication(publication);
      final choice = Opds.pickAcquisition(publication.acquisitions);
      out.add(BookCopy(
        place: place,
        key: entry.id,
        title: publication.title,
        authors: publication.authors,
        format: choice == null ? null : (choice.format == OpdsBookFormat.epub ? 'EPUB' : 'PDF'),
        canAdd: choice != null,
        novelId: _stored(ref, place.sourceId, entry.id),
        entry: entry,
      ));
    }
    return out;
  }

  Future<List<BookCopy>> _findPlugin(CopyPlace place, WidgetRef ref) async {
    final plugin = await ref.read(novelHubProvider).plugin(place.sourceId);
    final items = await plugin.searchNovels(BookCatalogs.copyQuery(book, withAuthor: false), 1);
    final out = <BookCopy>[];
    for (final item in items) {
      if (!BookCatalogs.isCopy(book, title: item.name, authors: const [])) continue;
      final stored = ref.read(novelRepositoryProvider).bySource(place.sourceId, item.path);
      out.add(BookCopy(
        place: place,
        key: item.path,
        title: item.name,
        cover: item.cover == null || item.cover!.isEmpty ? null : item.cover,
        canAdd: true,
        novelId: stored != null && stored.favorite ? stored.id : null,
        item: item,
      ));
    }
    return out;
  }

  // MARK: Adding

  /// Adds [copy] from its place and saves the book's ids on the novel; answers the novel's id.
  Future<int?> add(BookCopy copy, WidgetRef ref) async {
    if (adding != null) return null;
    adding = copy.id;
    addError = null;
    _notify();
    try {
      final id = await _addFromPlace(copy, ref);
      // The ids are a nicety: the book is in the library either way.
      try {
        _attach(id, ref);
      } catch (_) {}
      _markInLibrary(copy, id);
      return id;
    } catch (e) {
      addError = BookCatalogError.from(e).message;
      return null;
    } finally {
      adding = null;
      _notify();
    }
  }

  Future<int> _addFromPlace(BookCopy copy, WidgetRef ref) async {
    switch (copy.place.kind) {
      case CopyPlaceKind.gutenberg:
        final entry = copy.entry;
        final number = entry?.gutenbergNumber;
        if (entry == null || number == null) throw BookCatalogError.message(currentL10n().novelsBooksNoFile);
        final context = BookCatalogContext.gutenberg();
        final feed = await context.client.feed(Gutenberg.detailUrl(number));
        if (feed.publications.isEmpty) {
          throw BookCatalogError.message(currentL10n().novelsBooksGutenbergNoFile);
        }
        final publication = feed.publications.first;
        entry.publication = publication;
        final blurb = publication.summary == null ? null : Gutenberg.summary(publication.summary!);
        entry.summary = blurb ?? entry.summary;
        return _importEntry(entry, context, ref);
      case CopyPlaceKind.opds:
        final store = ref.read(bookServerStoreProvider.notifier);
        final server = store.server(copy.place.sourceId);
        final entry = copy.entry;
        if (entry == null || server == null) throw BookCatalogError.message(currentL10n().novelsBooksServerRemovedError);
        final context = BookCatalogContext(sourceId: server.sourceId, name: server.name, client: store.clientFor(server));
        return _importEntry(entry, context, ref);
      case CopyPlaceKind.plugin:
        final item = copy.item;
        if (item == null) throw BookCatalogError.message(currentL10n().novelsBooksNovelOpenFailed);
        final repository = ref.read(novelRepositoryProvider);
        final stored = repository.networkToLocal(NovelRecord(sourceId: copy.place.sourceId, url: item.path, title: item.name, coverUrl: item.cover));
        final id = stored.id;
        if (id == null) throw BookCatalogError.message(currentL10n().novelsBooksNovelOpenFailed);
        repository.setFavorite(id, true);
        // The chapter list is a nicety too: the title page fetches it when it opens.
        try {
          await ref.read(bookRefreshNovelProvider)(stored);
        } catch (_) {}
        return id;
    }
  }

  Future<int> _importEntry(BookEntry entry, BookCatalogContext context, WidgetRef ref) async {
    final choice = entry.choice;
    if (choice == null) throw BookCatalogError.message(currentL10n().novelsBooksNoEpubPdf);
    return (await ref.read(bookImportProvider).add(entry: entry, choice: choice, context: context)).novelId;
  }

  /// Saves what the catalogues know about the book on the novel: its ids, and the light novel tag on a web novel.
  void _attach(int novelId, WidgetRef ref) {
    final repository = ref.read(novelRepositoryProvider);
    repository.setExternalIds(novelId, {...repository.externalIds(novelId), ...book.externalIds});
    if (book.lightNovel) {
      final novel = repository.byId(novelId);
      if (novel != null && novel.kind == NovelKind.web) repository.save(novel.copyWith(kind: NovelKind.light));
    }
  }

  void _markInLibrary(BookCopy copy, int novelId) {
    final state = states[copy.place.id];
    if (state is! PlaceFound) return;
    for (final c in state.copies) {
      if (c.id == copy.id) c.novelId = novelId;
    }
  }
}

/// Fetches a plugin novel again (the Find a copy "Add" of a plugin's copy).
final bookRefreshNovelProvider = Provider<Future<int> Function(NovelRecord novel)>((ref) => (novel) => refreshNovel(ref, novel));
