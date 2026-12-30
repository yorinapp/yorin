/// Downloads a catalog book's file and imports it (an EPUB or a PDF) with the catalog as its origin (iOS `BookImport`).
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../data/db/novel_records.dart';
import '../../../domain/novels/gutenberg.dart';
import '../../../domain/novels/novel_ids.dart';
import '../../../domain/novels/opds.dart';
import 'book_catalog_client.dart';
import 'book_files.dart';
import 'book_importer.dart';

class BookImport {
  BookImport(this._ref);
  final Ref _ref;

  /// The folder downloads stream into before they are moved into book storage.
  Future<Directory> temporaryDirectory() async {
    final files = await _ref.read(novelFilesProvider.future);
    return Directory(p.join(files.root.path, 'tmp'));
  }

  /// Gets the file of a Project Gutenberg book back when it is gone from this device (the entry keeps the ebook
  /// number as its url): its page is read, the file downloaded again and imported under the same entry. False for any
  /// other book (an OPDS server's or a file: the page offers "Import again") and when the catalog does not answer.
  Future<bool> restore(NovelRecord novel) async {
    if (novel.sourceId != NovelIds.gutenbergSourceId) return false;
    final number = int.tryParse(novel.url);
    if (number == null) return false;
    try {
      final context = BookCatalogContext.gutenberg();
      final feed = await context.client.feed(Gutenberg.detailUrl(number));
      final publication = feed.publications.firstOrNull;
      final choice = publication == null ? null : Opds.pickAcquisition(publication.acquisitions);
      if (publication == null || choice == null) return false;
      final entry = BookEntry(
        id: novel.url,
        title: novel.title,
        authors: [?novel.author],
        cover: Gutenberg.coverUrl(number),
        publication: publication,
        gutenbergNumber: number,
      );
      await add(entry: entry, choice: choice, context: context);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<ImportedBook> add({
    required BookEntry entry,
    required ({OpdsAcquisition acquisition, OpdsBookFormat format}) choice,
    required BookCatalogContext context,
    void Function(int received, int? total)? progress,
  }) async {
    final importer = await _ref.read(novelImporterProvider.future);
    final file = await context.client.download(choice.acquisition.href, await temporaryDirectory(), progress: progress);
    final origin = BookOrigin(
      sourceId: context.sourceId,
      url: entry.id,
      title: entry.title,
      author: entry.authors.isEmpty ? null : entry.authors.join(', '),
      summary: entry.summary,
      coverUrl: context.isGutenberg ? entry.cover : null,
    );
    try {
      final data = await file.readAsBytes();
      return switch (choice.format) {
        OpdsBookFormat.epub => await importer.importEpub(data, fallbackTitle: entry.title, origin: origin, moving: file),
        OpdsBookFormat.pdf => await importer.importPdf(data, fallbackTitle: entry.title, origin: origin, moving: file),
      };
    } finally {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }
}

final bookImportProvider = Provider<BookImport>(BookImport.new);
