import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/mihon/mihon_resilience.dart';
import 'package:yorin/sources/runtime/cookie_store.dart';
import 'package:yorin/sources/runtime/source_resilience.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

class _Hidden implements HiddenChallengeSolver {
  _Hidden(this.onSolved);
  final void Function(Uri url) onSolved;
  var calls = 0;

  @override
  Future<bool> attempt(Uri url, {required String userAgent, required Duration timeout}) async {
    calls++;
    onSolved(url);
    return true;
  }
}

void main() {
  const site = 'https://reader.example.org';

  test('a host error with challenge details starts the hidden check and the call goes once more', () async {
    final cookies = CookieStore.memory();
    final resilience = SourceResilience(cookies: cookies);
    final hidden = _Hidden((u) => cookies.setAll([('cf_clearance', 'new')], domain: u.host));
    resilience.hidden = hidden;
    var calls = 0;
    final value = await guardHostCall<String>(
      resilience,
      site: site,
      method: 'popular',
      call: () async {
        if (++calls == 1) {
          throw const ExtensionHostException('http', 'HTTP 403', details: {
            'status': 403,
            'host': 'reader.example.org',
            'headers': {'server': 'cloudflare', 'cf-mitigated': 'challenge', 'content-type': 'text/html'},
            'body': '<title>Just a moment...</title>',
          });
        }
        return 'ok';
      },
    );
    expect(value, 'ok');
    expect(hidden.calls, 1);
    expect(calls, 2);
  });

  test('details with a 429 and Retry-After pause the host', () async {
    final resilience = SourceResilience();
    await expectLater(
      guardHostCall<String>(
        resilience,
        site: site,
        method: 'popular',
        call: () async => throw const ExtensionHostException('http', 'HTTP 429', details: {
          'status': 429,
          'headers': {'retry-after': '7'},
          'body': '',
        }),
      ),
      throwsA(isA<SourceRateLimitedException>().having((e) => e.seconds, 'seconds', 7)),
    );
  });

  test('details with a block page are "blocked", no check', () async {
    final hidden = _Hidden((_) {});
    final resilience = SourceResilience()..hidden = hidden;
    await expectLater(
      guardHostCall<String>(
        resilience,
        site: site,
        method: 'popular',
        call: () async => throw const ExtensionHostException('http', 'HTTP 403', details: {
          'status': 403,
          'headers': {'server': 'cloudflare', 'content-type': 'text/html'},
          'body': 'Sorry, you have been blocked',
        }),
      ),
      throwsA(isA<SourceBlockedException>()),
    );
    expect(hidden.calls, 0);
  });

  test('a plain 404 with details is rethrown with its details', () async {
    final resilience = SourceResilience();
    try {
      await guardHostCall<String>(
        resilience,
        site: site,
        method: 'popular',
        call: () async => throw const ExtensionHostException('http', 'HTTP 404', details: {'status': 404}),
      );
      fail('should throw');
    } on ExtensionHostException catch (e) {
      expect(e.details?['status'], 404);
    }
  });

  test('without details the message still reads as a status', () async {
    final resilience = SourceResilience();
    await expectLater(
      guardHostCall<String>(
        resilience,
        site: site,
        method: 'popular',
        call: () async => throw const ExtensionHostException('http', 'HTTP 429'),
      ),
      throwsA(isA<SourceRateLimitedException>()),
    );
  });
}
