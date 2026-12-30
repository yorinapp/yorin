import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/novels/opds.dart';

import 'novel_fixtures.dart';

void main() {
  void check(String feedFile, String expectedFile) {
    final want = fixtureJson('opds/$expectedFile') as Map<String, dynamic>;
    final feed = Opds.parseFeed(fixtureBytes('opds/$feedFile'), want['fetchedFrom'] as String);
    // Compare through JSON so numbers and nulls are normalised the same way.
    expect(jsonDecode(jsonEncode(feed.toJson())), want['feed'], reason: feedFile);
  }

  test('atom navigation feed', () => check('opds1-root.xml', 'opds1-root.expected.json'));
  test('atom acquisition feed with paging', () => check('opds1-new.xml', 'opds1-new.expected.json'));
  test('atom search results', () => check('opds1-search-results.xml', 'opds1-search-results.expected.json'));
  test('json catalog with groups', () => check('opds2-catalog.json', 'opds2-catalog.expected.json'));
  test('json publications with paging', () => check('opds2-publications.json', 'opds2-publications.expected.json'));

  test('OpenSearch description and template expansion', () {
    final want = fixtureJson('opds/opds1-search.expected.json') as Map<String, dynamic>;
    final template = Opds.parseOpenSearch(fixtureBytes('opds/opds1-search.xml'), want['fetchedFrom'] as String);
    expect(template, want['template']);
    final cases = (want['expansions'] as List).cast<Map<String, dynamic>>();
    expect(cases, isNotEmpty);
    for (final c in cases) {
      expect(
        Opds.expandTemplate(c['template'] as String, c['terms'] as String, page: (c['page'] as int?) ?? 1),
        c['url'],
        reason: '$c',
      );
    }
  });

  test('urls resolve like the fixture says', () {
    final cases = ((fixtureJson('opds/resolve.json') as Map<String, dynamic>)['cases'] as List).cast<Map<String, dynamic>>();
    expect(cases, isNotEmpty);
    for (final c in cases) {
      expect(Opds.resolve(c['base'] as String, c['href'] as String), c['resolved'], reason: '$c');
    }
  });

  test('basic auth headers', () {
    final cases = ((fixtureJson('opds/basic-auth.json') as Map<String, dynamic>)['cases'] as List).cast<Map<String, dynamic>>();
    expect(cases, isNotEmpty);
    for (final c in cases) {
      expect(Opds.basicAuthHeader(c['user'] as String? ?? '', c['password'] as String? ?? ''), c['header'], reason: '$c');
    }
  });

  test('what is not a catalog', () {
    OpdsFailureKind kindOf(String body) {
      try {
        Opds.parseFeed(utf8Bytes(body), 'https://books.example/opds');
      } on OpdsException catch (e) {
        return e.kind;
      }
      fail('expected a failure for $body');
    }

    expect(kindOf('<!DOCTYPE html><html></html>'), OpdsFailureKind.notAFeed);
    expect(kindOf('hello'), OpdsFailureKind.notAFeed);
    expect(kindOf('<rss></rss>'), OpdsFailureKind.notAFeed);
    expect(kindOf('[1,2]'), OpdsFailureKind.notAFeed);
    expect(kindOf('{not json'), OpdsFailureKind.invalid);
    expect(() => Opds.parseFeed(utf8Bytes('{}'), 'nope'), throwsA(isA<OpdsException>()));
  });

  test('origin check and component encoding', () {
    expect(Opds.sameOrigin('https://a.example/x', 'https://A.example:443/y'), isTrue);
    expect(Opds.sameOrigin('https://a.example/x', 'http://a.example/x'), isFalse);
    expect(Opds.sameOrigin('https://a.example/x', 'https://b.example/x'), isFalse);
    expect(Opds.encodeComponent('a b&c/é'), 'a%20b%26c%2F%C3%A9');
  });

  test('picks an EPUB before a PDF, with the images first', () {
    OpdsAcquisition a(String href, String type) => OpdsAcquisition(href: href, type: type);
    final picked = Opds.pickAcquisition([
      a('https://x/pdf', 'application/pdf'),
      a('https://x/1.noimages', 'application/epub+zip'),
      a('https://x/1.epub3.images', 'application/epub+zip; charset=x'),
      a('https://x/1.mobi', 'application/x-mobipocket-ebook'),
    ])!;
    expect(picked.acquisition.href, 'https://x/1.epub3.images');
    expect(picked.format, OpdsBookFormat.epub);
    expect(Opds.pickAcquisition([a('https://x/pdf', 'application/pdf')])!.format, OpdsBookFormat.pdf);
    expect(Opds.pickAcquisition([a('https://x/1.mobi', 'application/x-mobipocket-ebook')]), isNull);
  });
}
