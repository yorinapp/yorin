import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/novels/hardcover.dart';

import 'novel_fixtures.dart';

class _Session implements HardcoverSession {
  _Session({this.token, this.userId});
  @override
  String? token;
  @override
  int? userId;
  String? username;

  @override
  void save({required String token, required int userId, required String username}) {
    this.token = token;
    this.userId = userId;
    this.username = username;
  }
}

Uint8List data(Object? value) => utf8Bytes(jsonEncode(value));

Map<String, dynamic> row({int status = 2, num? rating, List<Map<String, dynamic>>? reads, int? editionPages}) => {
      'id': 77,
      'status_id': status,
      'rating': rating,
      'updated_at': '2026-11-02T10:20:30.123456+00:00',
      'book': {'id': 9, 'slug': 'lantern-year', 'title': 'The Lantern Year', 'pages': 300, 'image': {'url': 'https://h.example/c.jpg'}},
      'edition': editionPages == null ? null : {'pages': editionPages},
      'user_book_reads': reads ?? [],
    };

void main() {
  test('status maps both ways', () {
    expect([for (var s = 1; s <= 5; s++) Hardcover.statusForStored(s)], [2, 3, 4, 5, 1]);
    expect([for (var s = 1; s <= 6; s++) Hardcover.storedStatusFor(s)], [5, 1, 2, 3, 4, 4]);
    expect(Hardcover.storedStatusFor(0), 1);
  });

  test('tokens are cleaned', () {
    expect(Hardcover.cleanToken('  "Bearer abc.def"  '), 'abc.def');
    expect(Hardcover.cleanToken("'bearer x'"), 'x');
    expect(Hardcover.cleanToken('plain'), 'plain');
    expect(Hardcover.cleanToken(''), '');
  });

  test('chapters and pages convert through a fraction', () {
    expect(Hardcover.chaptersForPagesRead(150, pages: 300, total: 10), 5);
    expect(Hardcover.chaptersForPagesRead(999, pages: 300, total: 10), 10);
    expect(Hardcover.chaptersForPagesRead(-4, pages: 300, total: 10), 0);
    expect(Hardcover.chaptersForPagesRead(5, pages: 0, total: 10), 0);
    expect(Hardcover.pagesForChapters(5, total: 10, pages: 300), 150);
    expect(Hardcover.pagesForChapters(50, total: 10, pages: 300), 300);
    expect(Hardcover.pagesForChapters(5, total: 0, pages: 300), 0);
  });

  test('rating is 0-5 in halves and clears at zero', () {
    expect(Hardcover.ratingForScore(8), 4.0);
    expect(Hardcover.ratingForScore(7.5), 3.75);
    expect(Hardcover.ratingForScore(10.4), 5.0);
    expect(Hardcover.ratingForScore(0), isNull);
    expect(Hardcover.ratingForScore(-3), isNull);
  });

  test('book urls', () {
    expect(Hardcover.bookUrl(slug: 'x', id: 4), 'https://hardcover.app/books/x');
    expect(Hardcover.bookUrl(slug: '', id: 4), 'https://hardcover.app/id/book/4');
    expect(Hardcover.bookUrl(id: 4), 'https://hardcover.app/id/book/4');
  });

  test('judge maps statuses and graphql errors', () {
    HardcoverErrorKind kind(int status, Object? body) {
      try {
        Hardcover.judge(status, data(body));
      } on HardcoverError catch (e) {
        return e.kind;
      }
      fail('no error');
    }

    expect(kind(401, {}), HardcoverErrorKind.unauthorized);
    expect(kind(403, {}), HardcoverErrorKind.api);
    expect(kind(429, {}), HardcoverErrorKind.rateLimited);
    expect(kind(503, {}), HardcoverErrorKind.network);
    expect(kind(404, {}), HardcoverErrorKind.api);
    expect(
      kind(200, {
        'errors': [
          {'message': 'x', 'extensions': {'code': 'invalid-jwt'}},
        ],
      }),
      HardcoverErrorKind.unauthorized,
    );
    expect(kind(200, {'errors': [{'message': 'Malformed JWT'}]}), HardcoverErrorKind.unauthorized);
    expect(kind(200, {'errors': [{'message': 'boom'}]}), HardcoverErrorKind.api);
    expect(() => Hardcover.judge(200, utf8Bytes('nope')), throwsA(isA<HardcoverError>()));
    expect(jsonDecode(utf8.decode(Hardcover.judge(200, data({'data': {'a': 1}})))), {'a': 1});
    expect(jsonDecode(utf8.decode(Hardcover.judge(200, data({})))), isEmpty);
  });

  test('rows become entries', () {
    final reading = HardcoverRows.entry(
      row(status: Hardcover.currentlyReading, rating: 3.5, editionPages: 200, reads: [
        {'id': 5, 'started_at': '2026-10-01', 'progress_pages': 100},
      ]),
      total: 10,
    )!;
    expect(reading.status, 1);
    expect(reading.progress, 5);
    expect(reading.score, 7);
    expect(reading.libraryId, 77);
    expect(reading.remoteId, 9);
    expect(reading.url, 'https://hardcover.app/books/lantern-year');
    expect(reading.cover, 'https://h.example/c.jpg');
    expect(reading.startDate, DateTime(2026, 10, 1).millisecondsSinceEpoch);
    expect(reading.updatedAt, DateTime.utc(2026, 11, 2, 10, 20, 30).millisecondsSinceEpoch);
    expect(HardcoverRows.entry(row(status: Hardcover.read), total: 12)!.progress, 12);
    expect(HardcoverRows.entry(row(status: Hardcover.wantToRead), total: 12)!.progress, 0);
    expect(HardcoverRows.entry(row(status: Hardcover.read), total: 12)!.status, 2);
    expect(HardcoverRows.entry({'id': 1}, total: 1), isNull);
  });

  test('search results parse from a string or an object', () {
    final results = {
      'hits': [
        {
          'document': {'id': '12', 'title': 'Moon', 'slug': 'moon', 'image': {'url': 'https://h.example/m.jpg'}, 'description': '', 'release_year': 2019},
        },
        {'document': {'id': 0, 'title': 'bad'}},
      ],
    };
    for (final value in [results, jsonEncode(results)]) {
      final hits = HardcoverApi.parseSearch({'search': {'results': value}});
      expect(hits.length, 1);
      expect(hits.single.remoteId, 12);
      expect(hits.single.summary, isNull);
      expect(hits.single.year, 2019);
      expect(hits.single.url, 'https://hardcover.app/books/moon');
    }
    expect(() => HardcoverApi.parseSearch({'search': {'error': 'nope'}}), throwsA(isA<HardcoverError>()));
  });

  test('login keeps the user id and name', () async {
    final session = _Session();
    final calls = <String>[];
    final api = HardcoverApi(
      session: session,
      transport: (token, query, variables) async {
        calls.add('$token|$variables');
        return data({
          'me': [
            {'id': 41, 'username': 'reader'},
          ],
        });
      },
    );
    await api.login(' "Bearer tok" ');
    expect(calls.single, 'tok|{}');
    expect(session.token, 'tok');
    expect(session.userId, 41);
    expect(session.username, 'reader');
    expect(api.isLoggedIn, isTrue);
    await expectLater(HardcoverApi(session: _Session(), transport: (_, _, _) async => data({})).login('  '), throwsA(isA<HardcoverError>()));
    await expectLater(
      HardcoverApi(session: _Session(), transport: (_, _, _) async => data({'me': []})).login('t'),
      throwsA(isA<HardcoverError>()),
    );
    await expectLater(
      HardcoverApi(session: _Session(), transport: (_, _, _) async => throw const HardcoverError.unauthorized()).login('t'),
      throwsA(isA<HardcoverError>().having((e) => e.kind, 'kind', HardcoverErrorKind.api)),
    );
  });

  test('save writes only what differs and sorts variable keys', () async {
    final session = _Session(token: 'tok', userId: 3);
    final sent = <String>[];
    final api = HardcoverApi(
      session: session,
      transport: (token, query, variables) async {
        sent.add('${query.split(' ').take(2).join(' ')}|$variables');
        if (query == Hardcover.find) {
          return data({
            'user_books': [
              row(status: Hardcover.wantToRead, rating: 2, editionPages: 300),
            ],
          });
        }
        if (query == Hardcover.update) {
          return data({
            'update_user_book': {
              'error': null,
              'user_book': row(status: Hardcover.currentlyReading, rating: 4, editionPages: 300, reads: [
                {'id': 5, 'started_at': '2026-11-01', 'progress_pages': 30},
              ]),
            },
          });
        }
        if (query == Hardcover.updateRead) return data({'update_user_book_read': {'error': null}});
        fail('unexpected query');
      },
    );
    final saved = await api.save(const HardcoverTrack(remoteId: 9, status: 1, progress: 5, total: 10, score: 8));
    expect(saved.libraryId, 77);
    expect(sent.length, 3);
    expect(sent[0], r'query ($book:|{"book":9,"user":3}');
    expect(sent[1], contains('"object":{"rating":4.0,"status_id":2}'));
    expect(sent[2], r'mutation ($id:|{"id":5,"object":{"progress_pages":150}}');
  });

  test('list pages until a short page and needs a login', () async {
    final session = _Session(token: 'tok', userId: 3);
    var pages = 0;
    final api = HardcoverApi(
      session: session,
      transport: (_, query, variables) async {
        pages++;
        return data({
          'user_books': [for (var i = 0; i < (pages == 1 ? Hardcover.perPage : 2); i++) row()],
        });
      },
    );
    expect((await api.list()).length, Hardcover.perPage + 2);
    expect(pages, 2);
    await expectLater(
      HardcoverApi(session: _Session(), transport: (_, _, _) async => data({})).list(),
      throwsA(isA<HardcoverError>().having((e) => e.kind, 'kind', HardcoverErrorKind.unauthorized)),
    );
  });
}
