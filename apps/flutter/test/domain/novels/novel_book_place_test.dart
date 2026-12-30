import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/repositories/novel_book_place_store.dart';
import 'package:yorin/data/db/repositories/novel_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/domain/novels/novel_book_place.dart';

import 'novel_fixtures.dart';

/// `contracts/fixtures/novels/download/replace-cases.json` (iOS `NovelBookPlace`), on the rules alone and over the
/// database (`novelBookDownloaded`, `placeDownloadedBooks`).
void main() {
  final fixture = fixtureJson('download/replace-cases.json') as Map<String, dynamic>;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();

  NovelBookPlaceEntry entryOf(Map<String, dynamic> e) => NovelBookPlaceEntry(
        id: e['id'] as int,
        sourceId: int.parse(e['sourceId'] as String),
        url: e['url'] as String,
        downloaded: e['downloaded'] as bool,
        chapterCount: e['chapterCount'] as int,
        favorite: e['favorite'] as bool,
        dateAdded: e['dateAdded'] as int,
        categories: [for (final c in e['categories'] as List) c as int],
        tracks: [
          for (final t in e['tracks'] as List)
            NovelBookPlaceTrack(tracker: t['tracker'] as int, remoteId: t['remoteId'] as int),
        ],
        details: e['details'] as String?,
      );

  Map<String, Object?> summary(NovelBookPlaceEntry e) => {
        'id': e.id,
        'favorite': e.favorite,
        'dateAdded': e.dateAdded,
        'categories': e.categories,
        'tracks': [for (final t in e.tracks) {'tracker': t.tracker, 'remoteId': t.remoteId}],
        'details': e.details,
      };

  Map<String, Object?> expectedOf(Map<String, dynamic> e) => {
        'id': e['id'],
        'favorite': e['favorite'],
        'dateAdded': e['dateAdded'],
        'categories': [for (final c in e['categories'] as List) c],
        'tracks': [for (final t in e['tracks'] as List) {'tracker': t['tracker'], 'remoteId': t['remoteId']}],
        'details': e['details'],
      };

  group('rules', () {
    for (final c in cases) {
      test(c['name'], () {
        final entries = [for (final e in c['entries'] as List) entryOf(e as Map<String, dynamic>)];
        final expected = c['expected'] as Map<String, dynamic>;
        if (c['op'] == 'download') {
          final web = entries.firstWhere((e) => e.id == c['web']);
          final book = entries.firstWhere((e) => e.id == c['book']);
          final navigate = NovelBookPlace.afterDownload(web, book, now: c['now'] as int);
          expect(navigate.name, expected['navigate']);
        } else {
          NovelBookPlace.cleanup(entries);
          // Idempotent: a second pass changes nothing.
          final once = [for (final e in entries) summary(e)];
          NovelBookPlace.cleanup(entries);
          expect([for (final e in entries) summary(e)], once);
        }
        entries.sort((a, b) => a.id.compareTo(b.id));
        expect(
          [for (final e in entries) summary(e)],
          [for (final e in expected['entries'] as List) expectedOf(e as Map<String, dynamic>)],
        );
      });
    }
  });

  group('over the database', () {
    late YorinDatabase db;
    late NovelRepository repo;

    setUp(() {
      db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
      repo = NovelRepository(db);
    });

    void seed(List<Map<String, dynamic>> entries) {
      final raw = db.raw;
      final categories = {for (final e in entries) ...(e['categories'] as List).cast<int>()};
      for (final c in categories) {
        raw.execute('INSERT INTO novel_category (_id, name) VALUES (?, ?)', [c, 'C$c']);
      }
      for (final e in entries) {
        final id = e['id'] as int;
        raw.execute(
          'INSERT INTO novel (_id, source_id, url, title, favorite, date_added, file_path) VALUES (?, ?, ?, ?, ?, ?, ?)',
          [id, int.parse(e['sourceId'] as String), e['url'], 'N$id', e['favorite'] == true ? 1 : 0, e['dateAdded'], e['downloaded'] == true ? 'books/$id.epub' : null],
        );
        for (var i = 0; i < (e['chapterCount'] as int); i++) {
          raw.execute('INSERT INTO novel_chapter (novel_id, url, name) VALUES (?, ?, ?)', [id, 'c$i', 'C$i']);
        }
        for (final c in (e['categories'] as List).cast<int>()) {
          raw.execute('INSERT INTO novel_categories (novel_id, category_id) VALUES (?, ?)', [id, c]);
        }
        for (final t in e['tracks'] as List) {
          raw.execute('INSERT INTO novel_track (novel_id, tracker_id, remote_id) VALUES (?, ?, ?)', [id, t['tracker'], t['remoteId']]);
        }
        if (e['details'] != null) {
          raw.execute('INSERT INTO novel_external_id (novel_id, provider, value) VALUES (?, ?, ?)', [id, 'details', e['details']]);
        }
      }
    }

    Map<String, Object?> row(int id) {
      final raw = db.raw;
      final n = raw.select('SELECT favorite, date_added FROM novel WHERE _id = ?', [id]).first;
      final details = raw.select("SELECT value FROM novel_external_id WHERE novel_id = ? AND provider = 'details'", [id]);
      return {
        'id': id,
        'favorite': (n['favorite'] as int) != 0,
        'dateAdded': n['date_added'],
        'categories': [
          for (final r in raw.select('SELECT category_id FROM novel_categories WHERE novel_id = ? ORDER BY category_id', [id]))
            r['category_id'],
        ],
        'tracks': [
          for (final r in raw.select('SELECT tracker_id, remote_id FROM novel_track WHERE novel_id = ? ORDER BY tracker_id', [id]))
            {'tracker': r['tracker_id'], 'remoteId': r['remote_id']},
        ],
        'details': details.isEmpty ? null : details.first['value'],
      };
    }

    for (final c in cases) {
      test(c['name'], () {
        final entries = (c['entries'] as List).cast<Map<String, dynamic>>();
        seed(entries);
        final expected = c['expected'] as Map<String, dynamic>;
        if (c['op'] == 'download') {
          final navigate = repo.novelBookDownloaded(webId: c['web'] as int, bookId: c['book'] as int, now: c['now'] as int);
          expect(navigate.name, expected['navigate']);
        } else {
          repo.placeDownloadedBooks();
          expect(repo.placeDownloadedBooks(), 0);
        }
        expect(
          [for (final e in entries) row(e['id'] as int)],
          [for (final e in expected['entries'] as List) expectedOf(e as Map<String, dynamic>)],
        );
      });
    }
  });
}
