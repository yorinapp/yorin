import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/js/network_guard.dart';
import 'package:yorin/sources/runtime/browser_state.dart';
import 'package:yorin/sources/runtime/challenge.dart';
import 'package:yorin/sources/runtime/cookie_store.dart';
import 'package:yorin/sources/runtime/http_client.dart';

import 'fake_dio.dart';

class _Solver implements ChallengeSolver {
  var calls = 0;

  @override
  Future<bool> solve(Uri url, {required String userAgent, required CookieStore cookies, WebViewUserAgents? userAgents}) async {
    calls++;
    cookies.setAll([('cf_clearance', 'ok')], domain: url.host);
    return true;
  }
}

const _challenge = FakeReply(
  403,
  body: '<html><head><title>Just a moment...</title></head></html>',
  headers: {
    'server': ['cloudflare'],
    'cf-mitigated': ['challenge'],
    'content-type': ['text/html'],
  },
);

void main() {
  test('stores Set-Cookie and sends it on the next request', () async {
    final adapter = FakeAdapter((o) => o.uri.path == '/login'
        ? const FakeReply(200, headers: {'set-cookie': ['session=abc; Path=/']})
        : const FakeReply(200, body: 'ok'));
    final client = SourceHttpClient(dio: fakeDio(adapter));
    await client.get(Uri.parse('https://example.org/login'));
    final response = await client.get(Uri.parse('https://example.org/page'));
    expect(response.text, 'ok');
    expect(adapter.requests.last.headers['Cookie'], 'session=abc');
  });

  test('follows redirects and re-attaches cookies for the new host', () async {
    final adapter = FakeAdapter((o) => o.uri.host == 'a.example.org'
        ? const FakeReply(302, headers: {'location': ['https://b.example.org/end']})
        : const FakeReply(200, body: 'done'));
    final cookies = CookieStore.memory()..setAll([('k', 'v')], domain: 'b.example.org');
    final client = SourceHttpClient(dio: fakeDio(adapter), cookies: cookies);
    final response = await client.get(Uri.parse('https://a.example.org/start'));
    expect(response.url, Uri.parse('https://b.example.org/end'));
    expect(adapter.requests.length, 2);
    expect(adapter.requests.last.headers['Cookie'], 'k=v');
  });

  test('a challenge without a solver throws HttpChallengeException', () async {
    final client = SourceHttpClient(dio: fakeDio(FakeAdapter((_) => _challenge)));
    expect(client.get(Uri.parse('https://example.org/')), throwsA(isA<HttpChallengeException>()));
  });

  test('a challenge is solved once and the request retried', () async {
    final solver = _Solver();
    final adapter = FakeAdapter((o) => (o.headers['Cookie'] as String? ?? '').contains('cf_clearance')
        ? const FakeReply(200, body: 'content')
        : _challenge);
    final client = SourceHttpClient(dio: fakeDio(adapter), challengeSolver: solver);
    final response = await client.get(Uri.parse('https://example.org/'));
    expect(response.text, 'content');
    expect(solver.calls, 1);
  });

  test('ensureSuccess throws on HTTP errors, and not when off', () async {
    final client = SourceHttpClient(dio: fakeDio(FakeAdapter((_) => const FakeReply(404, body: 'missing'))));
    expect(client.get(Uri.parse('https://example.org/')), throwsA(isA<HttpStatusException>()));
    final response = await client.get(Uri.parse('https://example.org/'), ensureSuccess: false);
    expect(response.status, 404);
  });

  test('the network guard refuses private addresses', () async {
    final client = SourceHttpClient(
      dio: fakeDio(FakeAdapter((_) => const FakeReply(200))),
      networkGuard: NetworkGuard(resolver: (_) async => ['127.0.0.1']),
    );
    expect(client.get(Uri.parse('https://intranet.example.org/')), throwsA(isA<NetworkRefused>()));
  });

  test('formEncode', () {
    expect(SourceHttpClient.formEncode('b c'), 'b+c');
    expect(SourceHttpClient.formEncode('&é'), '%26%C3%A9');
  });
}
