import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/novels/book_catalogs.dart';
import 'package:yorin/domain/novels/gutenberg.dart';
import 'package:yorin/domain/novels/opds.dart';

void main() {
  group('catalogs', () {
    test('parses an Open Library answer', () {
      final books = BookCatalogs.parseOpenLibrary({
        'docs': [
          {
            'key': '/works/OL27482W',
            'title': 'The Lantern Year',
            'subtitle': 'A Novel',
            'author_name': ['Ada Example', ' '],
            'first_publish_year': 2011,
            'cover_i': 555,
            'isbn': ['0-306-40615-2', '978-0-306-40615-7'],
          },
          {'title': '   '},
          {'key': '/works/OL1W', 'title': 'Plain', 'cover_i': 0},
        ],
      });
      expect(books.length, 2);
      expect(books[0].title, 'The Lantern Year: A Novel');
      expect(books[0].authors, ['Ada Example']);
      expect(books[0].coverUrl, 'https://covers.openlibrary.org/b/id/555-M.jpg');
      expect(books[0].isbn, '9780306406157');
      expect(books[0].openLibrary, 'OL27482W');
      expect(books[1].coverUrl, isNull);
      expect(books[0].externalIds, {'openlibrary': 'OL27482W', 'isbn': '9780306406157'});
      expect(BookCatalogs.parseOpenLibrary(null), isEmpty);
    });

    test('parses Google Books and a quota error', () {
      final books = BookCatalogs.parseGoogleBooks({
        'items': [
          {
            'id': 'gb1',
            'volumeInfo': {
              'title': 'Moon Letters',
              'authors': ['Bo Example'],
              'publishedDate': '2015-03-02',
              'description': ' Letters. ',
              'industryIdentifiers': [
                {'type': 'ISBN_10', 'identifier': '0306406152'},
                {'type': 'OTHER', 'identifier': 'zz'},
              ],
              'imageLinks': {'thumbnail': 'http://books.example/t.jpg'},
            },
          },
        ],
      });
      expect(books.single.year, 2015);
      expect(books.single.coverUrl, 'https://books.example/t.jpg');
      expect(books.single.description, 'Letters.');
      expect(books.single.isbn, '0306406152');
      expect(books.single.google, 'gb1');
      expect(BookCatalogs.parseGoogleBooks({'error': {'code': 429}}), isEmpty);
    });

    test('merges lists, filling gaps from the second copy', () {
      const a = CatalogBook(title: 'The Lantern Year: A Novel', authors: ['Ada Example'], openLibrary: 'OL1W');
      const b = CatalogBook(title: 'The Lantern Year', authors: ['Ada Example'], year: 2011, google: 'g1', description: 'D');
      const c = CatalogBook(title: 'Other', authors: ['Cy Zed']);
      final merged = BookCatalogs.merge([
        [a, c],
        [b],
      ], limit: 10);
      expect(merged.length, 2);
      expect(merged[0].title, 'The Lantern Year: A Novel');
      expect(merged[0].year, 2011);
      expect(merged[0].google, 'g1');
      expect(merged[0].description, 'D');
      expect(BookCatalogs.merge([[a, c]], limit: 1).length, 1);
    });

    test('copy query and isCopy', () {
      const book = CatalogBook(title: 'The Hobbit: There and Back Again', authors: ['J. R. R. Tolkien']);
      expect(BookCatalogs.copyQuery(book, withAuthor: false), 'The Hobbit');
      expect(BookCatalogs.copyQuery(book, withAuthor: true), 'The Hobbit Tolkien');
      expect(BookCatalogs.isCopy(book, title: 'Hobbit, The', authors: ['Tolkien, J. R. R.']), isFalse);
      expect(BookCatalogs.isCopy(book, title: 'The Hobbit', authors: ['Tolkien, J. R. R.']), isTrue);
      expect(BookCatalogs.isCopy(book, title: 'Hobbit', authors: []), isTrue);
      expect(BookCatalogs.isCopy(book, title: 'The Hobbit', authors: ['Someone Else']), isFalse);
      expect(BookCatalogs.isCopy(book, title: 'The Hobbit and Other Tales', authors: ['Tolkien']), isFalse);
    });

    test('AniList light novels', () {
      final books = AniListLightNovels.parse({
        'Page': {
          'media': [
            {
              'id': 7,
              'title': {'userPreferred': '', 'romaji': 'Tsuki'},
              'coverImage': {'large': 'https://a.example/c.jpg'},
              'description': '<i>Hi</i> there',
              'startDate': {'year': 2018},
            },
            {'id': 0, 'title': {'romaji': 'x'}},
          ],
        },
      });
      expect(books.single.title, 'Tsuki');
      expect(books.single.anilist, '7');
      expect(books.single.description, 'Hi there');
      expect(books.single.lightNovel, isTrue);
      expect(books.single.year, 2018);
    });

    test('urls', () {
      expect(
        BookCatalogs.openLibrarySearchUrl(' lantern year ', limit: 5),
        startsWith('https://openlibrary.org/search.json?q=lantern%20year&limit=5&fields=key,title'),
      );
      expect(BookCatalogs.openLibraryTrendingUrl(limit: 3), 'https://openlibrary.org/trending/daily.json?limit=3');
      expect(BookCatalogs.googleBooksUrl('x', limit: 4), contains('maxResults=4&printType=books'));
    });
  });

  group('gutenberg', () {
    test('ebook numbers', () {
      expect(Gutenberg.ebookNumber('https://www.gutenberg.org/ebooks/345'), 345);
      expect(Gutenberg.ebookNumber('https://www.gutenberg.org/ebooks/345.opds'), 345);
      expect(Gutenberg.ebookNumber('https://www.gutenberg.org/ebooks/345.epub3.images'), 345);
      expect(Gutenberg.ebookNumber('/ebooks/12?x=1'), 12);
      expect(Gutenberg.ebookNumber('urn:gutenberg:345:2'), 345);
      expect(Gutenberg.ebookNumber('https://www.gutenberg.org/ebooks/author/9'), isNull);
      expect(Gutenberg.ebookNumber('https://www.gutenberg.org/ebooks/12abc'), isNull);
    });

    test('urls and site check', () {
      expect(Gutenberg.searchUrl(' dracula '), 'https://www.gutenberg.org/ebooks/search.opds/?query=dracula');
      expect(Gutenberg.popularUrl, endsWith('?sort_order=downloads'));
      expect(Gutenberg.coverUrl(5), 'https://www.gutenberg.org/cache/epub/5/pg5.cover.medium.jpg');
      expect(Gutenberg.isSiteUrl('https://www.gutenberg.org/x'), isTrue);
      expect(Gutenberg.isSiteUrl('http://www.gutenberg.org/x'), isFalse);
      expect(Gutenberg.isSiteUrl('https://evil.example/x'), isFalse);
    });

    test('names, summaries and entries', () {
      expect(Gutenberg.displayName('Stoker, Bram'), 'Bram Stoker');
      expect(Gutenberg.displayName('Anonymous'), 'Anonymous');
      expect(Gutenberg.displayName('A, B, C'), 'A, B, C');
      expect(Gutenberg.summary('Title: x Summary: A tale. Reading Level: 5 EBook No.: 1'), 'A tale.');
      expect(Gutenberg.summary('nothing here'), isNull);
      final feed = OpdsFeed(navigation: const [
        OpdsNavLink(title: 'Dracula', href: 'https://www.gutenberg.org/ebooks/345.opds', summary: 'Stoker, Bram'),
        OpdsNavLink(title: 'Subject', href: 'https://www.gutenberg.org/ebooks/subject/3'),
        OpdsNavLink(title: 'Elsewhere', href: 'https://example.org/ebooks/9.opds'),
      ]);
      expect(Gutenberg.entries(feed), [const GutenbergEntry(number: 345, title: 'Dracula', author: 'Bram Stoker')]);
    });

    test('the pacer runs one at a time with a gap', () async {
      final pacer = GentleRequestPacer(gap: const Duration(milliseconds: 40));
      final starts = <DateTime>[];
      var running = 0;
      var most = 0;
      Future<int> job(int n) => pacer.run(() async {
            starts.add(DateTime.now());
            running++;
            most = running > most ? running : most;
            await Future<void>.delayed(const Duration(milliseconds: 5));
            running--;
            return n;
          });
      final results = await Future.wait([job(1), job(2), job(3)]);
      expect(results, [1, 2, 3]);
      expect(most, 1);
      expect(starts[1].difference(starts[0]).inMilliseconds, greaterThanOrEqualTo(40));
      expect(starts[2].difference(starts[1]).inMilliseconds, greaterThanOrEqualTo(40));
    });
  });
}
