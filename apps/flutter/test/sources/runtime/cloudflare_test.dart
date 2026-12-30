import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/runtime/cloudflare.dart';

import 'fixtures.dart';

void main() {
  group('check-cases.json', () {
    final fixture = readFixtureObject('novels/cloudflare/check-cases.json');
    for (final c in (fixture['cases']! as List).cast<Map<String, Object?>>()) {
      test('${c['name']}', () {
        final headers = (c['headers']! as Map).cast<String, String>();
        final kind = classifyCheck(c['status']! as int, headers, utf8.encode(c['body']! as String));
        expect(kind.name, c['expected']);
      });
    }
  });

  test('a 200 is never a challenge', () {
    expect(CloudflareChallenge.isChallenge(200, {'server': 'cloudflare'}, utf8.encode('Just a moment')), isFalse);
  });

  test('a cloudflare 403 challenge is one, a block page is not', () {
    final headers = {'server': 'cloudflare', 'content-type': 'text/html'};
    expect(CloudflareChallenge.isChallenge(403, headers, utf8.encode('<title>Just a moment...</title>')), isTrue);
    expect(
      CloudflareChallenge.isChallenge(403, headers, utf8.encode('<title>Attention Required! | Cloudflare</title> Sorry, you have been blocked')),
      isFalse,
    );
  });
}
