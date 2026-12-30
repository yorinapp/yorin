import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/search/search_logic.dart';

class _Hit {
  const _Hit(this.key, [this.kind]);
  final String key;
  final SearchSection? kind;
}

void main() {
  group('normalizedKey and libraryMatches', () {
    test('folds case, accents and punctuation', () {
      expect(UnifiedSearch.normalizedKey('Spirited Away!'), 'spirited away');
      expect(UnifiedSearch.normalizedKey('  Café   Noël '), 'cafe noel');
      expect(UnifiedSearch.normalizedKey('Re:Zero - Starting Life'), 're zero starting life');
    });

    test('keeps letters of other scripts', () {
      expect(UnifiedSearch.normalizedKey('夜輪 Yorin'), '夜輪 yorin');
    });

    test('every word of the query must appear, in any order', () {
      expect(UnifiedSearch.libraryMatches(title: 'The Potion Contest', query: 'contest potion'), isTrue);
      expect(UnifiedSearch.libraryMatches(title: 'The Potion Contest', query: 'potion dragon'), isFalse);
      expect(UnifiedSearch.libraryMatches(title: 'Anything', query: '!!'), isFalse);
    });
  });

  group('group', () {
    test('keeps section order, drops empty sections and repeats', () {
      final rows = UnifiedSearch.group<_Hit>({
        SearchSection.manga: [const _Hit('manga|A'), const _Hit('manga|a!')],
        SearchSection.movies: [const _Hit('video|B')],
        SearchSection.shows: const [],
      }, key: (h) => h.key);
      expect([for (final r in rows) r.section], [SearchSection.movies, SearchSection.manga]);
      expect(rows.last.items, hasLength(1));
    });

    test('catalog sections drop what the library row already shows', () {
      final rows = UnifiedSearch.group<_Hit>({
        SearchSection.library: [const _Hit('anime|Frieren')],
        SearchSection.anime: [const _Hit('anime|frieren'), const _Hit('anime|Other')],
      }, key: (h) => h.key);
      expect(rows.first.section, SearchSection.library);
      expect([for (final h in rows.last.items) h.key], ['anime|Other']);
    });

    test('preview holds twelve and Show all counts the rest', () {
      final rows = UnifiedSearch.group<_Hit>({
        SearchSection.manga: [for (var i = 0; i < 15; i++) _Hit('manga|$i')],
      }, key: (h) => h.key);
      expect(rows.single.preview, hasLength(12));
      expect(rows.single.hasMore, isTrue);
    });
  });

  group('slots', () {
    test('a row, or its placeholder while loading, once per section', () {
      final rows = UnifiedSearch.group<_Hit>({
        SearchSection.movies: [const _Hit('video|B')],
      }, key: (h) => h.key);
      final slots = UnifiedSearch.slots(rows, {SearchSection.movies, SearchSection.manga});
      expect(slots, hasLength(2));
      expect(slots[0], isA<RowSlot<_Hit>>());
      expect(slots[1], isA<LoadingSlot<_Hit>>());
      expect(slots[1].section, SearchSection.manga);
    });
  });

  group('scoped', () {
    test('drops sections outside the scope and library hits of other types', () {
      final scoped = UnifiedSearch.scoped<_Hit>({
        SearchSection.library: [
          const _Hit('manga|A', SearchSection.manga),
          const _Hit('anime|B', SearchSection.anime),
          const _Hit('x|C'),
        ],
        SearchSection.movies: [const _Hit('video|M')],
        SearchSection.manga: [const _Hit('manga|A')],
      }, SearchScope.manga.sections, (h) => h.kind);
      expect(scoped.keys.toSet(), {SearchSection.library, SearchSection.manga});
      expect([for (final h in scoped[SearchSection.library]!) h.key], ['manga|A']);
    });
  });

  group('SearchScope', () {
    test('capsules are All and one per mode that is on', () {
      expect(SearchScope.available(const [SearchScope.manga, SearchScope.anime, SearchScope.moviesTV]), [
        SearchScope.all,
        SearchScope.manga,
        SearchScope.anime,
        SearchScope.moviesTV,
      ]);
      expect(SearchScope.available(const [SearchScope.manga]), [SearchScope.all, SearchScope.manga]);
    });

    test('rows of modes that are off are hidden from every scope', () {
      final hidden = SearchScope.hiddenSections(const [SearchScope.manga, SearchScope.anime, SearchScope.moviesTV]);
      expect(hidden, {SearchSection.books});
      expect(SearchScope.hiddenSections(const [SearchScope.manga]), {
        SearchSection.anime,
        SearchSection.movies,
        SearchSection.shows,
        SearchSection.books,
      });
    });

    test('catalog types map to sections', () {
      expect(SearchSection.forCatalogType('movie'), SearchSection.movies);
      expect(SearchSection.forCatalogType('Series'), SearchSection.shows);
      expect(SearchSection.forCatalogType('anime'), SearchSection.anime);
      expect(SearchSection.forCatalogType('game'), isNull);
    });
  });

  group('SearchHistory', () {
    test('adding moves a query to the front, ignores case and blanks, and caps the list', () {
      expect(SearchHistory.adding('Frieren', ['one', 'frieren', 'two']), ['Frieren', 'one', 'two']);
      expect(SearchHistory.adding('  ', ['one']), ['one']);
      final long = [for (var i = 0; i < 25; i++) 'q$i'];
      expect(SearchHistory.adding('new', long), hasLength(SearchHistory.limit));
    });

    test('removing drops the exact entry', () {
      expect(SearchHistory.removing('b', ['a', 'b', 'c']), ['a', 'c']);
    });

    test('suggestions are all of them for an empty field, else the ones containing it but not equal', () {
      const history = ['one piece', 'one punch man', 'bleach'];
      expect(SearchHistory.suggestions('', history), history);
      expect(SearchHistory.suggestions('ONE', history), ['one piece', 'one punch man']);
      expect(SearchHistory.suggestions('bleach', history), isEmpty);
    });
  });
}
