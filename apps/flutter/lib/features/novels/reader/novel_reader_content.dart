/// One chapter ready for the reader (iOS `NovelContentLoader`): an EPUB's spine item, else the downloaded file, else
/// the plugin. An EPUB's images are inlined as data URLs (the reader is a web view with no book scheme), and its own
/// stylesheets go along for `publisherStyles`.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../../data/db/novel_records.dart';
import '../../../domain/novels/epub.dart';
import '../../../domain/novels/novel_reading.dart';
import '../browse/novel_hub.dart';
import '../details/novel_downloads.dart';
import 'novel_reader_web.dart';
import '../../../l10n/l10n.dart';

class NovelChapterContent {
  const NovelChapterContent({required this.html, required this.baseUrl, required this.words, this.css});
  final String html;

  /// What relative links and images in [html] resolve against.
  final String baseUrl;
  final int words;

  /// An EPUB's own stylesheets (`open.css`); null for anything else.
  final String? css;
}

class NovelContentException implements Exception {
  const NovelContentException(this.message);
  final String message;

  static NovelContentException get missing => NovelContentException(currentL10n().novelsReaderChapterMissing);
  static NovelContentException get bookFileMissing => NovelContentException(currentL10n().novelsReaderBookFileMissing);

  @override
  String toString() => message;
}

/// Where a chapter's HTML comes from.
class NovelContentLoader {
  NovelContentLoader({required this.hub, required this.downloads});
  final NovelHub hub;
  final NovelDownloads downloads;

  /// The base address of a book's chapter: `https://reader.yorin.invalid/book/<novel id>/<zip path>`.
  static String bookBase(int novelId, String href) =>
      '${NovelReaderAssets.origin}/book/$novelId/${Uri(path: href).path}';

  /// The `(novel id, zip path)` a link the reader resolved points to, or null for a link that is not in a book.
  static (int, String)? parseBookUrl(String url) {
    final prefix = '${NovelReaderAssets.origin}/book/';
    if (!url.startsWith(prefix)) return null;
    final rest = url.substring(prefix.length);
    final slash = rest.indexOf('/');
    if (slash < 0) return null;
    final id = int.tryParse(rest.substring(0, slash));
    if (id == null) return null;
    var path = rest.substring(slash + 1);
    final hash = path.indexOf('#');
    if (hash >= 0) path = path.substring(0, hash);
    return (id, EpubBook.percentDecode(path));
  }

  Future<NovelChapterContent> load({required NovelRecord novel, required NovelChapterRecord chapter, EpubBook? book, required bool isFileBook}) async {
    final novelId = novel.id;
    final chapterId = chapter.id;
    if (novelId == null || chapterId == null) throw NovelContentException.missing;
    if (isFileBook) {
      if (book == null) throw NovelContentException.bookFileMissing;
      final data = book.resource(chapter.url);
      if (data == null) throw NovelContentException.missing;
      final raw = _decode(data);
      return NovelChapterContent(
        html: inlineImages(raw, book, chapter.url),
        baseUrl: bookBase(novelId, chapter.url),
        words: NovelReadingMath.wordCount(raw),
        css: book.cssForChapter(chapter.url, raw),
      );
    }
    final site = hub.effectiveSite(novel.sourceId, known: [novel.url]) ?? '';
    final base = Uri.tryParse(site)?.hasScheme ?? false ? site : 'about:blank';
    final file = downloads.fileOf(novelId, chapterId);
    if (await file.exists()) {
      try {
        final html = await file.readAsString();
        return NovelChapterContent(html: html, baseUrl: base, words: NovelReadingMath.wordCount(html));
      } on FileSystemException {
        // A damaged file falls back to the plugin.
      }
    }
    final html = await downloads.fetch(novel, chapter);
    return NovelChapterContent(html: html, baseUrl: base, words: NovelReadingMath.wordCount(html));
  }

  static String _decode(Uint8List data) {
    try {
      return utf8.decode(data);
    } catch (_) {
      return latin1.decode(data);
    }
  }

  static final _imgSrc = RegExp(r'''(<img\b[^>]*?\bsrc\s*=\s*)(["'])(.*?)\2''', caseSensitive: false, dotAll: true);
  static final _imageHref =
      RegExp(r'''(<image\b[^>]*?\b(?:xlink:)?href\s*=\s*)(["'])(.*?)\2''', caseSensitive: false, dotAll: true);

  /// Images of the book as data URLs, so the web view needs no way to the archive.
  static String inlineImages(String html, EpubBook book, String chapterHref) {
    String swap(Match m) {
      final src = m.group(3)!;
      if (src.startsWith('data:') || RegExp(r'^[a-z][a-z0-9+.-]*:', caseSensitive: false).hasMatch(src)) return m.group(0)!;
      final path = EpubBook.resolve(src, chapterHref, keepFragment: false);
      final data = book.resource(path);
      if (data == null) return m.group(0)!;
      return '${m.group(1)}${m.group(2)}data:${mimeOf(path)};base64,${base64Encode(data)}${m.group(2)}';
    }

    return html.replaceAllMapped(_imgSrc, swap).replaceAllMapped(_imageHref, swap);
  }

  static String mimeOf(String path) {
    final dot = path.lastIndexOf('.');
    return switch (dot < 0 ? '' : path.substring(dot + 1).toLowerCase()) {
      'png' => 'image/png',
      'gif' => 'image/gif',
      'svg' => 'image/svg+xml',
      'webp' => 'image/webp',
      'jpg' || 'jpeg' => 'image/jpeg',
      _ => 'application/octet-stream',
    };
  }
}
