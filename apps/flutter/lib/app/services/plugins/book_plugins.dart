/// The PDF engine (`pdfrx`, PDFium) behind the Books import probe and the PDF reader, and the novel reader's host
/// over the imported book files, the battery and an imported font.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/db/novel_records.dart';
import '../../../domain/novels/epub.dart';
import '../../../domain/novels/pdf_reading.dart' hide PdfRect;
import '../../../domain/novels/pdf_reading.dart' as reading show PdfRect;
import '../../../features/novels/books/book_files.dart';
import '../../../features/novels/books/book_importer.dart';
import '../../../features/novels/reader/novel_reader_host.dart';
import '../../../sources/js/js_sources_provider.dart';
import 'device_plugins.dart' as device;
import '../../../l10n/l10n.dart';

/// A PDF opened with pdfrx, as the reader's [PdfDocumentSource]. Pages render to RGBA (PDFium gives BGRA).
class PdfrxDocumentSource implements PdfDocumentSource {
  PdfrxDocumentSource(this._document);

  static Future<PdfrxDocumentSource?> open(File file) async {
    try {
      return PdfrxDocumentSource(await PdfDocument.openFile(file.path));
    } catch (_) {
      return null;
    }
  }

  final PdfDocument _document;

  @override
  int get pageCount => _document.pages.length;

  @override
  Future<PdfPageSize> pageSize(int index) async {
    final page = _document.pages[index];
    return PdfPageSize(page.width, page.height);
  }

  @override
  Future<PdfRenderedPage> render(int index, {required double scale}) async {
    final page = _document.pages[index];
    final width = (page.width * scale).round().clamp(1, 8192);
    final height = (page.height * scale).round().clamp(1, 8192);
    final image = await page.render(
      fullWidth: width.toDouble(),
      fullHeight: height.toDouble(),
      backgroundColor: 0xFFFFFFFF,
    );
    if (image == null) return PdfRenderedPage(rgba: Uint8List(width * height * 4), width: width, height: height);
    try {
      return PdfRenderedPage(rgba: _bgraToRgba(image.pixels), width: image.width, height: image.height);
    } finally {
      image.dispose();
    }
  }

  @override
  Future<List<PdfRawOutline>> outline() async {
    List<PdfRawOutline> convert(List<PdfOutlineNode> nodes) => [
          for (final node in nodes)
            PdfRawOutline(
              title: node.title,
              page: node.dest == null ? null : node.dest!.pageNumber - 1,
              children: convert(node.children),
            ),
        ];
    try {
      return convert(await _document.loadOutline());
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<int>> search(String query) async {
    final needle = _fold(query);
    if (needle.isEmpty) return const [];
    final found = <int>[];
    for (var i = 0; i < _document.pages.length; i++) {
      final text = await _document.pages[i].loadText();
      if (text != null && _fold(text.fullText).contains(needle)) found.add(i);
    }
    return found;
  }

  @override
  Future<List<reading.PdfRect>> matchRects(int index, String query) async {
    final needle = _fold(query);
    if (needle.isEmpty || index < 0 || index >= _document.pages.length) return const [];
    final page = _document.pages[index];
    final text = await page.loadText();
    if (text == null) return const [];
    // The folded text with, for each of its characters, the index of the character it came from.
    final folded = StringBuffer();
    final source = <int>[];
    final full = text.fullText;
    for (var i = 0; i < full.length; i++) {
      final f = _fold(full[i]);
      folded.write(f);
      for (var k = 0; k < f.length; k++) {
        source.add(i);
      }
    }
    final haystack = folded.toString();
    final w = page.width <= 0 ? 1.0 : page.width;
    final h = page.height <= 0 ? 1.0 : page.height;
    final out = <reading.PdfRect>[];
    for (var at = haystack.indexOf(needle); at >= 0; at = haystack.indexOf(needle, at + needle.length)) {
      final first = source[at];
      final last = source[at + needle.length - 1];
      // One box a line: characters whose vertical extents overlap belong to the same line.
      double? l, t, r, b;
      void flush() {
        if (l == null) return;
        out.add(reading.PdfRect(l! / w, (h - t!) / h, r! / w, (h - b!) / h));
        l = t = r = b = null;
      }

      for (var c = first; c <= last && c < text.charRects.length; c++) {
        final rect = text.charRects[c];
        if (rect.isEmpty) continue;
        if (l != null && (rect.top < b! || rect.bottom > t!)) flush();
        l = l == null ? rect.left : math.min(l!, rect.left);
        r = r == null ? rect.right : math.max(r!, rect.right);
        t = t == null ? rect.top : math.max(t!, rect.top);
        b = b == null ? rect.bottom : math.min(b!, rect.bottom);
      }
      flush();
    }
    return out;
  }

  @override
  Future<void> close() => _document.dispose();

  int get _rawPageCount => _document.pages.length;
}

/// iOS `NovelPDFOutline.entries(at:)`: opens the file only for its outline (the title page's Contents). A file that
/// will not open, or a locked one, has none.
Future<List<PdfOutlineEntry>> pdfrxOutlineEntries(File file) async {
  final PdfDocument document;
  try {
    document = await PdfDocument.openFile(file.path);
  } catch (_) {
    return const [];
  }
  try {
    if (document.isEncrypted && document.permissions == null) return const [];
    final source = PdfrxDocumentSource(document);
    return PdfReading.outlineEntries(await source.outline(), total: source.pageCount);
  } catch (_) {
    return const [];
  } finally {
    await document.dispose();
  }
}

Uint8List _bgraToRgba(Uint8List bgra) {
  final out = Uint8List.fromList(bgra);
  for (var i = 0; i + 3 < out.length; i += 4) {
    final b = out[i];
    out[i] = out[i + 2];
    out[i + 2] = b;
  }
  return out;
}

/// Case- and accent-insensitive text for search.
String _fold(String text) {
  const from = 'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyy';
  final lower = text.toLowerCase();
  final buffer = StringBuffer();
  for (final rune in lower.runes) {
    final char = String.fromCharCode(rune);
    final at = from.indexOf(char);
    buffer.write(at < 0 ? char : to[at]);
  }
  return buffer.toString();
}

/// The import probe on pdfrx: the page count, the locked state and page 1 as a JPEG cover. PDFium's document info
/// (title, author) is not exposed by pdfrx, so the importer names the book from the file.
class PdfrxProbe implements PdfProbeService {
  const PdfrxProbe();

  @override
  Future<PdfProbe?> probe(Uint8List data) async {
    PdfDocument? document;
    try {
      document = await PdfDocument.openData(data);
      if (document.isEncrypted && document.permissions == null) return null;
      final source = PdfrxDocumentSource(document);
      final pages = source._rawPageCount;
      if (pages == 0) return null;
      Uint8List? cover;
      try {
        final first = document.pages.first;
        final scale = 900 / (first.height <= 0 ? 900 : first.height);
        final rendered = await source.render(0, scale: scale);
        final image = img.Image.fromBytes(
          width: rendered.width,
          height: rendered.height,
          bytes: rendered.rgba.buffer,
          numChannels: 4,
        );
        cover = img.encodeJpg(image, quality: 80);
      } catch (_) {}
      return PdfProbe(pages: pages, cover: cover);
    } catch (_) {
      return null;
    } finally {
      await document?.dispose();
    }
  }
}

/// The novel reader's host: the imported EPUB or PDF of a book entry, an imported font kept as a data URL in the
/// app's support folder, the battery level and links in the system browser.
class AppNovelReaderHost implements NovelReaderHost {
  AppNovelReaderHost(this._ref);
  final Ref _ref;

  Future<File?> _bookFile(NovelRecord novel) async {
    final files = await _ref.read(novelFilesProvider.future);
    final file = files.bookFile(novel);
    return file != null && file.existsSync() ? file : null;
  }

  @override
  Future<EpubBook?> epub(NovelRecord novel) async {
    final file = await _bookFile(novel);
    if (file == null || p.extension(file.path).toLowerCase() == '.pdf') return null;
    try {
      return EpubBook.parse(await file.readAsBytes());
    } catch (_) {
      return null;
    }
  }

  @override
  Future<PdfDocumentSource?> pdf(NovelRecord novel) async {
    final file = await _bookFile(novel);
    if (file == null) return null;
    return PdfrxDocumentSource.open(file);
  }

  Future<File> _fontFile() async {
    final root = await _ref.read(jsStorageDirectoryProvider.future);
    return File(p.join(root.path, 'novel-reader-font.json'));
  }

  @override
  Future<NovelCustomFont?> customFont() async {
    try {
      final file = await _fontFile();
      if (!file.existsSync()) return null;
      final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final font = NovelCustomFont(family: json['family'] as String, dataUrl: json['dataUrl'] as String);
      await _register(font);
      return font;
    } catch (_) {
      return null;
    }
  }

  @override
  bool get canImportFont => true;

  /// iOS `NovelCustomFont.importFont`: the family cleaned for the reader's CSS, the file kept (one at a time) and
  /// registered with the engine (`CTFontManagerRegisterFontsForURL`) so the settings preview draws in it. Throws when
  /// the file is not a font; the settings sheet shows "Couldn't import the font".
  @override
  Future<NovelCustomFont?> importFont(BuildContext context) async {
    final picked = await device.pickFontFile();
    if (picked == null) return null;
    if (picked.bytes.isEmpty) throw FormatException(currentL10n().coreFileEmpty);
    final font = NovelCustomFont(family: NovelFontNames.family(picked.name), dataUrl: picked.dataUrl);
    final file = await _fontFile();
    await file.writeAsString(jsonEncode({'family': font.family, 'dataUrl': font.dataUrl}));
    await _register(font);
    return font;
  }

  /// Fonts registered this run, by family; Flutter's engine keeps them for the process (`.process` scope on iOS).
  static final _registered = <String>{};

  /// Loads the font's bytes under its family so `TextStyle(fontFamily:)` finds it. WOFF and WOFF2 load only where
  /// the engine reads them; the reader's web view uses the data URL either way.
  static Future<void> _register(NovelCustomFont font) async {
    if (_registered.contains(font.family)) return;
    final comma = font.dataUrl.indexOf(',');
    if (comma < 0) return;
    try {
      final bytes = base64Decode(font.dataUrl.substring(comma + 1));
      final loader = FontLoader(font.family)..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      _registered.add(font.family);
    } catch (_) {}
  }

  @override
  Future<void> removeFont() async {
    final file = await _fontFile();
    if (file.existsSync()) await file.delete();
  }

  @override
  Future<double?> batteryLevel() => device.batteryLevel();

  @override
  Future<bool> batteryCharging() => device.batteryCharging();

  @override
  Future<void> openLink(Uri url) async {
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }
}
