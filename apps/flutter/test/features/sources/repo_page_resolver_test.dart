import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/sources/repo_page_resolver.dart';

/// `contracts/fixtures/sources/format-links.json`: `pages`, `bodyNotices` and `messages`.
void main() {
  final spec = jsonDecode(
    File('../../contracts/fixtures/sources/format-links.json')
        .readAsStringSync(),
  ) as Map<String, Object?>;
  final messages = (spec['messages']! as Map).cast<String, String>();

  test('the wording is the fixtures', () {
    expect(SourceNotices.noIndex, messages['noIndex']);
    expect(SourceNotices.kotatsuSites, messages['kotatsuSites']);
    expect(SourceNotices.kotatsuCatalog, messages['kotatsuCatalog']);
    expect(SourceNotices.kotatsuNoFile, messages['kotatsuNoFile']);
    expect(SourceNotices.kotatsuTsuki, messages['kotatsuTsuki']);
    expect(SourceNotices.addonList, messages['addonList']);
  });

  group('body notices', () {
    for (final c
        in (spec['bodyNotices']! as List).cast<Map<String, Object?>>()) {
      test(c['name']! as String, () {
        final key = c['notice'] as String?;
        expect(
          SourceNotices.forBody(c['body']! as String),
          key == null ? null : messages[key],
        );
      });
    }
  });

  group('pages', () {
    for (final c in (spec['pages']! as List).cast<Map<String, Object?>>()) {
      test(c['name']! as String, () async {
        final responses = (c['responses']! as Map).cast<String, String>();
        var asked = 0;
        final hit = await RepoPageResolver.resolve(c['link']! as String, (
          url,
        ) async {
          asked++;
          return responses[url];
        });
        expect(asked, lessThanOrEqualTo(spec['maxRequests']! as int));
        final expected = c['expect'] as Map<String, Object?>?;
        if (expected == null) {
          expect(hit, isNull);
        } else if (expected['notice'] != null) {
          expect((hit! as PageNotice).message, messages[expected['notice']]);
        } else {
          final index = hit! as PageIndex;
          expect(index.format, expected['format']);
          expect(index.url, expected['url']);
        }
      });
    }
  });

  test('a forge that answers nothing leaves the guesses', () async {
    final hit = await RepoPageResolver.resolve(
      'https://github.com/example/demo-x',
      (url) async => url.endsWith('/HEAD/manifest.json')
          ? '{"scrapers":[{"id":"a"}]}'
          : null,
    );
    expect((hit! as PageIndex).format, 'nuvio');
  });
}
