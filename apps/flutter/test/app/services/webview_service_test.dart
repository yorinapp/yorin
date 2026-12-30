import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/services/webview_service.dart';

class _Jar implements SourceCookieJar {
  final List<WebCookie> cookies = [];
  @override
  Future<List<WebCookie>> all() async => List.of(cookies);
  @override
  Future<void> save(List<WebCookie> add) async {
    for (final cookie in add) {
      cookies.removeWhere((c) => c.name == cookie.name && c.domain == cookie.domain && c.path == cookie.path);
      cookies.add(cookie);
    }
  }

  @override
  Future<void> delete(WebCookie cookie) async => cookies.remove(cookie);
}

class _Agents implements UserAgentRegistry {
  final Map<String, String> byHost = {};
  @override
  void set(String userAgent, {required String host}) => byHost[host] = userAgent;
}

void main() {
  test('cookieDomainMatches', () {
    expect(cookieDomainMatches('.example.com', host: 'example.com'), isTrue);
    expect(cookieDomainMatches('.example.com', host: 'api.example.com'), isTrue);
    expect(cookieDomainMatches('example.com', host: 'api.example.com'), isTrue);
    expect(cookieDomainMatches('example.com', host: 'badexample.com'), isFalse);
    expect(cookieDomainMatches('api.example.com', host: 'example.com'), isFalse);
  });

  group('ClearanceCheck', () {
    const old = WebCookie(name: 'cf_clearance', value: 'old', domain: '.example.com');
    const fresh = WebCookie(name: 'cf_clearance', value: 'new', domain: '.example.com');
    const other = WebCookie(name: 'cf_clearance', value: 'x', domain: '.other.com');

    test('an old clearance is not a pass, a new value is', () {
      final stale = ClearanceCheck.values([old], host: 'example.com');
      expect(ClearanceCheck.hasNewClearance([old], host: 'example.com', stale: stale), isFalse);
      expect(ClearanceCheck.hasNewClearance([old, fresh], host: 'example.com', stale: stale), isTrue);
    });

    test('other sites and other cookies are ignored', () {
      expect(ClearanceCheck.hasNewClearance([other], host: 'example.com', stale: {}), isFalse);
      expect(
        ClearanceCheck.hasNewClearance(
          [const WebCookie(name: 'session', value: 's', domain: 'example.com')],
          host: 'example.com',
          stale: {},
        ),
        isFalse,
      );
    });
  });

  test('ChallengeLoopGuard closes once per host a minute', () {
    final guard = ChallengeLoopGuard();
    final t = DateTime(2026, 1, 1, 12);
    expect(guard.mayAutoClose('a.com', now: t), isTrue);
    expect(guard.mayAutoClose('a.com', now: t.add(const Duration(seconds: 59))), isFalse);
    expect(guard.mayAutoClose('b.com', now: t.add(const Duration(seconds: 1))), isTrue);
    expect(guard.mayAutoClose('a.com', now: t.add(const Duration(seconds: 60))), isTrue);
  });

  test('WebPage.challenge is the host root', () {
    expect(WebPage.challenge(Uri.parse('https://api.example.com/v1/list?x=1')), WebPage(Uri.parse('https://api.example.com/')));
    expect(WebPage.challenge(Uri.parse('/relative')), isNull);
  });

  group('hand-off', () {
    test('copies cookies plain, drops partitioned leftovers, sets the UA for host and clearance domain', () async {
      final jar = _Jar();
      jar.cookies.add(const WebCookie(name: 'p', value: '1', domain: 'example.com', partitioned: true));
      final agents = _Agents();
      final handOff = WebViewHandOff(sync: CookieSync(jar), userAgents: agents);

      await handOff.toSources(
        hosts: ['www.example.com'],
        userAgent: 'UA/1',
        browserCookies: const [
          WebCookie(name: 'cf_clearance', value: 'v', domain: '.example.com', partitioned: true),
          WebCookie(name: 'sid', value: 's', domain: 'www.example.com'),
        ],
      );

      expect(jar.cookies.any((c) => c.name == 'p'), isFalse);
      expect(jar.cookies.map((c) => c.name), containsAll(['cf_clearance', 'sid']));
      expect(jar.cookies.every((c) => !c.partitioned), isTrue);
      expect(agents.byHost, {'www.example.com': 'UA/1', 'example.com': 'UA/1'});
    });

    test('no User-Agent leaves the registry alone', () async {
      final agents = _Agents();
      await WebViewHandOff(sync: CookieSync(_Jar()), userAgents: agents)
          .toSources(hosts: ['a.com'], userAgent: '', browserCookies: const []);
      expect(agents.byHost, isEmpty);
    });

    test('missing lists cookies the jar would not send', () async {
      final jar = _Jar();
      final sync = CookieSync(jar);
      const a = WebCookie(name: 'a', value: '1', domain: 'example.com');
      const b = WebCookie(name: 'b', value: '2', domain: 'example.com');
      await sync.copy([a]);
      expect(await sync.missing([a, b]), ['b']);
    });
  });

  test('UnavailableWebViewService completes with nothing', () async {
    final result = await const UnavailableWebViewService().open(WebPage(Uri.parse('https://a.com/')));
    expect(result.passedChallenge, isFalse);
    expect(result.cookies, isEmpty);
  });
}
