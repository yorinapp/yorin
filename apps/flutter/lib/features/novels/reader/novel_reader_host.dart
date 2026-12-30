/// What the reader needs from the device and from the Books part, behind one interface so each plugin or sibling
/// feature wires in without touching the reader (the report's wiring names the packages): the EPUB and PDF files of
/// imported books, an imported font, the battery level for the status bar and opening a link in the browser.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/db/novel_records.dart';
import '../../../domain/novels/epub.dart';
import '../../../domain/novels/pdf_reading.dart';

/// A font file the reader imported (TTF, OTF, WOFF, WOFF2): one at a time; its family name travels in the backup as
/// `novels.customFontName`, the file does not.
class NovelCustomFont {
  const NovelCustomFont({required this.family, required this.dataUrl});
  final String family;

  /// `data:font/ttf;base64,...` of the file.
  final String dataUrl;
}

/// iOS `NovelCustomFont`: the files the reader imports and the family name it gives them.
abstract final class NovelFontNames {
  /// The extensions the importer accepts (TTF, OTF, WOFF, WOFF2).
  static const extensions = ['ttf', 'otf', 'woff', 'woff2'];

  /// The family for a picked file's name without its extension: quotes, backslashes, semicolons, braces and angle
  /// brackets removed (it goes into the reader's CSS), trimmed, "Custom font" when nothing is left, at most 100
  /// characters.
  static String family(String stem) {
    final cleaned = stem.replaceAll(RegExp(r'''["'\\;{}<>]'''), '').trim();
    final name = cleaned.isEmpty ? 'Custom font' : cleaned;
    final chars = name.characters;
    return chars.length > 100 ? chars.take(100).toString() : name;
  }

  /// The MIME type of the data URL for an extension.
  static String mime(String extension) => switch (extension.toLowerCase()) {
        'otf' => 'font/otf',
        'woff' => 'font/woff',
        'woff2' => 'font/woff2',
        _ => 'font/ttf',
      };
}

abstract interface class NovelReaderHost {
  /// The EPUB of a book entry on this device; null when its file is gone or it is not an EPUB.
  Future<EpubBook?> epub(NovelRecord novel);

  /// The PDF of a book entry, opened with the PDF engine of the build; null when there is no file or no engine.
  Future<PdfDocumentSource?> pdf(NovelRecord novel);

  /// The imported font, when there is one.
  Future<NovelCustomFont?> customFont();

  /// Asks for a font file (the Files picker) and keeps it; null when cancelled or not offered.
  bool get canImportFont;
  Future<NovelCustomFont?> importFont(BuildContext context);
  Future<void> removeFont();

  /// The battery level 0..1 for the status bar, null when unknown.
  Future<double?> batteryLevel();

  /// Whether the device is charging or full, for the status line's battery glyph (iOS `NovelBatteryLabel`).
  Future<bool> batteryCharging();

  /// Opens a web, mail or other link outside the app.
  Future<void> openLink(Uri url);
}

class DefaultNovelReaderHost implements NovelReaderHost {
  const DefaultNovelReaderHost();

  @override
  Future<EpubBook?> epub(NovelRecord novel) async => null;

  @override
  Future<PdfDocumentSource?> pdf(NovelRecord novel) async => null;

  @override
  Future<NovelCustomFont?> customFont() async => null;

  @override
  bool get canImportFont => false;

  @override
  Future<NovelCustomFont?> importFont(BuildContext context) async => null;

  @override
  Future<void> removeFont() async {}

  @override
  Future<double?> batteryLevel() async => null;

  @override
  Future<bool> batteryCharging() async => false;

  @override
  Future<void> openLink(Uri url) async {
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }
}

final novelReaderHostProvider = Provider<NovelReaderHost>((ref) => const DefaultNovelReaderHost());
