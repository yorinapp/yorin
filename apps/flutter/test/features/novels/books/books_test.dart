import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/novels/novel_ids.dart';
import 'package:yorin/domain/novels/opds.dart';
import 'package:yorin/features/novels/books/book_catalog_client.dart';
import 'package:yorin/features/novels/books/book_files.dart';
import 'package:yorin/features/novels/books/book_importer.dart';
import 'package:yorin/features/novels/books/book_servers.dart';

void main() {
  group('BookServer', () {
    test('normalizedAddress assumes https and strips the trailing slash', () {
      expect(BookServer.normalizedAddress(' books.example:8083/ '), 'https://books.example:8083');
      expect(BookServer.normalizedAddress('http://a.b/opds//'), 'http://a.b/opds');
      expect(BookServer.normalizedAddress('ftp://a.b'), isNull);
      expect(BookServer.normalizedAddress('   '), isNull);
    });

    test('start pages per preset', () {
      expect(BookServer.startUrlFor(BookServerPreset.calibreWeb, 'https://h', ''), 'https://h/opds');
      expect(BookServer.startUrlFor(BookServerPreset.kavita, 'https://h', 'KEY'), 'https://h/api/opds/KEY');
      expect(BookServer.startUrlFor(BookServerPreset.komga, 'https://h', ''), 'https://h/opds/v1.2/catalog');
      expect(BookServer.startUrlFor(BookServerPreset.standardEbooks, '', ''), BookServer.standardEbooksStart);
    });

    test('source id is the OPDS id of the start page and user', () {
      expect(
        BookServer.makeSourceId(BookServerPreset.other, 'https://h/opds', 'me', ''),
        NovelIds.opdsSourceId('https://h/opds', user: 'me'),
      );
    });

    test('json round trip', () {
      final server = BookServer(
        sourceId: NovelIds.opdsSourceId('https://h/opds'),
        preset: BookServerPreset.other,
        name: 'h',
        address: 'https://h/opds',
        userName: '',
        addedAt: 5,
      );
      final back = BookServer.fromJson(jsonDecode(jsonEncode(server.toJson())));
      expect(back?.sourceId, server.sourceId);
      expect(back?.preset, BookServerPreset.other);
    });
  });

  group('BookCatalogClient', () {
    test('sends the sign-in only to its own origin', () {
      final client = BookCatalogClient(startUrl: 'https://h/opds', user: 'u', password: 'p');
      expect(client.headersFor('https://h/cover.jpg')['Authorization'], isNotNull);
      expect(client.headersFor('https://other/cover.jpg').containsKey('Authorization'), isFalse);
    });

    test('errors read as the iOS texts', () {
      expect(const BookCatalogError.unauthorized().message, 'The server refused these sign-in details.');
      expect(const BookCatalogError.http(500).message, 'The server answered with an error (500).');
      expect(BookCatalogError.from(const OpdsException(OpdsFailureKind.notAFeed)), const BookCatalogError.notACatalog());
    });
  });

  test('BookEntry picks the EPUB over the PDF', () {
    final entry = BookEntry.publication(const OpdsPublication(
      id: 'urn:1',
      title: 'T',
      acquisitions: [
        OpdsAcquisition(href: 'https://h/a.pdf', type: 'application/pdf'),
        OpdsAcquisition(href: 'https://h/a.epub', type: 'application/epub+zip'),
      ],
    ));
    expect(entry.id, 'urn:1');
    expect(entry.choice?.format, OpdsBookFormat.epub);
  });

  test('BasicPdfProbe counts pages and refuses non PDFs', () async {
    const probe = BasicPdfProbe();
    final pdf = Uint8List.fromList(utf8.encode('%PDF-1.4\n<< /Type /Page >>\n<< /Type /Page >>\n<< /Type /Pages >>'));
    expect((await probe.probe(pdf))?.pages, 2);
    expect(await probe.probe(Uint8List.fromList(utf8.encode('hello world, not a pdf'))), isNull);
  });

  test('NovelFiles paths', () {
    expect(NovelFiles.relativeBookPath('ab', ext: 'pdf'), 'books/ab.pdf');
    expect(NovelFiles.hashIn('sha256:ff'), 'ff');
    expect(NovelFiles.hashIn('x'), isNull);
  });
}
