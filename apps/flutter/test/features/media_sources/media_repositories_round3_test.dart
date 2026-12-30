import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/media_sources/media_extensions_model.dart';
import 'package:yorin/features/novels/books/book_browse_sections.dart';
import 'package:yorin/features/novels/books/book_servers.dart';
import 'package:yorin/features/sources/source_links.dart';

List<int> json(Object value) => utf8.encode(jsonEncode(value));

void main() {
  group('RepositoryLinkCheck.familyOf (iOS kind(url:body:))', () {
    const plain = 'https://example.com/repo/index.json';

    test('an Aniyomi repository by its name wins over the body', () {
      expect(RepositoryLinkCheck.familyOf('https://github.com/someone/aniyomi-extensions', json({'sources': []})), ApkFamily.aniyomi);
    });

    test('no body falls back to the address, else unusable', () {
      expect(RepositoryLinkCheck.familyOf('https://example.com/repo/index.pb', null), ApkFamily.mihon);
      expect(RepositoryLinkCheck.familyOf(plain, null), isNull);
    });

    test('a gzip stream is a Mihon store index', () {
      expect(RepositoryLinkCheck.familyOf(plain, [0x1F, 0x8B, 0x08, 0x00]), ApkFamily.mihon);
    });

    test('a Mihon repo.json, anime or manga by its text', () {
      expect(RepositoryLinkCheck.familyOf(plain, json({'index_v2': 'x'})), ApkFamily.mihon);
      expect(RepositoryLinkCheck.familyOf(plain, json({'index_v2': 'x', 'name': 'AnimeExtension store'})), ApkFamily.aniyomi);
      expect(RepositoryLinkCheck.familyOf(plain, json({'name': 'other'})), isNull);
    });

    test('an APK list (pkg + apk)', () {
      expect(RepositoryLinkCheck.familyOf(plain, json([{'pkg': 'eu.kanade.x', 'apk': 'x.apk'}])), ApkFamily.mihon);
      expect(RepositoryLinkCheck.familyOf(plain, json([{'pkg': 'eu.kanade.tachiyomi.animeextension.x', 'apk': 'x.apk'}])), ApkFamily.aniyomi);
      expect(RepositoryLinkCheck.familyOf(plain, json([{'id': 1}])), isNull);
      expect(RepositoryLinkCheck.familyOf(plain, utf8.encode('<html>not found</html>')), isNull);
    });

    test('media field messages', () {
      expect(RepositoryLinkCheck.message(null, field: RepositoryField.media),
          "This link isn't a repository Yorin can use. Paste a media source repository (media.json or a Zangetsu index.json).");
      expect(RepositoryLinkCheck.message(ApkFamily.aniyomi, field: RepositoryField.media), startsWith('This is an Aniyomi'));
    });
  });

  group('MediaRepoInput.networkErrorText (iOS URLError.localizedDescription)', () {
    final request = RequestOptions(path: 'https://example.com');

    test('transport failures read as the system lines', () {
      expect(MediaRepoInput.networkErrorText(DioException(requestOptions: request, type: DioExceptionType.connectionTimeout)),
          'The request timed out.');
      expect(
        MediaRepoInput.networkErrorText(DioException(
          requestOptions: request,
          type: DioExceptionType.connectionError,
          error: const SocketException('Failed host lookup: example.invalid'),
        )),
        'A server with the specified hostname could not be found.',
      );
      expect(MediaRepoInput.networkErrorText(DioException(requestOptions: request, type: DioExceptionType.connectionError)),
          'Could not connect to the server.');
    });

    test('anything else is explained by the link check', () {
      expect(MediaRepoInput.networkErrorText(const FormatException('bad')), isNull);
      expect(MediaRepoInput.networkErrorText(Exception('HTTP 404')), isNull);
    });
  });

  test('book server presets use the native SF Symbols', () {
    expect({for (final p in BookServerPreset.values) p: presetSymbol(p)}, {
      BookServerPreset.calibreWeb: 'books.vertical.fill',
      BookServerPreset.kavita: 'square.stack.3d.up.fill',
      BookServerPreset.komga: 'server.rack',
      BookServerPreset.standardEbooks: 'text.book.closed.fill',
      BookServerPreset.other: 'network',
    });
  });
}
