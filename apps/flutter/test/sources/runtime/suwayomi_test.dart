import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/sources/runtime/suwayomi/suwayomi_models.dart';
import 'package:yorin/sources/runtime/suwayomi/suwayomi_parse.dart';
import 'package:yorin/sources/runtime/suwayomi/suwayomi_rules.dart';

import 'fixtures.dart';

Map<String, Object?> _data(String file) =>
    SuwayomiParse.response(200, File('$contractsDir/suwayomi/$file').readAsBytesSync());

void _expectManga(SourceManga manga, Map<String, Object?> e) {
  expect(manga.url, e['url']);
  expect(manga.title, e['title']);
  expect(manga.thumbnailUrl, e['thumbnailUrl']);
  if (e.containsKey('author')) expect(manga.author, e['author']);
  if (e.containsKey('artist')) expect(manga.artist, e['artist']);
  if (e.containsKey('description')) expect(manga.description, e['description']);
  expect(manga.genres.isEmpty ? null : manga.genres.join(', '), e['genre']);
  expect(manga.status.code, e['status']);
  expect(manga.initialized, e['initialized']);
}

void main() {
  final expected = readFixtureObject('suwayomi/expected.json');
  final base = expected['base']! as String;

  group('rules', () {
    for (final c in (expected['normalizeUrl']! as List).cast<Map<String, Object?>>()) {
      test('normalizeUrl "${c['input']}"', () => expect(SuwayomiRules.normalizeUrl(c['input']! as String), c['output']));
    }
    test('serverId', () {
      for (final c in (expected['serverId']! as List).cast<Map<String, Object?>>()) {
        expect(SuwayomiRules.serverId(c['url']! as String, c['user']! as String), c['value']);
      }
    });
    test('sourceId', () {
      for (final c in (expected['sourceId']! as List).cast<Map<String, Object?>>()) {
        expect(SuwayomiRules.sourceId(c['serverId']! as int, c['remoteSourceId']! as String), c['value']);
      }
    });
    test('authHeader', () {
      for (final c in (expected['authHeader']! as List).cast<Map<String, Object?>>()) {
        expect(SuwayomiRules.authHeader(c['user']! as String, c['password']! as String), c['value']);
      }
    });
  });

  group('parsing', () {
    test('about', () {
      final about = SuwayomiParse.about(_data('about.json'));
      final e = expected['about']! as Map<String, Object?>;
      expect(about.name, e['name']);
      expect(about.version, e['version']);
    });

    test('sources drop the local source and sort', () {
      final sources = SuwayomiParse.sources(_data('sources.json'));
      final e = (expected['sources']! as List).cast<Map<String, Object?>>();
      expect(sources.length, e.length);
      for (final (i, source) in sources.indexed) {
        expect(source.id, e[i]['id']);
        expect(source.name, e[i]['name']);
        expect(source.lang, e[i]['lang']);
        expect(source.displayName, e[i]['displayName']);
        expect(source.iconUrl, e[i]['iconUrl']);
        expect(source.isNsfw, e[i]['isNsfw']);
        expect(source.supportsLatest, e[i]['supportsLatest']);
      }
    });

    test('browse', () {
      final page = SuwayomiParse.browse(_data('browse.json'), base);
      final e = expected['browse']! as Map<String, Object?>;
      expect(page.hasNextPage, e['hasNextPage']);
      final mangas = (e['mangas']! as List).cast<Map<String, Object?>>();
      expect(page.mangas.length, mangas.length);
      for (final (i, manga) in page.mangas.indexed) {
        _expectManga(manga, mangas[i]);
      }
    });

    test('manga', () => _expectManga(SuwayomiParse.manga(_data('manga.json'), base), expected['manga']! as Map<String, Object?>));

    test('chapters newest first', () {
      final chapters = SuwayomiParse.chapters(_data('chapters.json'));
      final e = (expected['chapters']! as List).cast<Map<String, Object?>>();
      expect(chapters.length, e.length);
      for (final (i, chapter) in chapters.indexed) {
        expect(chapter.url, e[i]['url']);
        expect(chapter.name, e[i]['name']);
        expect(chapter.chapterNumber, (e[i]['chapterNumber']! as num).toDouble());
        expect(chapter.scanlator, e[i]['scanlator']);
        expect(chapter.dateUpload, e[i]['dateUpload']);
      }
    });

    test('pages are absolute', () => expect(SuwayomiParse.pages(_data('pages.json'), base), expected['pages']));

    test('extensions', () {
      final extensions = SuwayomiParse.extensions(_data('extensions.json'), base);
      final e = (expected['extensions']! as List).cast<Map<String, Object?>>();
      expect(extensions.length, e.length);
      for (final (i, extension) in extensions.indexed) {
        expect(extension.pkgName, e[i]['pkgName']);
        expect(extension.name, e[i]['name']);
        expect(extension.isInstalled, e[i]['isInstalled']);
        expect(extension.hasUpdate, e[i]['hasUpdate']);
        expect(extension.iconUrl, e[i]['iconUrl']);
      }
    });

    test('errors', () {
      expect(
        () => SuwayomiParse.response(200, File('$contractsDir/suwayomi/error.json').readAsBytesSync()),
        throwsA(isA<SuwayomiException>().having((e) => e.message, 'message', expected['errorMessage'])),
      );
      expect(
        () => SuwayomiParse.response(401, const []),
        throwsA(isA<SuwayomiException>().having((e) => e.failure, 'failure', SuwayomiFailure.unauthorized)),
      );
      expect(
        () => SuwayomiParse.response(200, '<html></html>'.codeUnits),
        throwsA(isA<SuwayomiException>().having((e) => e.failure, 'failure', SuwayomiFailure.notSuwayomi)),
      );
    });
  });
}
