import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/runtime/browser_state.dart';
import 'package:yorin/sources/runtime/challenge.dart';
import 'package:yorin/sources/runtime/cookie_store.dart';
import 'package:yorin/sources/runtime/http_client.dart';
import 'package:yorin/sources/runtime/platform_user_agent.dart';
import 'package:yorin/sources/runtime/source_resilience.dart';

import 'fake_dio.dart';

class _Hidden implements HiddenChallengeSolver {
  _Hidden(this.result, this.onSolved);
  final bool result;
  final void Function(Uri url)? onSolved;
  var calls = 0;

  @override
  Future<bool> attempt(Uri url, {required String userAgent, required Duration timeout}) async {
    calls++;
    if (result) onSolved?.call(url);
    return result;
  }
}

class _Sheet implements ChallengeSolver {
  _Sheet(this.result);
  final bool result;
  var calls = 0;

  @override
  Future<bool> solve(Uri url, {required String userAgent, required CookieStore cookies, WebViewUserAgents? userAgents}) async {
    calls++;
    return result;
  }
}

const _challenge = FakeReply(
  403,
  body: '<html><title>Just a moment...</title></html>',
  headers: {
    'server': ['cloudflare'],
    'cf-mitigated': ['challenge'],
    'content-type': ['text/html'],
  },
);

void main() {
  final url = Uri.parse('https://reader.example.org/list');

  test('a 429 pauses the host: browsing fails with the seconds left, a download retries once', () async {
    var calls = 0;
    final adapter = FakeAdapter((_) => ++calls == 1
        ? const FakeReply(429, headers: {'retry-after': ['1']})
        : const FakeReply(200, body: 'ok'));
    final client = SourceHttpClient(dio: fakeDio(adapter), resilience: SourceResilience());
    Object? error;
    try {
      await client.get(url);
    } on Object catch (e) {
      error = e;
    }
    expect(error, isA<SourceRateLimitedException>());
    expect((error! as SourceRateLimitedException).seconds, 1);

    calls = 0;
    final download = SourceHttpClient(dio: fakeDio(adapter), resilience: SourceResilience());
    final ok = await download.send(
      SourceHttpRequest(url: url),
      kind: RequestKind.download,
    );
    expect(ok.text, 'ok');
    expect(adapter.requests.length, 3);
  });

  test('a block page is "blocked", with no check', () async {
    final sheet = _Sheet(true);
    final client = SourceHttpClient(
      dio: fakeDio(FakeAdapter((_) => const FakeReply(403, body: 'Sorry, you have been blocked', headers: {'server': ['cloudflare']}))),
      challengeSolver: sheet,
      resilience: SourceResilience(),
    );
    await expectLater(client.get(url), throwsA(isA<SourceBlockedException>()));
    expect(sheet.calls, 0);
  });

  test('a check is tried hidden first; no sheet when it passes', () async {
    final cookies = CookieStore.memory();
    final resilience = SourceResilience(cookies: cookies);
    final hidden = _Hidden(true, (u) => cookies.setAll([('cf_clearance', 'new')], domain: u.host));
    resilience.hidden = hidden;
    final sheet = _Sheet(true);
    final adapter = FakeAdapter((o) => (o.headers['Cookie'] as String? ?? '').contains('cf_clearance=new')
        ? const FakeReply(200, body: 'content')
        : _challenge);
    final client = SourceHttpClient(dio: fakeDio(adapter), cookies: cookies, challengeSolver: sheet, resilience: resilience);
    expect((await client.get(url)).text, 'content');
    expect(hidden.calls, 1);
    expect(sheet.calls, 0);
  });

  test('hidden attempt fails: the sheet shows; dismissing starts the cooldown that fails fast', () async {
    final cookies = CookieStore.memory();
    final resilience = SourceResilience(cookies: cookies)..hidden = _Hidden(false, null);
    final sheet = _Sheet(false);
    final client = SourceHttpClient(
      dio: fakeDio(FakeAdapter((_) => _challenge)),
      cookies: cookies,
      challengeSolver: sheet,
      resilience: resilience,
    );
    await expectLater(client.get(url), throwsA(isA<ChallengeDismissedException>()));
    expect(sheet.calls, 1);
    // Cooldown: no new sheet, the next request fails at once.
    await expectLater(client.get(url), throwsA(isA<ChallengeDismissedException>()));
    expect(sheet.calls, 1);
    // Another host is separate.
    await expectLater(client.get(Uri.parse('https://other.example.net/')), throwsA(isA<ChallengeDismissedException>()));
    expect(sheet.calls, 2);
  });

  test('a clearance that does not help counts as unsolved', () async {
    final cookies = CookieStore.memory();
    final resilience = SourceResilience(cookies: cookies);
    resilience.hidden = _Hidden(true, (u) => cookies.setAll([('cf_clearance', 'new')], domain: u.host));
    final client = SourceHttpClient(
      dio: fakeDio(FakeAdapter((_) => _challenge)),
      cookies: cookies,
      challengeSolver: _Sheet(true),
      resilience: resilience,
    );
    await expectLater(client.get(url), throwsA(isA<ChallengeDismissedException>()));
    await expectLater(client.get(url), throwsA(isA<ChallengeDismissedException>()));
  });

  test('the default User-Agent follows the platform and the WebView', () {
    PlatformUserAgent.reset();
    expect(SourceHttpClient.defaultUserAgent, PlatformUserAgent.fallback);
    PlatformUserAgent.resolve('Mozilla/5.0 (Linux; Android 14) Chrome/150.0.0.0 Mobile Safari/537.36');
    expect(SourceHttpClient().userAgent, contains('Chrome/150'));
    PlatformUserAgent.reset();
    expect(PlatformUserAgent.androidFallback, isNot(contains('iPhone')));
  });
}
