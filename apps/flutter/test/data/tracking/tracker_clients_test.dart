import 'package:yorin/data/tracking/clients/comick.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/tracking/clients/anilist.dart';
import 'package:yorin/data/tracking/clients/bangumi.dart';
import 'package:yorin/data/tracking/clients/hardcover.dart';
import 'package:yorin/data/tracking/clients/hikka.dart';
import 'package:yorin/data/tracking/clients/kitsu.dart';
import 'package:yorin/data/tracking/clients/mangaupdates.dart';
import 'package:yorin/data/tracking/clients/myanimelist.dart';
import 'package:yorin/data/tracking/clients/server_trackers.dart';
import 'package:yorin/data/tracking/clients/shikimori.dart';
import 'package:yorin/data/tracking/tracker_client.dart';
import 'package:yorin/data/tracking/tracker_config.dart';
import 'package:yorin/data/tracking/tracker_credentials.dart';
import 'package:yorin/data/tracking/tracker_http.dart';
import 'package:yorin/data/tracking/tracker_id.dart';
import 'package:yorin/data/tracking/tracker_models.dart';

class FakeRequest {
  FakeRequest(this.method, this.uri, this.body);
  final String method;
  final Uri uri;
  final String body;
}

/// Answers requests from a handler; `(status, json body)`.
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.handler);

  final (int, Object?) Function(FakeRequest request) handler;
  final List<FakeRequest> requests = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final request = FakeRequest(options.method, options.uri, options.data is String ? options.data as String : '');
    requests.add(request);
    final (status, body) = handler(request);
    return ResponseBody.fromString(body == null ? '' : jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

TrackerDeps deps(FakeAdapter adapter, {MemoryCredentialStore? store, void Function(TrackerId)? onExpired}) => TrackerDeps(
      http: TrackerHttp(dio: Dio(BaseOptions(responseType: ResponseType.plain, validateStatus: (_) => true))..httpClientAdapter = adapter),
      store: store ?? MemoryCredentialStore(),
      config: const TrackerConfig(),
      onExpired: onExpired ?? (_) {},
    );

void main() {
  test('Comick hid and stored number convert both ways', () {
    const hid = 'AbCdEfGh';
    expect(ComickClient.intToHid(ComickClient.hidToInt(hid)), hid);
    expect(ComickClient.hidToInt('AAAAAAAB'), 1);
  });

  group('AniList', () {
    test('token comes from the redirect fragment', () {
      expect(AniListClient.tokenFromRedirect(Uri.parse('mihon://anilist-auth#access_token=abc&token_type=Bearer&expires_in=1')), 'abc');
      expect(AniListClient.tokenFromRedirect(Uri.parse('mihon://anilist-auth')), isNull);
    });

    test('an invalid token is unauthorized', () {
      expect(AniListClient.isUnauthorized(401, const []), isTrue);
      expect(AniListClient.isUnauthorized(400, const ['Invalid token']), isTrue);
      expect(AniListClient.isUnauthorized(200, const ['other']), isFalse);
    });

    test('statuses map both ways', () {
      expect(AniListClient.statusFromApi('PLANNING'), 5);
      expect(AniListClient.statusToApi(6), 'REPEATING');
      expect(AniListClient.statusFromApi(null), 1);
    });

    test('a media becomes a search result', () {
      final media = AniListClient.parseMedia({
        'id': 30002,
        'title': {'userPreferred': 'Berserk', 'romaji': 'Berserk', 'english': 'Berserk (en)', 'native': 'ベルセルク'},
        'synonyms': ['Berserk Manga'],
        'coverImage': {'large': 'https://x/c.jpg'},
        'format': 'ONE_SHOT',
        'status': 'RELEASING',
        'chapters': null,
        'startDate': {'year': 1989},
      });
      expect(media.id, 30002);
      expect(media.title, 'Berserk');
      expect(media.format, 'ONE-SHOT');
      expect(media.status, 'Releasing');
      expect(media.year, 1989);
      expect(media.altTitles, ['Berserk (en)', 'ベルセルク', 'Berserk Manga']);
      expect(media.url, 'https://anilist.co/manga/30002');
    });

    test('logs in, binds a new entry and updates it', () async {
      final store = MemoryCredentialStore();
      final adapter = FakeAdapter((r) {
        if (r.body.contains('Viewer')) {
          return (200, {'data': {'Viewer': {'id': 42, 'mediaListOptions': {'scoreFormat': 'POINT_100'}}}});
        }
        if (r.body.contains('mediaList(')) {
          return (200, {'data': {'Page': {'mediaList': []}}});
        }
        if (r.body.contains('mutation AddManga')) {
          return (200, {'data': {'SaveMediaListEntry': {'id': 7, 'status': 'CURRENT'}}});
        }
        return (200, {'data': {'SaveMediaListEntry': {'id': 7}}});
      });
      final client = AniListClient(deps(adapter, store: store));
      await client.load();
      expect(client.isLoggedIn, isFalse);
      await client.completeOAuth(Uri.parse('mihon://anilist-auth#access_token=tok&token_type=Bearer'));
      expect(client.isLoggedIn, isTrue);
      expect(client.scoreChoices.length, 101);
      expect(store.values['tracker.aniList.token'], 'tok');

      final media = const TrackerMedia(tracker: TrackerId.aniList, id: 5, title: 'X', chapters: 20, url: 'https://anilist.co/manga/5');
      final track = await client.bind(media, 3);
      expect(track.libraryId, 7);
      expect(track.mangaId, 3);
      expect(track.status, 1);
      expect(track.totalChapters, 20);

      await client.update(track.copyWith(lastChapterRead: 4, score: 80));
      final update = jsonDecode(adapter.requests.last.body) as Map;
      expect((update['variables'] as Map)['progress'], 4);
      expect((update['variables'] as Map)['score'], 80);
      expect((update['variables'] as Map)['status'], 'CURRENT');

      // A fresh client reads the saved login.
      final again = AniListClient(deps(adapter, store: store));
      await again.load();
      expect(again.isLoggedIn, isTrue);
    });

    test('a rejected token expires the login', () async {
      final expired = <TrackerId>[];
      final adapter = FakeAdapter((r) => (401, null));
      final store = MemoryCredentialStore()..values.addAll({'tracker.aniList.token': 't', 'tracker.aniList.user_id': '1'});
      final client = AniListClient(deps(adapter, store: store, onExpired: expired.add));
      await client.load();
      await expectLater(
        client.search('x'),
        throwsA(isA<TrackerException>().having((e) => e.kind, 'kind', TrackerErrorKind.loginExpired)),
      );
      expect(expired, [TrackerId.aniList]);
    });
  });

  group('MyAnimeList', () {
    test('the login URL is PKCE plain and carries the state', () {
      final client = MyAnimeListClient(deps(FakeAdapter((_) => (200, null))));
      final uri = client.authorizeUriFor('verifier', 'st');
      expect(uri.host, 'myanimelist.net');
      expect(uri.queryParameters['code_challenge'], 'verifier');
      expect(uri.queryParameters['code_challenge_method'], 'plain');
      expect(uri.queryParameters['state'], 'st');
      expect(uri.queryParameters.containsKey('redirect_uri'), isFalse);
      expect(MyAnimeListClient.makeCodeVerifier().length, greaterThanOrEqualTo(64));
    });

    test('the redirect code needs the right state', () {
      final ok = Uri.parse('mihon://myanimelist-auth?code=abc&state=s1');
      expect(MyAnimeListClient.authCode(ok, 's1'), 'abc');
      expect(MyAnimeListClient.authCode(ok, 'other'), isNull);
      expect(MyAnimeListClient.authError(Uri.parse('mihon://myanimelist-auth?error=access_denied&error_description=No+way')), 'No way');
      expect(MyAnimeListClient.authError(ok), isNull);
    });

    test('statuses, rereading and list status', () {
      expect(MyAnimeListClient.statusToApi(7), 'reading');
      expect(MyAnimeListClient.statusFromApi('reading', rereading: true), 7);
      expect(MyAnimeListClient.statusFromApi('plan_to_read'), 6);
      final track = TrackRecord(mangaId: 1, syncId: 1, mediaId: 9, title: 'T');
      final applied = MyAnimeListClient.applyListStatus({
        'status': 'completed',
        'score': 9,
        'num_chapters_read': 12,
        'is_rereading': false,
        'start_date': '2024-01-02',
      }, track);
      expect(applied.status, 2);
      expect(applied.score, 9);
      expect(applied.lastChapterRead, 12);
      expect(isoDayFromMillis(applied.startDate), '2024-01-02');
      expect(applied.finishDate, 0);
    });

    test('search leaves novels out, or keeps only them', () {
      final body = {
        'data': [
          {'node': {'id': 1, 'title': 'Manga', 'media_type': 'manga', 'num_chapters': 0}},
          {'node': {'id': 2, 'title': 'Novel', 'media_type': 'light_novel', 'num_chapters': 5}},
        ],
      };
      expect(MyAnimeListClient.parseSearch(body).map((m) => m.title), ['Manga']);
      expect(MyAnimeListClient.parseSearch(body, novels: true).map((m) => m.title), ['Novel']);
      final first = MyAnimeListClient.parseSearch(body).first;
      expect(first.chapters, isNull);
      expect(first.url, 'https://myanimelist.net/manga/1');
    });
  });

  group('Kitsu', () {
    test('library entries come with their manga', () {
      final tracks = KitsuClient.parseEntries({
        'data': [
          {
            'id': '555',
            'attributes': {
              'status': 'planned',
              'progress': 3,
              'ratingTwenty': 15,
              'startedAt': '2024-02-03T04:05:06.000Z',
              'private': true,
            },
            'relationships': {'manga': {'data': {'id': '77', 'type': 'manga'}}},
          },
        ],
        'included': [
          {'id': '77', 'attributes': {'canonicalTitle': 'Kitsu Title', 'chapterCount': 40}},
        ],
      }, 4);
      final t = tracks.single;
      expect(t.mediaId, 555);
      expect(t.libraryId, 555);
      expect(t.mangaId, 4);
      expect(t.status, 5);
      expect(t.score, 7.5);
      expect(t.totalChapters, 40);
      expect(t.trackingUrl, 'https://kitsu.io/manga/77');
      expect(t.isPrivate, isTrue);
      expect(t.startDate, greaterThan(0));
    });

    test('search hits, novels left out', () {
      final results = KitsuClient.parseSearch({
        'hits': [
          {'id': 1, 'canonicalTitle': 'A', 'subtype': 'manga', 'chapterCount': 10, 'startDate': '2001-05-05', 'endDate': '2002-01-01'},
          {'id': 2, 'canonicalTitle': 'B', 'subtype': 'novel'},
        ],
      });
      expect(results.length, 1);
      expect(results.first.status, 'Finished');
      expect(results.first.year, 2001);
      expect(results.first.format, 'Manga');
    });

    test('expiry is an hour early', () {
      final now = DateTime.fromMillisecondsSinceEpoch(1000 * 10000);
      expect(KitsuClient.isExpired({'created_at': 0, 'expires_in': 20000}, now: now), isFalse);
      expect(KitsuClient.isExpired({'created_at': 0, 'expires_in': 12000}, now: now), isTrue);
    });

    test('update response dates win, a missing one only clears an unset one', () {
      final track = TrackRecord(mangaId: 1, syncId: 3, mediaId: 1, title: 't', startDate: 5);
      final out = KitsuClient.applyUpdateResponse({
        'data': {'attributes': {'startedAt': null, 'finishedAt': '2024-01-01T00:00:00.000Z'}},
      }, track);
      expect(out.startDate, 5);
      expect(out.finishDate, greaterThan(0));
    });
  });

  group('MangaUpdates', () {
    test('search results', () {
      final results = MangaUpdatesClient.parseSearch({
        'results': [
          {
            'record': {
              'series_id': 12,
              'title': 'A &amp; B',
              'image': {'url': {'original': 'https://x/i.jpg'}},
              'type': 'Manga',
              'year': '2010',
              'description': 'It&#039;s',
            },
          },
          {'record': {'title': 'no id'}},
        ],
      });
      expect(results.length, 1);
      expect(results.first.title, 'A & B');
      expect(results.first.summary, "It's");
      expect(results.first.year, 2010);
      expect(results.first.url, 'https://www.mangaupdates.com/series.html?id=12');
    });

    test('a list item is the status and progress; an empty answer is not on a list', () {
      final track = TrackRecord(mangaId: 1, syncId: 7, mediaId: 12, title: 'Old');
      final out = MangaUpdatesClient.applyListItem({
        'list_id': 2,
        'status': {'chapter': 33},
        'series': {'title': 'New &amp; Better'},
      }, track)!;
      expect(out.status, 2);
      expect(out.lastChapterRead, 33);
      expect(out.title, 'New & Better');
      expect(MangaUpdatesClient.applyListItem(const {}, track), isNull);
    });
  });

  group('other trackers', () {
    test('Shikimori statuses', () {
      expect(ShikimoriClient.statusToApi(5), 'planned');
      expect(ShikimoriClient.statusFromApi('rewatching'), 6);
      final media = ShikimoriClient.parseManga({
        'id': 2,
        'name': 'Berserk',
        'chapters': 0,
        'kind': 'manga',
        'status': 'ongoing',
        'airedOn': {'date': '1989-08-25'},
        'poster': {'mainUrl': 'https://x/p.jpg'},
        'url': 'https://shikimori.one/mangas/2-berserk',
      });
      expect(media.year, 1989);
      expect(media.chapters, isNull);
      expect(media.url, 'https://shikimori.one/mangas/2-berserk');
    });

    test('Bangumi statuses are the collection types', () {
      expect(BangumiClient.statusToApi(3), 3);
      expect(BangumiClient.statusFromApi(null), 1);
      expect(BangumiClient.parseSubject({'id': 1, 'name': 'n', 'name_cn': '', 'platform': 'TV'}), isNull);
      final subject = BangumiClient.parseSubject({
        'id': 1,
        'name': 'Original',
        'name_cn': '中文',
        'summary': ' s ',
        'date': '2020-01-01',
        'eps': 12,
        'images': {'common': 'https://x/c.jpg'},
        'platform': '漫画',
      })!;
      expect(subject.title, '中文');
      expect(subject.summary, '作品原名：Original\ns');
      expect(subject.year, 2020);
      expect(subject.url, 'https://bangumi.tv/subject/1');
    });

    test('Hikka ids are stable and non-negative, slugs come from the url', () {
      final a = HikkaClient.numberFromSlug('berserk-8c1f1d');
      expect(a, HikkaClient.numberFromSlug('berserk-8c1f1d'));
      expect(a, isNot(HikkaClient.numberFromSlug('other')));
      expect(a, greaterThanOrEqualTo(0));
      expect(HikkaClient.slugFromUrl('https://hikka.io/manga/berserk-8c1f1d'), 'berserk-8c1f1d');
      expect(HikkaClient.slugFromUrl('https://hikka.io'), isNull);
      expect(HikkaClient.statusToApi(5), 'reading');
      expect(HikkaClient.statusFromApi('planned'), 4);
    });

    test('server trackers recognise their own urls and link by progress', () {
      final adapter = FakeAdapter((_) => (200, null));
      expect(KomgaClient(deps(adapter)).acceptsUrl('https://k/api/v1/series/0AB'), isTrue);
      expect(KomgaClient(deps(adapter)).acceptsUrl('https://example.com/manga/1'), isFalse);
      expect(SuwayomiClient(deps(adapter)).acceptsUrl('/manga/12'), isTrue);
      expect(SuwayomiClient(deps(adapter)).acceptsUrl('https://s/api/v1/series/1'), isFalse);
      expect(KavitaClient.apiFromUrl('https://kv.example/api/Series/12'), 'https://kv.example/api');
      expect(KavitaClient.seriesIdFromUrl('https://kv.example/api/Series/12'), 12);
      expect(SuwayomiClient.mangaIdFromUrl('/manga/34'), 34);
      expect(TrackerId.komga.isEnhanced, isTrue);
    });
  });

  group('Hardcover', () {
    test('a pasted token is cleaned', () {
      expect(Hardcover.cleanToken('  "Bearer abc.def"  '), 'abc.def');
      expect(Hardcover.cleanToken("'bearer xyz'"), 'xyz');
      expect(Hardcover.cleanToken(''), '');
    });

    test('statuses map both ways', () {
      expect(Hardcover.statusForStored(5), Hardcover.wantToRead);
      expect(Hardcover.statusForStored(1), Hardcover.currentlyReading);
      expect(Hardcover.statusForStored(2), Hardcover.read);
      expect(Hardcover.storedStatus(Hardcover.ignored), 4);
      expect(Hardcover.storedStatus(Hardcover.paused), 3);
    });

    test('chapters and pages convert through a fraction', () {
      expect(Hardcover.chaptersForPages(150, 300, 20), 10);
      expect(Hardcover.chaptersForPages(500, 300, 20), 20);
      expect(Hardcover.chaptersForPages(10, 0, 20), 0);
      expect(Hardcover.pagesForChapters(10, 20, 300), 150);
      expect(Hardcover.pagesForChapters(30, 20, 300), 300);
      expect(Hardcover.pagesForChapters(1, 0, 300), 0);
    });

    test('rating is half steps up to five', () {
      expect(Hardcover.ratingForScore(8), 4.0);
      // As iOS HardcoverTests: a whole 0-10 score halves (7 -> 3.5); iOS does not snap 7.5 to a half step.
      expect(Hardcover.ratingForScore(7), 3.5);
      expect(Hardcover.ratingForScore(0), isNull);
      expect(Hardcover.ratingForScore(20), 5.0);
    });

    test('a user_books row is an entry', () {
      final entry = HardcoverRows.entry({
        'id': 77,
        'status_id': 2,
        'rating': 4.5,
        'book': {'id': 5, 'slug': 'dune', 'title': 'Dune', 'pages': 600},
        'edition': {'pages': 500},
        'user_book_reads': [
          {'id': 1, 'started_at': '2024-05-01', 'progress_pages': 250},
        ],
      }, 3, total: 40)!;
      expect(entry.mediaId, 5);
      expect(entry.libraryId, 77);
      expect(entry.status, 1);
      expect(entry.score, 9);
      expect(entry.lastChapterRead, 20, reason: '250 of the edition\'s 500 pages over 40 chapters');
      expect(entry.trackingUrl, 'https://hardcover.app/books/dune');
      expect(entry.startDate, greaterThan(0));
    });

    test('search documents', () {
      final hits = HardcoverClient.parseSearch({
        'search': {
          'results': jsonEncode({
            'hits': [
              {'document': {'id': '9', 'title': 'Book', 'slug': 'book', 'release_year': 2019, 'image': {'url': 'https://x/i.jpg'}}},
              {'document': {'id': 0, 'title': 'bad'}},
            ],
          }),
        },
      });
      expect(hits.length, 1);
      expect(hits.first.id, 9);
      expect(hits.first.year, 2019);
    });
  });

  group('shared client helpers', () {
    test('PKCE S256 and random strings', () {
      // RFC 7636 appendix B.
      expect(pkceS256('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'), 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM');
      expect(randomUrlSafe(16), isNot(randomUrlSafe(16)));
      expect(randomUrlSafe(16).contains('='), isFalse);
    });

    test('redirect parameters come from the query or the fragment', () {
      expect(redirectParameter(Uri.parse('a://b?x=1'), 'x'), '1');
      expect(redirectParameter(Uri.parse('a://b#x=2&y=3'), 'x'), '2');
      expect(redirectParameter(Uri.parse('a://b'), 'x'), isNull);
    });

    test('capitalizedWords', () {
      expect(capitalizedWords('on_hold'), 'On Hold');
    });
  });
}
