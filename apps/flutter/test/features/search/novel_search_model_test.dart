import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/novel_records.dart';
import 'package:yorin/data/db/repositories/novel_repository.dart';
import 'package:yorin/domain/novels/book_catalogs.dart';
import 'package:yorin/features/novels/books/book_metadata_client.dart';
import 'package:yorin/features/novels/browse/novel_hub.dart';
import 'package:yorin/features/search/novel_search_view.dart';
import 'package:yorin/sources/novel/novel_models.dart';
import 'package:yorin/sources/novel/novel_site.dart';

LibraryNovel _novel(int id, String title) => LibraryNovel(
      novel: NovelRecord(id: id, sourceId: 1, url: '/$id', title: title),
      unread: 0,
      readCount: 0,
      totalChapters: 0,
      lastRead: 0,
      latestFetch: 0,
      categoryIds: const [],
      newChapters: 0,
      progress: 0,
    );

class _Challenge implements Exception {}

void main() {
  late Map<int, Completer<List<NovelItem>>> pending;
  late int bookCalls;

  NovelSearchModel model({List<LibraryNovel> library = const []}) => NovelSearchModel(
        NovelSearchBackend(
          sources: () => [(id: 1, name: 'Alpha'), (id: 2, name: 'Beta'), (id: 3, name: 'Gamma')],
          searchSource: (id, term) => (pending[id] = Completer<List<NovelItem>>()).future,
          searchBooks: (term) async {
            bookCalls++;
            return const BookSearchResults(books: [CatalogBook(title: 'Dune', authors: ['Herbert'], year: 1965)], failed: ['Google Books']);
          },
          library: () => library,
          failureOf: (id, error) => error is _Challenge
              ? NovelLoadFailure('check', challenge: Uri.parse('https://site.test/'))
              : NovelLoadFailure('$error'),
        ),
      );

  setUp(() {
    pending = {};
    bookCalls = 0;
  });

  test('below two characters nothing is searched', () async {
    final m = model();
    await m.search(' a ');
    expect(m.sections, isEmpty);
    expect(m.books, isA<NovelBooksIdle>());
    expect(bookCalls, 0);
  });

  test('the library matches by title; sources order by how they answered (iOS NovelSearchOrder)', () async {
    final m = model(library: [_novel(1, 'Dune Messiah'), _novel(2, 'Foundation')]);
    final run = m.search('dune');
    await Future<void>.delayed(Duration.zero);
    expect([for (final n in m.library) n.novel.title], ['Dune Messiah']);
    expect([for (final s in m.orderedSections) s.standing], everyElement(NovelSearchStanding.loading));

    pending[3]!.complete(const [NovelItem(name: 'Dune', path: '/d')]);
    pending[1]!.complete(const []);
    pending[2]!.completeError(_Challenge());
    await run;

    expect([for (final s in m.orderedSections) s.name], ['Gamma', 'Beta', 'Alpha']);
    expect(m.orderedSections[1].standing, NovelSearchStanding.needsCheck);
    expect(m.orderedSections.last.standing, NovelSearchStanding.empty);
    final books = m.books as NovelBooksDone;
    expect(books.results.books.single.title, 'Dune');
    expect(books.results.failed, ['Google Books']);
  });

  test('Retry searches that one source again, in place', () async {
    final m = model();
    final run = m.search('dune');
    await Future<void>.delayed(Duration.zero);
    pending[1]!.completeError(Exception('down'));
    pending[2]!.complete(const []);
    pending[3]!.complete(const []);
    await run;
    expect(m.sections.firstWhere((s) => s.id == 1).standing, NovelSearchStanding.failed);

    final retry = m.retry(1);
    expect(m.sections.firstWhere((s) => s.id == 1).standing, NovelSearchStanding.loading);
    pending[1]!.complete(const [NovelItem(name: 'Dune', path: '/d')]);
    await retry;
    expect(m.orderedSections.first.name, 'Alpha');
    expect(m.orderedSections.first.standing, NovelSearchStanding.results);
  });

  test('an answer to an older search is dropped', () async {
    final m = model();
    unawaited(m.search('dune'));
    await Future<void>.delayed(Duration.zero);
    final first = Map.of(pending);
    final second = m.search('foundation');
    await Future<void>.delayed(Duration.zero);
    first[1]!.complete(const [NovelItem(name: 'Old', path: '/o')]);
    for (final c in pending.values) {
      if (!c.isCompleted) c.complete(const []);
    }
    await second;
    expect(m.sections.every((s) => s.standing == NovelSearchStanding.empty), isTrue);
  });
}
