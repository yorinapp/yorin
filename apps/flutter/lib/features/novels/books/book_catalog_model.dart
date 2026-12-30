/// A catalog page's state (iOS `BookCatalogModel`): its sections, search, paging and every phase.
library;

import 'package:flutter/foundation.dart';

import '../../../domain/novels/gutenberg.dart';
import '../../../domain/novels/opds.dart';
import 'book_catalog_client.dart';
import '../../../l10n/l10n.dart';

/// A titled shelf of a catalog page. [id] -1 is the page's own list, which pages and appends.
class BookSection {
  BookSection({required this.id, this.title, this.href, required this.navigation, required this.entries});
  final int id;
  final String? title;
  final String? href;
  final List<OpdsNavLink> navigation;
  final List<BookEntry> entries;
}

enum BookCatalogPhase { loading, loaded, failed }

class BookCatalogModel extends ChangeNotifier {
  BookCatalogModel({required this.context, required this.startUrl, required this.title});

  final BookCatalogContext context;
  final String startUrl;
  String title;
  List<BookSection> _sections = const [];
  BookCatalogPhase _phase = BookCatalogPhase.loading;
  BookCatalogError? _error;
  bool _loadingMore = false;
  bool _hasSearch = false;
  String? _searched;
  String? _next;
  OpdsSearch? _search;
  int _generation = 0;
  bool _loadedOnce = false;
  bool _disposed = false;

  List<BookSection> get sections => _sections;
  BookCatalogPhase get phase => _phase;
  BookCatalogError? get error => _error;
  bool get loadingMore => _loadingMore;

  /// What the list shows now: null for the page itself, else the search terms.
  String? get searched => _searched;

  bool get isEmpty => _sections.every((s) => s.navigation.isEmpty && s.entries.isEmpty);
  bool get canSearch => context.isGutenberg || _hasSearch;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> loadIfNeeded() async {
    if (_loadedOnce) return;
    await reload();
  }

  Future<void> reload() async {
    _loadedOnce = true;
    final mine = ++_generation;
    _phase = BookCatalogPhase.loading;
    _sections = const [];
    _next = null;
    _notify();
    try {
      final terms = _searched;
      final url = terms != null ? await _searchAddress(terms) : startUrl;
      final feed = await context.client.feed(url);
      if (mine != _generation) return;
      if (_searched == null) {
        _search = feed.search;
        _hasSearch = feed.search != null;
        if (title.isEmpty) title = feed.title;
      }
      _apply(feed, appending: false);
      _phase = BookCatalogPhase.loaded;
    } catch (e) {
      if (mine != _generation) return;
      _error = BookCatalogError.from(e);
      _phase = BookCatalogPhase.failed;
    }
    _notify();
  }

  Future<void> loadMore() async {
    final url = _next;
    if (url == null || _loadingMore || _phase != BookCatalogPhase.loaded) return;
    _loadingMore = true;
    _notify();
    final mine = _generation;
    try {
      final feed = await context.client.feed(url);
      if (mine == _generation) _apply(feed, appending: true);
    } catch (_) {
      // A failed next page keeps what is shown; the next scroll to the end tries again.
      if (mine == _generation) _next = url;
    }
    _loadingMore = false;
    _notify();
  }

  Future<void> submitSearch(String query) async {
    final terms = query.trim();
    if (terms.isEmpty) {
      await clearSearch();
      return;
    }
    _searched = terms;
    await reload();
  }

  Future<void> clearSearch() async {
    if (_searched == null) return;
    _searched = null;
    await reload();
  }

  Future<String> _searchAddress(String terms) async {
    if (context.isGutenberg) return Gutenberg.searchUrl(terms);
    final url = await context.client.searchUrl(_search, terms);
    if (url == null) throw BookCatalogError.message(currentL10n().novelsBooksErrorNoSearch);
    return url;
  }

  void _apply(OpdsFeed feed, {required bool appending}) {
    _next = feed.next;
    var navigation = [...feed.navigation];
    List<BookEntry> entries;
    if (context.isGutenberg) {
      entries = [for (final e in Gutenberg.entries(feed)) BookEntry.gutenberg(e)];
      // Gutenberg's other links (subjects, authors, "next") are not books; only the books are listed.
      navigation = [];
    } else {
      entries = [for (final p in feed.publications) BookEntry.publication(p)];
    }
    if (appending) {
      final index = _sections.indexWhere((s) => s.id == -1);
      if (index >= 0) {
        final known = {for (final e in _sections[index].entries) e.id};
        _sections[index].entries.addAll(entries.where((e) => known.add(e.id)));
        _sections[index].navigation.addAll(navigation);
        _sections = [..._sections];
        return;
      }
    }
    final built = <BookSection>[];
    for (final group in feed.groups) {
      built.add(BookSection(
        id: built.length,
        title: group.title,
        href: group.href,
        navigation: [...group.navigation],
        entries: [for (final p in group.publications) BookEntry.publication(p)],
      ));
    }
    final seen = <String>{};
    entries = [for (final e in entries) if (seen.add(e.id)) e];
    if (navigation.isNotEmpty || entries.isNotEmpty || built.isEmpty) {
      built.insert(0, BookSection(id: -1, navigation: navigation, entries: entries));
    }
    _sections = built;
  }
}
