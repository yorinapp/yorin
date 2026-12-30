import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/chapter_repository.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/domain/series_relink.dart';

SourceManga _r(String title, String url, {String? author}) => SourceManga(url: url, title: title, author: author);

void main() {
  group('SeriesRelink', () {
    test('only a 404 or 410 (or a missing value) says the link is stale', () {
      expect(SeriesRelink.isStaleLink(Exception('HTTP 404 from example.org')), isTrue);
      expect(SeriesRelink.isStaleLink(Exception('HTTP 410 from example.org')), isTrue);
      expect(SeriesRelink.isStaleLink(Exception('java.lang.NullPointerException: slug')), isTrue);
      expect(SeriesRelink.isStaleLink(Exception('HTTP 503 from example.org')), isFalse);
      expect(SeriesRelink.isStaleLink(Exception('HTTP 403 from example.org')), isFalse);
      expect(SeriesRelink.isStaleLink(Exception('Connection timed out')), isFalse);
    });

    test('one result with the same title, ignoring case and spacing, matches', () {
      final results = [_r('Other', '/o'), _r('  my   SERIES ', '/new')];
      expect(SeriesRelink.match('My Series', results)?.url, '/new');
      expect(SeriesRelink.match('', results), isNull);
    });

    test('none or several results of the title do not match, a repeated url counts once', () {
      expect(SeriesRelink.match('A', [_r('B', '/b')]), isNull);
      expect(SeriesRelink.match('A', [_r('A', '/1'), _r('A', '/2')]), isNull);
      expect(SeriesRelink.match('A', [_r('A', '/1'), _r('a', '/1')])?.url, '/1');
    });

    test('a known author drops results of another author and settles a tie', () {
      final results = [_r('A', '/1', author: 'Kim'), _r('A', '/2', author: 'Lee')];
      expect(SeriesRelink.match('A', results, author: ' lee ')?.url, '/2');
      expect(SeriesRelink.match('A', [_r('A', '/1', author: 'Kim')], author: 'Lee'), isNull);
      // A result without an author is not ruled out.
      expect(SeriesRelink.match('A', [_r('A', '/1')], author: 'Lee')?.url, '/1');
      expect(SeriesRelink.match('A', results), isNull);
    });
  });

  group('MangaRepository.relink', () {
    late YorinDatabase db;
    late MangaRepository mangas;
    late ChapterRepository chapters;

    setUp(() {
      db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
      mangas = MangaRepository(db);
      chapters = ChapterRepository(db);
    });
    tearDown(() => db.close());

    MangaRecord add(String url, {bool favorite = false}) =>
        mangas.save(MangaRecord(source: 1, url: url, title: 'A', favorite: favorite));

    test('points the entry at the new url and keeps its data', () {
      final mine = add('/old', favorite: true);
      expect(mangas.relink(mine.id!, '/new'), isTrue);
      expect(mangas.byId(mine.id!)?.url, '/new');
      expect(mangas.byId(mine.id!)?.favorite, isTrue);
    });

    test('an unused entry at the new url is taken over, a used one blocks it', () {
      final mine = add('/old', favorite: true);
      final unused = add('/new');
      expect(mangas.relink(mine.id!, '/new'), isTrue);
      expect(mangas.byId(unused.id!), isNull);

      final other = add('/taken', favorite: true);
      expect(mangas.relink(mine.id!, '/taken'), isFalse);
      expect(mangas.byId(mine.id!)?.url, '/new');
      expect(mangas.byId(other.id!), isNotNull);
    });

    test('an entry with a read chapter is not taken over', () {
      final mine = add('/old', favorite: true);
      final other = add('/new');
      chapters.insertAll([ChapterRecord(mangaId: other.id!, url: '/c', name: 'C', read: true)]);
      expect(mangas.relink(mine.id!, '/new'), isFalse);
    });
  });
}
