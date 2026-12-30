import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/stremio/core/stremio_addons.dart';
import 'package:yorin/features/stremio/core/stremio_manifest.dart';
import 'package:yorin/features/stremio/core/stremio_models.dart';
import 'package:yorin/features/stremio/core/stremio_routes.dart';

String _fixture(String name) => File('../../contracts/fixtures/stremio/$name').readAsStringSync();

void main() {
  group('manifests', () {
    test('Cinemeta fixture parses and answers catalog, meta and stream', () {
      final manifest = StremioManifest.parseText(_fixture('cinemeta_manifest.json'));
      expect(manifest, isNotNull);
      expect(manifest!.id, 'com.linvo.cinemeta');
      expect(manifest.answers(resource: 'meta', type: 'movie', id: 'tt0111161'), isTrue);
      expect(manifest.answers(resource: 'subtitles', type: 'movie'), isFalse);
      expect(manifest.catalogs, isNotEmpty);
    });

    test('OpenSubtitles fixture answers subtitles only', () {
      final manifest = StremioManifest.parseText(_fixture('opensubtitles_manifest.json'))!;
      expect(manifest.answers(resource: 'subtitles', type: 'movie', id: 'tt0111161'), isTrue);
      expect(manifest.answers(resource: 'stream', type: 'movie', id: 'tt0111161'), isFalse);
    });

    test('a document without an id is not an add-on', () {
      expect(StremioManifest.parseText('{"name":"x"}'), isNull);
      expect(StremioManifest.parseText('not json'), isNull);
    });
  });

  group('catalog and meta fixtures', () {
    test('top rated movies', () {
      final items = StremioParser.catalog(utf8.encode(_fixture('cinemeta_catalog_movie_top.json')));
      expect(items.length, 3);
      expect(items.first.id, startsWith('tt'));
      expect(items.first.name, isNotEmpty);
    });

    test('a series meta carries videos', () {
      final meta = StremioParser.meta(utf8.encode(_fixture('cinemeta_meta_series.json')));
      expect(meta, isNotNull);
      expect(meta!.videos, isNotEmpty);
    });

    test('subtitles', () {
      final subs = StremioParser.subtitles(utf8.encode(_fixture('opensubtitles_subtitles.json')));
      expect(subs, isNotEmpty);
      expect(subs.first.url, startsWith('http'));
    });
  });

  group('routes', () {
    test('transportBase drops the manifest and the query', () {
      expect(StremioRoutes.transportBase('https://a.test/x/manifest.json?k=1'), 'https://a.test/x');
      expect(StremioRoutes.transportBase('https://a.test/x/'), 'https://a.test/x');
    });

    test('resource urls encode ids and extras', () {
      final url = StremioRoutes.url(
        base: 'https://a.test/manifest.json',
        resource: 'catalog',
        type: 'movie',
        id: 'top',
        extras: const [(name: 'genre', value: 'Sci-Fi & Fantasy'), (name: 'skip', value: '')],
      );
      expect(url, startsWith('https://a.test/catalog/movie/top/genre='));
      expect(url, endsWith('.json'));
      expect(url, isNot(contains('skip')));
      expect(url, isNot(contains(' ')));
    });

    test('install links', () {
      expect(StremioRoutes.normalizeInstallLink('stremio://a.test/manifest.json'), 'https://a.test/manifest.json');
      expect(StremioRoutes.normalizeInstallLink('a.test/x'), 'https://a.test/x/manifest.json');
      expect(StremioRoutes.normalizeInstallLink('ftp://a.test'), isNull);
      expect(StremioRoutes.normalizeInstallLink('  '), isNull);
    });

    test('configure url', () {
      expect(StremioRoutes.configureUrl('https://a.test/abc/manifest.json'), 'https://a.test/abc/configure');
    });
  });

  group('secrets', () {
    test('a placeholder is recognised and stable', () {
      final url = 'https://a.test/${'a' * 30}/manifest.json';
      final key = StremioSecrets.placeholderKey(url);
      expect(StremioSecrets.isPlaceholder(key), isTrue);
      expect(StremioSecrets.placeholderKey(url), key);
      expect(key, contains('a.test'));
      expect(key, isNot(contains('a' * 30)));
    });
  });
}
