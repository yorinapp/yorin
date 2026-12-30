import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:yorin/sources/js/js_http.dart';
import 'package:yorin/sources/js/js_transport.dart';
import 'package:yorin/sources/js/network_guard.dart';

import 'js_test_support.dart';

/// Lets the shelf server's loopback address through and judges every other host as the real guard does.
class _LoopbackAllowed extends NetworkGuard {
  @override
  Future<void> check(Uri url) async {
    if (url.host == '127.0.0.1') return;
    final reason = NetworkGuard.literalReason(url);
    if (reason != null) throw NetworkRefused(reason);
  }
}

void main() {
  group('buildJsRequest', () {
    JsHttpRequest build(Map<String, Object?> payload) => buildJsRequest(
          JsHttpPayload.fromJson({'source': 0, ...payload}),
          site: Uri.parse('https://manga.example.test'),
          acceptLanguage: 'en-US,en;q=0.9',
          userAgent: 'TestAgent',
        );

    test('a document fetch gets browser metadata; set headers win', () {
      final request = build({
        'url': 'https://manga.example.test/page',
        'fetch': 'document',
        'headers': {'Accept': 'text/plain'},
      });
      expect(request.header('accept'), 'text/plain');
      expect(request.header('Sec-Fetch-Site'), 'same-origin');
      expect(request.header('Sec-Fetch-Mode'), 'navigate');
      expect(request.header('Upgrade-Insecure-Requests'), '1');
      expect(request.header('Accept-Language'), 'en-US,en;q=0.9');
      expect(request.header('User-Agent'), 'TestAgent');
      expect(request.header('Origin'), isNull);
    });

    test('a cross-origin XHR and a POST carry an Origin', () {
      final xhr = build({'url': 'https://api.example.test/x', 'fetch': 'xhr'});
      expect(xhr.header('Sec-Fetch-Site'), 'same-site');
      expect(xhr.header('Origin'), 'https://manga.example.test');
      final post = build({'url': 'https://manga.example.test/x', 'method': 'post', 'fetch': 'xhr', 'body': 'a=1'});
      expect(post.method, 'POST');
      expect(post.header('Origin'), 'https://manga.example.test');
      expect(utf8.decode(post.body!), 'a=1');
    });

    test('plain http gets no fetch metadata; base64 bodies decode; a bad URL throws', () {
      final request = build({'url': 'http://other.test/', 'fetch': 'image', 'bodyBase64': base64.encode([1, 2, 3])});
      expect(request.header('Sec-Fetch-Site'), isNull);
      expect(request.header('Accept'), startsWith('image/'));
      expect(request.body, [1, 2, 3]);
      expect(() => build({'url': 'not a url'}), throwsArgumentError);
    });

    test('a POST without a body sends an empty one', () {
      expect(build({'url': 'https://a.test/', 'method': 'POST'}).body, isEmpty);
      expect(build({'url': 'https://a.test/'}).body, isNull);
    });
  });

  test('base64 decodes as the MIME decoder does: no padding needed, line breaks skipped', () {
    expect(decodeBase64Lenient('YQ'), [0x61]);
    expect(decodeBase64Lenient('YWJj\nZGVm'), utf8.encode('abcdef'));
    expect(decodeBase64Lenient('YWI='), utf8.encode('ab'));
    expect(() => decodeBase64Lenient('Y'), throwsFormatException);
  });

  test('JsFetch.relation', () {
    expect(JsFetch.relation(Uri.parse('https://a.example.com'), Uri.parse('https://a.example.com/x')), 'same-origin');
    expect(JsFetch.relation(Uri.parse('https://a.example.com'), Uri.parse('https://b.example.com')), 'same-site');
    expect(JsFetch.relation(Uri.parse('https://a.test'), Uri.parse('https://b.other')), 'cross-site');
    expect(JsFetch.origin(Uri.parse('https://a.test:8443/x')), 'https://a.test:8443');
  });

  test('rate limiter reserves slots by permits, period and interval', () {
    var now = DateTime(2026);
    final limiter = JsRateLimiter(
      permits: 2,
      period: const Duration(seconds: 1),
      interval: const Duration(milliseconds: 100),
      now: () => now,
    );
    expect(limiter.reserve(), now);
    expect(limiter.reserve(), now.add(const Duration(milliseconds: 100)));
    expect(limiter.reserve(), now.add(const Duration(seconds: 1)));
    now = now.add(const Duration(seconds: 5));
    expect(limiter.reserve(), now);
  });

  test('Accept-Language from language tags', () {
    expect(acceptLanguageHeader(['en-US', 'de_DE']), 'en-US,en;q=0.9,de-DE;q=0.8,de;q=0.7');
    expect(acceptLanguageHeader(['ja']), 'ja');
  });

  test('response text honours the charset', () {
    final response = JsHttpResponse(
      status: 200,
      url: Uri.parse('https://a.test'),
      headers: {'content-type': 'text/html; charset=ISO-8859-1'},
      bytes: [0x63, 0x61, 0x66, 0xe9],
    );
    expect(response.text, 'café');
  });

  group('DioJsTransport', () {
    late HttpServer server;
    late Uri base;

    setUp(() async {
      server = await serve((request) {
        switch (request.url.path) {
          case 'echo':
            return Response.ok(
              jsonEncode({'cookie': request.headers['cookie'], 'ua': request.headers['user-agent']}),
              headers: {'set-cookie': 'session=abc; Path=/'},
            );
          case 'to-private':
            return Response.found('http://10.0.0.1/admin');
          case 'to-echo':
            return Response(303, headers: {'location': '/echo'});
          case 'big':
            return Response.ok(List.filled(2048, 0x61));
          case 'slow':
            return Future.delayed(const Duration(seconds: 2), () => Response.ok('late'));
        }
        return Response.notFound('missing');
      });
      base = Uri.parse('http://127.0.0.1:${server.port}/');
    });
    tearDown(() => server.close(force: true));

    test('the default guard refuses the loopback server', () async {
      await expectLater(DioJsTransport().send(JsHttpRequest(url: base.resolve('echo'))), throwsA(isA<NetworkRefused>()));
    });

    test('a redirect to a private address is refused at the hop', () async {
      final transport = DioJsTransport(guard: _LoopbackAllowed());
      await expectLater(
        transport.send(JsHttpRequest(url: base.resolve('to-private'))),
        throwsA(isA<NetworkRefused>()),
      );
    });

    test('follows redirects, keeps cookies and sends script cookies', () async {
      final transport = DioJsTransport(guard: _LoopbackAllowed());
      final first = await transport.send(
        JsHttpRequest(url: base.resolve('to-echo'), method: 'POST', body: [1], cookies: [('rule', 'x')]),
      );
      expect(first.url.path, '/echo');
      expect(jsonDecode(first.text)['cookie'], 'rule=x');
      final second = await transport.send(JsHttpRequest(url: base.resolve('echo')));
      expect(jsonDecode(second.text)['cookie'], contains('session=abc'));
      expect(second.headers['set-cookie'], startsWith('session=abc'));
    });

    test('statuses come back as they are; bodies over the cap are refused', () async {
      final transport = DioJsTransport(guard: _LoopbackAllowed(), maxBytes: 1024);
      expect((await transport.send(JsHttpRequest(url: base.resolve('nothing')))).status, 404);
      await expectLater(transport.send(JsHttpRequest(url: base.resolve('big'))), throwsStateError);
    });

    test('a request without an answer in time fails with a timeout', () async {
      final transport = DioJsTransport(guard: _LoopbackAllowed(), timeout: const Duration(milliseconds: 200));
      final started = DateTime.now();
      await expectLater(transport.send(JsHttpRequest(url: base.resolve('slow'))), throwsA(isA<TimeoutException>()));
      expect(DateTime.now().difference(started), lessThan(const Duration(seconds: 1)));
    });
  });

  test('cookie jar honours Domain and expiry', () {
    final jar = JsCookieJar()
      ..saveFromResponse(Uri.parse('https://www.example.test/'), [
        'a=1; Domain=.example.test',
        'b=2',
        'c=3; Max-Age=0',
        'd=4; Expires=Wed, 21 Oct 2015 07:28:00 GMT',
      ]);
    expect(jar.header(Uri.parse('https://cdn.example.test/')), 'a=1');
    expect(jar.header(Uri.parse('https://www.example.test/')), 'a=1; b=2');
  });
}
