/// Imports a book into the library (iOS `NovelImporter`): the file is copied to `novels/books/<sha256>.<ext>`, a `book`
/// entry of the local source is made from its metadata, and its chapters are the EPUB's spine items (named from the
/// table of contents) or one chapter for a PDF. The entry's url is `sha256:<hex>`, so importing the same file again
/// finds the same entry (also a restored one) and only restores its file.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../data/db/novel_records.dart';
import '../../../data/db/providers.dart';
import '../../../data/db/repositories/novel_repository.dart';
import '../../../domain/novels/book_file_detector.dart';
import '../../../domain/novels/epub.dart';
import '../../../domain/novels/novel_ids.dart';
import 'book_files.dart';
import '../../../l10n/l10n.dart';

class BookImportException implements Exception {
  BookImportException([String? message]) : message = message ?? currentL10n().novelsBooksImportUnreadable;
  final String message;

  @override
  String toString() => message;
}

class ImportedBook {
  const ImportedBook({required this.novelId, required this.isNew, required this.title});
  final int novelId;
  final bool isNew;
  final String title;
}

/// Where a book from a catalog belongs: its source (an OPDS server or Project Gutenberg), the url that source knows it
/// by, and the details the catalog gave.
class BookOrigin {
  const BookOrigin({
    required this.sourceId,
    required this.url,
    this.title,
    this.author,
    this.summary,
    this.coverUrl,
    this.fileMetadataFirst = false,
  });

  final int sourceId;
  final String url;
  final String? title;
  final String? author;
  final String? summary;

  /// A public cover address (Project Gutenberg); never one of a server that needs a sign-in.
  final String? coverUrl;

  /// A plugin's book file: the file's own title and author win and these are only the fallback.
  final bool fileMetadataFirst;
}

/// What a PDF gives at import.
class PdfProbe {
  const PdfProbe({required this.pages, this.title, this.author, this.cover});
  final int pages;
  final String? title;
  final String? author;

  /// The first page as a JPEG.
  final Uint8List? cover;
}

/// Reads a PDF's metadata and renders its first page. The default checks the header and counts pages without a
/// cover; the app overrides [pdfProbeProvider] with the PDF engine (see the wiring).
abstract interface class PdfProbeService {
  /// Null when the data is not a readable, unlocked PDF.
  Future<PdfProbe?> probe(Uint8List data);
}

class BasicPdfProbe implements PdfProbeService {
  const BasicPdfProbe();

  @override
  Future<PdfProbe?> probe(Uint8List data) async {
    if (data.length < 8) return null;
    final head = String.fromCharCodes(data.sublist(0, data.length < 1024 ? data.length : 1024));
    if (!head.contains('%PDF-')) return null;
    final text = String.fromCharCodes(data);
    if (text.contains('/Encrypt')) return null;
    final count = RegExp(r'/Type\s*/Page(?![s\w])').allMatches(text).length;
    return PdfProbe(pages: count < 1 ? 1 : count);
  }
}

final pdfProbeProvider = Provider<PdfProbeService>((ref) => const BasicPdfProbe());

/// The name of the one chapter of a PDF.
const pdfChapterUrl = 'book.pdf';

class NovelImporter {
  NovelImporter({required this.repository, required this.files, required this.pdf});

  final NovelRepository repository;
  final NovelFiles files;
  final PdfProbeService pdf;

  /// A picked or opened file: an EPUB or a PDF.
  Future<ImportedBook> importBook(File file) async {
    final data = await file.readAsBytes();
    final fallbackTitle = p.basenameWithoutExtension(file.path);
    final isPdf = file.path.toLowerCase().endsWith('.pdf') || BookFileDetector.detect(data).format == BookFormat.pdf;
    return isPdf ? importPdf(data, fallbackTitle: fallbackTitle) : importEpub(data, fallbackTitle: fallbackTitle);
  }

  /// A file a plugin offered, already downloaded and checked: imported as a book of the plugin's source, with
  /// `<novel path>#file:<file url>` as its url. The file is moved into book storage.
  Future<ImportedBook> importDownloaded(File file, {required BookFormat format, required BookOrigin origin}) async {
    final fallbackTitle = origin.title ?? p.basenameWithoutExtension(file.path);
    final data = await file.readAsBytes();
    try {
      return switch (format) {
        BookFormat.pdf => await importPdf(data, fallbackTitle: fallbackTitle, origin: origin, moving: file),
        BookFormat.epub => await importEpub(data, fallbackTitle: fallbackTitle, origin: origin, moving: file),
        _ => await importOther(data, format: format, fallbackTitle: fallbackTitle, origin: origin, moving: file),
      };
    } finally {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }

  /// A format Yorin does not read itself (MOBI, FB2, TXT, ...): a `book` entry with the file stored under its detected
  /// extension and no chapters. Its page shows the format and opens it in another app.
  Future<ImportedBook> importOther(
    Uint8List data, {
    required BookFormat format,
    required String fallbackTitle,
    required BookOrigin origin,
    File? moving,
  }) async {
    final localUrl = NovelIds.localBookUrl(data);
    final sha = NovelFiles.hashIn(localUrl)!;
    await files.store(data, sha256: sha, ext: format.fileExtension, moving: moving);
    final (stored, isNew) = _findOrCreate(origin: origin, localUrl: localUrl, title: _blank(origin.title) ?? fallbackTitle, author: origin.author);
    var record = stored.copyWith(
      filePath: NovelFiles.relativeBookPath(sha, ext: format.fileExtension),
      fileSha256: sha,
      initialized: true,
      lastUpdate: stored.lastUpdate == 0 ? DateTime.now().millisecondsSinceEpoch : stored.lastUpdate,
    );
    record = repository.save(record);
    final id = record.id;
    if (id == null) throw BookImportException();
    if (isNew) repository.setFavorite(id, true);
    return ImportedBook(novelId: id, isNew: isNew, title: record.title);
  }

  Future<ImportedBook> importEpub(Uint8List data, {required String fallbackTitle, BookOrigin? origin, File? moving}) async {
    final EpubBook book;
    try {
      book = EpubBook.parse(data);
    } on EpubException catch (e) {
      throw BookImportException(e.message);
    }
    final localUrl = NovelIds.localBookUrl(data);
    final sha = NovelFiles.hashIn(localUrl)!;
    await files.store(data, sha256: sha, ext: 'epub', cover: book.coverData(), moving: moving);

    final fileTitle = _blank(book.metadata.title?.trim());
    final first = origin?.fileMetadataFirst == true;
    final title = first ? fileTitle ?? _blank(origin?.title) ?? fallbackTitle : _blank(origin?.title) ?? fileTitle ?? fallbackTitle;
    final author = first ? _blank(book.metadata.author) ?? origin?.author : origin?.author ?? book.metadata.author;
    final (stored, isNew) = _findOrCreate(origin: origin, localUrl: localUrl, title: title, author: author);
    var record = stored.copyWith(
      filePath: NovelFiles.relativeBookPath(sha),
      fileSha256: sha,
      initialized: true,
      lastUpdate: stored.lastUpdate == 0 ? DateTime.now().millisecondsSinceEpoch : stored.lastUpdate,
    );
    record = repository.save(record);
    final id = record.id;
    if (id == null) throw BookImportException();

    // A table of contents with parts or volumes (level-1 entries over chapters): they become volumes 1, 2, ..., in
    // order (the schema keeps a number, not the part's title).
    final parts = <String>[];
    for (final chapter in book.chapters) {
      final volume = chapter.volume;
      if (volume != null && !parts.contains(volume)) parts.add(volume);
    }
    final chapters = [
      for (final chapter in book.chapters)
        NovelChapterRecord(
          novelId: id,
          url: chapter.href,
          name: chapter.name,
          number: chapter.number.toDouble(),
          volume: parts.length >= 2 && chapter.volume != null && parts.contains(chapter.volume)
              ? (parts.indexOf(chapter.volume!) + 1).toDouble()
              : -1,
        ),
    ];
    repository.syncChapters(chapters, id);
    if (isNew) repository.setFavorite(id, true);
    return ImportedBook(novelId: id, isNew: isNew, title: record.title);
  }

  /// A PDF: one chapter (`book.pdf`) that opens in the PDF reader, the first page as its cover.
  Future<ImportedBook> importPdf(Uint8List data, {required String fallbackTitle, BookOrigin? origin, File? moving}) async {
    final probe = await pdf.probe(data);
    if (probe == null || probe.pages < 1) throw BookImportException();
    final localUrl = NovelIds.localBookUrl(data);
    final sha = NovelFiles.hashIn(localUrl)!;
    await files.store(data, sha256: sha, ext: 'pdf', cover: probe.cover, moving: moving);

    final first = origin?.fileMetadataFirst == true;
    final fileTitle = _blank(probe.title?.trim());
    final title = first ? fileTitle ?? _blank(origin?.title) ?? fallbackTitle : _blank(origin?.title) ?? fileTitle ?? fallbackTitle;
    final author = first ? _blank(probe.author?.trim()) ?? origin?.author : origin?.author ?? _blank(probe.author?.trim());
    final (stored, isNew) = _findOrCreate(origin: origin, localUrl: localUrl, title: title, author: author);
    var record = stored.copyWith(
      filePath: NovelFiles.relativeBookPath(sha, ext: 'pdf'),
      fileSha256: sha,
      initialized: true,
      lastUpdate: stored.lastUpdate == 0 ? DateTime.now().millisecondsSinceEpoch : stored.lastUpdate,
    );
    record = repository.save(record);
    final id = record.id;
    if (id == null) throw BookImportException();
    repository.syncChapters([NovelChapterRecord(novelId: id, url: pdfChapterUrl, name: record.title, number: 1)], id);
    if (isNew) repository.setFavorite(id, true);
    return ImportedBook(novelId: id, isNew: isNew, title: record.title);
  }

  /// The stored entry of this book (a file imported before, a restored entry, or one added from the catalog before),
  /// else a new `book` entry, not yet in the library.
  (NovelRecord, bool) _findOrCreate({BookOrigin? origin, required String localUrl, required String title, String? author}) {
    final sourceId = origin?.sourceId ?? NovelIds.localSourceId;
    final url = origin?.url ?? localUrl;
    final stored = repository.bySource(sourceId, url);
    if (stored != null) return (stored, false);
    final record = NovelRecord(
      sourceId: sourceId,
      url: url,
      title: title,
      author: author,
      description: origin?.summary,
      coverUrl: origin?.coverUrl,
      kind: NovelKind.book,
      status: 2,
    );
    return (repository.networkToLocal(record), true);
  }

  static String? _blank(String? text) => text == null || text.isEmpty ? null : text;

  /// The hash of a file's bytes as `sha256:<hex>`.
  static String hashOf(List<int> data) => 'sha256:${sha256.convert(data)}';
}

final novelImporterProvider = FutureProvider<NovelImporter>((ref) async {
  final files = await ref.watch(novelFilesProvider.future);
  return NovelImporter(repository: ref.watch(novelRepositoryProvider), files: files, pdf: ref.watch(pdfProbeProvider));
});
