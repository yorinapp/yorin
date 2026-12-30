// Novel Updates and NovelList: the pages and answers are small invented samples in the shape the sites use (a port of
// iOS `NovelSitesTests` and `NovelSiteFixesTests`).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/tracking/clients/novel_site_clients.dart';
import 'package:yorin/data/tracking/clients/novel_sites.dart';
import 'package:yorin/data/tracking/tracker_client.dart';
import 'package:yorin/data/tracking/tracker_config.dart';
import 'package:yorin/data/tracking/tracker_credentials.dart';
import 'package:yorin/data/tracking/tracker_http.dart';
import 'package:yorin/data/tracking/tracker_id.dart';
import 'package:yorin/data/tracking/tracker_models.dart';

class Session implements NovelWebSession {
  Session([this.value = 'secret']);
  String? value;
  @override
  bool get isLoggedIn => value != null;
  @override
  String? secret() => value;
  @override
  void save(String secret) => value = secret;
}

class Script {
  Script(this.answer);
  final NovelWebReply Function(NovelWebRequest) answer;
  final List<NovelWebRequest> sent = [];

  Future<NovelWebReply> transport(NovelWebRequest request) async {
    sent.add(request);
    return answer(request);
  }
}

NovelRequestGate noPause() => NovelRequestGate(pause: Duration.zero);

const searchHtml = '''
<html><body>
<div class="search_main_box_nu">
  <div class="search_img_nu"><img src="/img/a.jpg"></div>
  <div class="search_body_nu">
    <div class="search_title"><span class="rl_icons_en" id="sid1234"></span>
      <a href="https://www.novelupdates.com/series/sample-one/">Sample One</a></div>
  </div>
</div>
<div class="search_main_box_nu">
  <div class="search_title"><a href="/series/no-id/">No Id</a></div>
</div>
<div class="search_main_box_nu">
  <div class="search_title"><span id="sid55"></span><a href="/series/sample-two/">Sample Two</a></div>
</div>
</body></html>
''';

String jwt(int exp) {
  String part(String text) => base64Url.encode(utf8.encode(text)).replaceAll('=', '');
  return 'eyJ${part('{"alg":"x"}')}.${part('{"exp":$exp}')}.sig';
}

class FakeCookies implements NovelWebCookies {
  String? current;
  final List<String> cleared = [];
  @override
  Future<String?> header(Uri url) async => current;
  @override
  Future<void> clear(String host) async {
    cleared.add(host);
    current = null;
  }
}

void main() {
  group('Novel Updates pages', () {
    test('search keeps numeric ids and drops the others', () {
      final hits = NovelUpdatesPages.parseSearch(searchHtml);
      expect(hits.map((h) => h.id), [1234, 55]);
      expect(hits.map((h) => h.title), ['Sample One', 'Sample Two']);
      expect(hits[0].url, 'https://www.novelupdates.com/series/sample-one/');
      expect(hits[0].cover, 'https://www.novelupdates.com/img/a.jpg');
      expect(hits[1].url, 'https://www.novelupdates.com/series/sample-two/');
      expect(NovelUpdatesPages.parseSearch('<html>nothing</html>'), isEmpty);
    });

    test('series id from the shortlink, the stats link or the input', () {
      expect(NovelUpdatesPages.parseSeriesId('<link rel="shortlink" href="https://www.novelupdates.com/?p=4321">'), 4321);
      expect(NovelUpdatesPages.parseSeriesId('<a href="/activity-stats/?seriesid=99">x</a>'), 99);
      expect(NovelUpdatesPages.parseSeriesId('<input id="mypostid" value="12">'), 12);
      expect(NovelUpdatesPages.parseSeriesId('<p>none</p>'), isNull);
    });

    test('listing is not listed, a list or unknown', () {
      expect(NovelUpdatesPages.parseListing('<div class="sticon"><img src="/i/addme.png"></div>'), const NovelUpdatesListing.notListed());
      expect(
        NovelUpdatesPages.parseListing('<div class="sticon"><span class="sttitle"><a href="/reading-list/?list=3">On Hold</a></span></div>'),
        const NovelUpdatesListing.on(3),
      );
      expect(NovelUpdatesPages.parseListing('<div>login please</div>'), const NovelUpdatesListing.unknown());
      expect(NovelUpdatesPages.parseListing('<div class="sticon"><b>?</b></div>'), const NovelUpdatesListing.unknown());
    });

    test('lists map to statuses and back', () {
      expect([0, 1, 2, 3, 4, 9].map(NovelUpdatesPages.statusOfList), [1, 2, 5, 3, 4, 1]);
      expect([1, 2, 3, 4, 5, 6].map(NovelUpdatesPages.listOfStatus), [0, 1, 3, 4, 2, 0]);
    });

    test('notes parse with the stray zero and refuse other answers', () {
      expect(NovelUpdatesPages.parseNotes('{"notes":"love it","tags":"a,b"}0'), const NovelUpdatesNotes(notes: 'love it', tags: 'a,b'));
      expect(NovelUpdatesPages.parseNotes('<html>login</html>'), isNull);
      expect(NovelUpdatesPages.parseNotes('{"other":1}'), isNull);
      expect(NovelUpdatesPages.parseNotes('{broken'), isNull);
    });

    test('progress lives in the notes', () {
      expect(NovelUpdatesPages.progressOfNotes('x\nTotal chapters read: 12'), 12);
      expect(NovelUpdatesPages.progressOfNotes('nothing'), 0);
      expect(NovelUpdatesPages.withProgress('', chapters: 5), 'total chapters read: 5');
      expect(NovelUpdatesPages.withProgress('note', chapters: 5), 'note\ntotal chapters read: 5');
      expect(NovelUpdatesPages.withProgress('note<br/>more', chapters: 5), 'note<br/>more<br/>total chapters read: 5');
      expect(NovelUpdatesPages.withProgress('a total chapters read: 3 b', chapters: 9), 'a total chapters read: 9 b');
    });

    test('challenge and cookie', () {
      expect(NovelUpdatesPages.isChallenge(code: 403, body: ''), isTrue);
      expect(NovelUpdatesPages.isChallenge(code: 200, body: '<title>Just a moment...</title>'), isTrue);
      expect(NovelUpdatesPages.isChallenge(code: 200, body: 'ok'), isFalse);
      expect(NovelUpdatesPages.isLoggedInCookie('a=1; wordpress_logged_in_x=2'), isTrue);
      expect(NovelUpdatesPages.isLoggedInCookie('a=1'), isFalse);
      expect(NovelUpdatesPages.isLoggedInCookie(null), isFalse);
    });
  });

  group('Novel Updates api', () {
    test('searches with the cookie, one request at a time', () async {
      final script = Script((_) => const NovelWebReply(200, searchHtml));
      final api = NovelUpdatesApi(session: Session('c=1'), transport: script.transport, gate: noPause());
      final hits = await api.search('sample one');
      expect(hits.map((h) => h.remoteId), [1234, 55]);
      final request = script.sent.first;
      expect(request.header('Cookie'), 'c=1');
      expect(request.url, contains('sh=sample%20one'));
    });

    test('needs a login on a challenge or no session', () async {
      final blocked = Script((_) => const NovelWebReply(403, ''));
      final api = NovelUpdatesApi(session: Session(), transport: blocked.transport, gate: noPause());
      await expectLater(api.search('x'), throwsA(const NovelSiteError.needsLogin('Novel Updates')));
      final none = NovelUpdatesApi(session: Session(null), transport: blocked.transport, gate: noPause());
      await expectLater(none.search('x'), throwsA(const NovelSiteError.needsLogin('Novel Updates')));
      final blank = NovelUpdatesApi(session: Session(), transport: blocked.transport, gate: noPause());
      expect(await blank.search('  '), isEmpty);
    });

    test('entry reads the list and the notes', () async {
      final script = Script((request) {
        if (request.method == 'POST') return const NovelWebReply(200, '{"notes":"total chapters read: 7","tags":""}0');
        return const NovelWebReply(200, '<div class="sticon"><span class="sttitle"><a href="/?list=2">Plan</a></span></div>');
      });
      final api = NovelUpdatesApi(session: Session(), transport: script.transport, gate: noPause());
      final entry = (await api.entry(remoteId: 5))!;
      expect(entry.status, 5);
      expect(entry.progress, 7);
      expect(entry.remoteUrl, endsWith('/?p=5'));
      final logged = Script((_) => const NovelWebReply(200, '<div>login</div>'));
      final out = NovelUpdatesApi(session: Session(), transport: logged.transport, gate: noPause());
      await expectLater(out.entry(remoteId: 5), throwsA(const NovelSiteError.needsLogin('Novel Updates')));
    });

    test('writes the list once and the notes only when they differ', () async {
      final script = Script((request) {
        if ((request.body ?? '').contains('wi_notestagsfic')) return const NovelWebReply(200, '{"notes":"hello","tags":"t"}0');
        return const NovelWebReply(200, '');
      });
      final api = NovelUpdatesApi(session: Session(), transport: script.transport, gate: noPause());
      const track = NovelSiteTrack(remoteId: 9, status: 1, lastChapterRead: 4, score: 0, remoteUrl: '');
      await api.save(track);
      expect(script.sent[0].url, endsWith('/updatelist.php?sid=9&lid=0&act=move'));
      final form = script.sent.last.body!;
      expect(form, contains('action=wi_rlnotes'));
      expect(form, contains('strTags=t'));
      expect(form, contains('strNotes=hello%0Atotal%20chapters%20read%3A%204'));
      // The same state again doesn't move the series again (the stub's notes still lack the count, so it writes)
      final count = script.sent.length;
      await api.save(track);
      expect(script.sent.skip(count).any((r) => r.url.contains('updatelist')), isFalse);
      // Notes that already carry the count are not written
      final current = Script((_) => const NovelWebReply(200, '{"notes":"total chapters read: 4","tags":""}0'));
      final same = NovelUpdatesApi(session: Session(), transport: current.transport, gate: noPause());
      await same.save(track);
      expect(current.sent.any((r) => (r.body ?? '').contains('wi_rlnotes')), isFalse);
    });
  });

  group('NovelList', () {
    test('token from the session cookie in any shape', () {
      final token = jwt(4000000000);
      final json = '{"access_token":"$token","refresh_token":"r"}';
      final blob = 'base64-${base64.encode(utf8.encode(json))}';
      expect(NovelListAuth.tokenFromCookies('a=b; novellist=$blob'), token);
      final chunked = 'novellist.1=${blob.substring(30)}; novellist.0=${blob.substring(0, 30)}';
      expect(NovelListAuth.tokenFromCookies(chunked), token);
      expect(NovelListAuth.tokenFromCookies('novellist=Bearer $token'), token);
      expect(NovelListAuth.tokenFromCookies('a=b'), isNull);
      expect(NovelListAuth.tokenFromCookies(null), isNull);
      // A first chunk alone is enough: the token is at the start
      expect(NovelListAuth.tokenFromCookies('novellist.0=${blob.substring(0, 7 + 4 * 25)}'), token);
    });

    test('expiry', () {
      expect(NovelListAuth.expiresAt(jwt(1000)), 1000);
      expect(NovelListAuth.isExpired(jwt(1000), now: 990), isTrue);
      expect(NovelListAuth.isExpired(jwt(1000), now: 900), isFalse);
      expect(NovelListAuth.isExpired('not.a.token'), isFalse);
    });

    test('the remote id is the first 60 bits and the url carries the uuid', () {
      const uuid = '0123abcd-4567-89ab-cdef-0123456789ab';
      expect(NovelListPages.remoteIdOfUuid(uuid), 0x0123ABCD456789A);
      expect(NovelListPages.uuidOfUrl('https://www.novellist.co/novels/x#$uuid'), uuid);
      expect(NovelListPages.uuidOfUrl('https://www.novellist.co/novels/x'), isNull);
      // Java's "zz".hashCode() is 3904
      expect(NovelListPages.remoteIdOfUuid('zz'), 3904);
    });

    test('statuses and bodies', () {
      expect(['IN_PROGRESS', 'READING', 'COMPLETED', 'PLANNED', 'DROPPED', 'ON_HOLD', '?'].map(NovelListPages.statusOfApi), [1, 1, 2, 5, 4, 3, 1]);
      expect([1, 2, 3, 4, 5, 6].map(NovelListPages.apiStatus), ['IN_PROGRESS', 'COMPLETED', 'PLANNED', 'DROPPED', 'PLANNED', 'IN_PROGRESS']);
      final none = NovelListPages.updateBody(status: 1, chapters: 3, rating: 0);
      expect(none.containsKey('rating'), isFalse);
      expect(none['chapter_count'], 3);
      expect(NovelListPages.updateBody(status: 2, chapters: -2, rating: 14)['rating'], 10);
      expect(NovelListPages.parseEntry('{"status":"COMPLETED","chapter_count":"12","rating":8}'), const NovelListEntry(status: 2, chapters: 12, rating: 8));
      expect(NovelListPages.parseEntry('{"chapter_count":1}'), isNull);
      expect(NovelListPages.parseEntry('[]'), isNull);
    });

    test('search parses an array or a wrapped one', () {
      const item = '{"id":"0123abcd-4567-89ab-cdef-0123456789ab","english_title":"Eng","raw_title":"Raw","slug":"eng","image_url":"u"}';
      for (final body in ['[$item,{"title":"no id"}]', '{"novels":[$item]}']) {
        final hits = NovelListPages.parseSearch(body);
        expect(hits, hasLength(1));
        expect(hits[0].title, 'Eng');
        expect(hits[0].altTitles, ['Raw']);
        expect(hits[0].cover, 'u');
        expect(hits[0].url, 'https://www.novellist.co/novels/eng#0123abcd-4567-89ab-cdef-0123456789ab');
      }
      expect(NovelListPages.parseSearch('nope'), isEmpty);
    });

    test('saves with the token and renews a refused one', () async {
      final old = jwt(4000000000);
      final fresh = jwt(4100000000);
      final script = Script((request) => NovelWebReply(request.header('Authorization') == 'Bearer $fresh' ? 200 : 401, '{}'));
      final session = Session(old);
      final cookie = 'novellist=base64-${base64.encode(utf8.encode('{"access_token":"$fresh"}'))}';
      final ids = MemoryNovelListIds();
      final api = NovelListApi(session: session, transport: script.transport, ids: ids, cookies: () async => cookie, gate: noPause());
      const track = NovelSiteTrack(remoteId: 5, status: 3, lastChapterRead: 8, score: 7, remoteUrl: 'https://www.novellist.co/novels/x#uuid-1');
      await api.save(track);
      expect(session.value, fresh);
      expect(ids.map[5], 'uuid-1');
      final put = script.sent.last;
      expect(put.method, 'PUT');
      expect(Uri.parse(put.url).path, '/api/users/current/reading-list/uuid-1');
      expect(put.body, '{"chapter_count":8,"rating":7,"status":"PLANNED"}');
      // Without a way to renew, a refused token means log in again
      final stuck = NovelListApi(session: Session(old), transport: script.transport, ids: ids, gate: noPause());
      await expectLater(stuck.save(track), throwsA(const NovelSiteError.needsLogin('NovelList')));
      // A track nobody linked can't be sent
      const lost = NovelSiteTrack(remoteId: 6, status: 1, lastChapterRead: 1, score: 0, remoteUrl: '');
      await expectLater(api.save(lost), throwsA(isA<NovelSiteError>()));
    });

    test('entry answers null when not on the list', () async {
      final ids = MemoryNovelListIds()..map[5] = 'u';
      final gone = Script((_) => const NovelWebReply(404, ''));
      final api = NovelListApi(session: Session(jwt(4000000000)), transport: gone.transport, ids: ids, gate: noPause());
      expect(await api.entry(remoteId: 5), isNull);
      expect(await api.entry(remoteId: 99), isNull);
    });
  });

  test('the gate runs one request at a time', () async {
    final gate = noPause();
    var running = 0;
    var peak = 0;
    await Future.wait([
      for (var i = 0; i < 5; i++)
        gate.run(() async {
          running++;
          if (running > peak) peak = running;
          await Future<void>.delayed(const Duration(milliseconds: 5));
          running--;
        }),
    ]);
    expect(peak, 1);
  });

  test('names, lettered logos and colours', () {
    expect(NovelSites.name(7710), 'Novel Updates');
    expect(NovelSites.name(7711), 'NovelList');
    expect(NovelSites.initials(7710), 'NU');
    expect(NovelSites.brandColor(7711), 0x6D4AFF);
    expect(TrackerId.novelUpdates.title, 'Novel Updates');
    expect(TrackerId.novelUpdates.logoInitials, 'NU');
    expect(TrackerId.novelList.logoInitials, 'NL');
    expect(TrackerId.novelUpdates.logoColor.toARGB32(), 0xFF1B6EA8);
    expect(TrackerId.fromId(7711), TrackerId.novelList);
    expect(TrackerId.mangaTrackers.contains(TrackerId.novelUpdates), isFalse);
    expect(TrackerId.novelTrackers, containsAll([TrackerId.novelUpdates, TrackerId.novelList]));
  });

  test('NovelList offers no On hold, Novel Updates does', () {
    expect(TrackerId.novelList.statuses.any((s) => s.title == 'On hold'), isFalse);
    expect(TrackerId.novelUpdates.statuses.any((s) => s.title == 'On hold'), isTrue);
    expect(TrackerId.novelList.statuses.map((s) => s.value), [1, 5, 2, 6, 4]);
  });

  group('clients', () {
    TrackerDeps deps(MemoryCredentialStore store, List<TrackerId> expired) => TrackerDeps(
          http: TrackerHttp(),
          store: store,
          config: const TrackerConfig(),
          onExpired: expired.add,
        );

    test('Novel Updates accepts a session only with the WordPress cookie, and logging out clears the cookies', () async {
      final store = MemoryCredentialStore();
      final cookies = FakeCookies();
      final client = NovelUpdatesClient(deps(store, []), NovelSiteDeps(cookies: cookies, transport: (_) async => const NovelWebReply(200, ''), pause: Duration.zero));
      await client.load();
      expect(client.isLoggedIn, isFalse);
      cookies.current = 'a=1';
      expect(await client.acceptSession(), isFalse);
      cookies.current = 'a=1; wordpress_logged_in_x=2';
      expect(await client.acceptSession(), isTrue);
      expect(client.isLoggedIn, isTrue);
      expect(store.values['tracker.novelUpdates.secret'], 'a=1; wordpress_logged_in_x=2');
      await client.logOut();
      expect(client.isLoggedIn, isFalse);
      expect(cookies.cleared, ['novelupdates.com']);
      expect(store.values.containsKey('tracker.novelUpdates.secret'), isFalse);
    });

    test('NovelList takes the token out of the session cookie', () async {
      final store = MemoryCredentialStore();
      final cookies = FakeCookies();
      final client = NovelListClient(deps(store, []), NovelSiteDeps(cookies: cookies, transport: (_) async => const NovelWebReply(200, '[]'), pause: Duration.zero));
      await client.load();
      final token = jwt(4000000000);
      cookies.current = 'novellist=Bearer $token';
      expect(await client.acceptSession(), isTrue);
      expect(client.secret(), token);
      expect(client.scoreChoices, hasLength(11));
      expect(client.loginUrl, 'https://www.novellist.co/login');
    });

    test('a refused session expires the login, other errors pass through as messages', () async {
      final expired = <TrackerId>[];
      final client = NovelListClient(deps(MemoryCredentialStore(), expired), NovelSiteDeps(pause: Duration.zero));
      await expectLater(
        client.siteCall<int>(() async => throw const NovelSiteError.needsLogin('NovelList')),
        throwsA(isA<TrackerException>().having((e) => e.kind, 'kind', TrackerErrorKind.loginExpired)),
      );
      expect(expired, [TrackerId.novelList]);
      final other = <TrackerId>[];
      final plain = NovelUpdatesClient(deps(MemoryCredentialStore(), other), NovelSiteDeps(pause: Duration.zero));
      await expectLater(
        plain.siteCall<int>(() async => throw const NovelSiteError.http(500)),
        throwsA(isA<TrackerException>().having((e) => e.message, 'message', 'The site answered HTTP 500.')),
      );
      expect(other, isEmpty);
    });

    test('search, bind and update through a logged in client', () async {
      final store = MemoryCredentialStore()..values['tracker.novelUpdates.secret'] = 'wordpress_logged_in=1';
      final script = Script((request) {
        if (request.url.contains('series-finder')) return const NovelWebReply(200, searchHtml);
        if (request.url.contains('/series/?p=')) {
          return const NovelWebReply(200, '<div class="sticon"><span class="sttitle"><a href="/?list=1">Completed</a></span></div>');
        }
        if ((request.body ?? '').contains('wi_notestagsfic')) return const NovelWebReply(200, '{"notes":"total chapters read: 3","tags":""}0');
        return const NovelWebReply(200, '');
      });
      final client = NovelUpdatesClient(deps(store, []), NovelSiteDeps(transport: script.transport, pause: Duration.zero));
      await client.load();
      final found = await client.search('sample');
      expect(found.map((m) => m.id), [1234, 55]);
      expect(found.first.format, 'Novel');
      final track = await client.bind(found.first, 7);
      expect(track.syncId, 7710);
      expect(track.mangaId, 7);
      expect(track.status, 2);
      expect(track.lastChapterRead, 3);
      expect(track.title, 'Sample One');
      expect(track.trackingUrl, endsWith('/?p=1234'));
      final sent = await client.update(track.copyWith(lastChapterRead: 5));
      expect(sent.lastChapterRead, 5);
      expect(script.sent.last.body, contains('total%20chapters%20read%3A%205'));
    });

    test('searching while logged out says so', () async {
      final client = NovelListClient(deps(MemoryCredentialStore(), []), NovelSiteDeps(pause: Duration.zero));
      await expectLater(client.search('x'), throwsA(isA<TrackerException>().having((e) => e.kind, 'kind', TrackerErrorKind.notLoggedIn)));
    });
  });

  test('the NovelList uuids are kept across loads', () async {
    final store = MemoryCredentialStore();
    final deps = TrackerDeps(http: TrackerHttp(), store: store, config: const TrackerConfig(), onExpired: (_) {});
    final first = NovelListClient(deps, NovelSiteDeps(pause: Duration.zero));
    await first.load();
    first.remember('uuid-9', 9);
    await Future<void>.delayed(Duration.zero);
    final second = NovelListClient(deps, NovelSiteDeps(pause: Duration.zero));
    await second.load();
    expect(second.uuid(9), 'uuid-9');
  });

  test('TrackRecord stays usable for a site', () {
    const record = TrackRecord(mangaId: 1, syncId: 7711, mediaId: 2, title: 't');
    expect(TrackerId.fromId(record.syncId), TrackerId.novelList);
  });
}
