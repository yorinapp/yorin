/// What a downloaded book file is, by its content (docs/NOVELS_PLAN.md, "Formats", detection steps 1-10). The
/// plugin's `format` is only a hint and never counts. Reference: `shared/novel-runtime/harness/detect.mjs`.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'book_zip.dart';

/// Why a finished download is not a book.
enum BookFileRejection { html, archive, unknown }

enum BookFormat {
  epub('epub'),
  pdf('pdf'),
  mobi('mobi'),
  azw('azw'),
  djvu('djvu'),
  rtf('rtf'),
  cbr('cbr'),
  cbz('cbz'),
  docx('docx'),
  fb2Zip('fb2.zip'),
  fb2('fb2'),
  txt('txt');

  const BookFormat(this.value);

  /// The raw name and the extension a stored file gets.
  final String value;

  String get fileExtension => value;

  /// Yorin's own readers open it; every other format goes to another app.
  bool get readsInApp => this == epub || this == pdf;

  /// A plugin hint (`azw3` is the same container as `mobi`); null for anything unknown.
  static BookFormat? fromHint(String? hint) {
    final v = (hint ?? '').trim().toLowerCase();
    if (v == 'azw3') return mobi;
    for (final f in values) {
      if (f.value == v) return f;
    }
    return null;
  }
}

/// A detection result: a [format] or a [rejection], never both.
class BookDetection {
  const BookDetection.format(BookFormat this.format) : rejection = null;
  const BookDetection.reject(BookFileRejection this.rejection) : format = null;
  final BookFormat? format;
  final BookFileRejection? rejection;

  bool get isBook => format != null;

  /// `epub` or `reject:html`, as the fixtures write it.
  String get name => format?.value ?? 'reject:${rejection!.name}';
}

abstract final class BookFileDetector {
  static const headLength = 65536;
  static const pdfWindow = 1024;
  static const textWindow = 4096;
  static const imageExtensions = ['.jpg', '.jpeg', '.png', '.webp', '.gif', '.avif'];

  /// The format of the file at [path], or why it is not a book. A file that cannot be read is `unknown`.
  static BookDetection detectFile(String path) {
    final Uint8List head;
    try {
      final handle = File(path).openSync();
      try {
        head = handle.readSync(headLength);
      } finally {
        handle.closeSync();
      }
    } catch (_) {
      return const BookDetection.reject(BookFileRejection.unknown);
    }
    return _detect(head, () {
      try {
        return BookZip(File(path).readAsBytesSync());
      } catch (_) {
        return null;
      }
    });
  }

  /// The format of in-memory [data].
  static BookDetection detect(Uint8List data) {
    final head = data.length > headLength ? Uint8List.sublistView(data, 0, headLength) : data;
    return _detect(head, () {
      try {
        return BookZip(data);
      } catch (_) {
        return null;
      }
    });
  }

  static BookDetection _detect(Uint8List bytes, BookZip? Function() zip) {
    if (_isHtml(bytes)) return const BookDetection.reject(BookFileRejection.html);
    if (_contains('%PDF-'.codeUnits, bytes, pdfWindow)) return const BookDetection.format(BookFormat.pdf);
    if (_starts('BOOKMOBI'.codeUnits, bytes, 60)) return const BookDetection.format(BookFormat.mobi);
    if (_starts('TPZ0'.codeUnits, bytes, 0) || _starts('TPZ3'.codeUnits, bytes, 0)) {
      return const BookDetection.format(BookFormat.azw);
    }
    if (_starts('AT&TFORM'.codeUnits, bytes, 0)) return const BookDetection.format(BookFormat.djvu);
    if (_starts('{\\rtf'.codeUnits, bytes, 0)) return const BookDetection.format(BookFormat.rtf);
    if (_starts(const [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07], bytes, 0)) return const BookDetection.format(BookFormat.cbr);
    if (_starts(const [0x50, 0x4B, 0x03, 0x04], bytes, 0)) return _detectZip(zip());
    if (_contains('<FictionBook'.codeUnits, bytes, textWindow)) return const BookDetection.format(BookFormat.fb2);
    return _isText(bytes) ? const BookDetection.format(BookFormat.txt) : const BookDetection.reject(BookFileRejection.unknown);
  }

  static BookDetection _detectZip(BookZip? archive) {
    if (archive == null) return const BookDetection.reject(BookFileRejection.archive);
    final mimetype = archive.contents('mimetype', limit: 256);
    if (mimetype != null && String.fromCharCodes(_trimmed(mimetype)) == 'application/epub+zip') {
      return const BookDetection.format(BookFormat.epub);
    }
    final names = archive.names.toList();
    if (names.any((n) => n.toLowerCase().endsWith('.fb2'))) return const BookDetection.format(BookFormat.fb2Zip);
    if (names.contains('word/document.xml')) return const BookDetection.format(BookFormat.docx);
    final files = names.where((n) => !n.endsWith('/')).toList();
    final images = files.where((n) {
      final lower = n.toLowerCase();
      return imageExtensions.any(lower.endsWith);
    }).length;
    if (files.isNotEmpty && images * 2 >= files.length) return const BookDetection.format(BookFormat.cbz);
    return const BookDetection.reject(BookFileRejection.archive);
  }

  static bool _isHtml(Uint8List bytes) {
    var index = bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF ? 3 : 0;
    while (index < bytes.length && const [0x20, 0x09, 0x0A, 0x0D, 0x0C].contains(bytes[index])) {
      index++;
    }
    final end = index + 16 > bytes.length ? bytes.length : index + 16;
    final lower = String.fromCharCodes([
      for (var i = index; i < end; i++) bytes[i] >= 0x41 && bytes[i] <= 0x5A ? bytes[i] + 32 : bytes[i],
    ]);
    return const ['<!doctype html', '<html', '<head', '<body'].any(lower.startsWith);
  }

  static bool _isText(Uint8List bytes) {
    final head = bytes.length > textWindow ? Uint8List.sublistView(bytes, 0, textWindow) : bytes;
    if (head.isEmpty || head.contains(0)) return false;
    if (_validUtf8(head)) return true;
    // A character cut by the window still counts: an unfinished multi-byte sequence at the very end.
    for (var cut = 1; cut <= 3; cut++) {
      if (head.length > cut && _incompleteTail(head, cut) && _validUtf8(Uint8List.sublistView(head, 0, head.length - cut))) {
        return true;
      }
    }
    return false;
  }

  static bool _incompleteTail(Uint8List head, int cut) {
    final lead = head[head.length - cut];
    final needed = lead >= 0xF0 ? 4 : (lead >= 0xE0 ? 3 : (lead >= 0xC0 ? 2 : 0));
    if (needed <= cut) return false;
    for (var i = head.length - cut + 1; i < head.length; i++) {
      if (head[i] & 0xC0 != 0x80) return false;
    }
    return true;
  }

  static bool _validUtf8(Uint8List bytes) {
    try {
      // `utf8.decode` rejects malformed input when allowMalformed is false.
      const Utf8Decoder(allowMalformed: false).convert(bytes);
      return true;
    } catch (_) {
      return false;
    }
  }

  static bool _starts(List<int> signature, Uint8List bytes, int offset) {
    if (bytes.length < offset + signature.length) return false;
    for (var i = 0; i < signature.length; i++) {
      if (bytes[offset + i] != signature[i]) return false;
    }
    return true;
  }

  static bool _contains(List<int> signature, Uint8List bytes, int limit) {
    final n = bytes.length < limit ? bytes.length : limit;
    if (n < signature.length) return false;
    for (var s = 0; s <= n - signature.length; s++) {
      if (bytes[s] != signature[0]) continue;
      var ok = true;
      for (var i = 1; i < signature.length; i++) {
        if (bytes[s + i] != signature[i]) {
          ok = false;
          break;
        }
      }
      if (ok) return true;
    }
    return false;
  }

  static List<int> _trimmed(Uint8List data) {
    const white = {0x20, 0x09, 0x0A, 0x0D, 0x0B, 0x0C};
    var start = 0;
    var end = data.length;
    while (end > start && white.contains(data[end - 1])) {
      end--;
    }
    while (start < end && white.contains(data[start])) {
      start++;
    }
    return data.sublist(start, end);
  }
}
