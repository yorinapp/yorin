/// What a novel's title page offers, from the entry's own fields only: never the source's name and never the user's
/// kind tag (web, light, book). Rules and cases: `contracts/fixtures/novels/page/page-states.json`.
///
/// A book entry is a downloaded or imported whole book: its url is `sha256:<hex>` and it has a stored `fileFormat`
/// (the one detected from the file's bytes, never the plugin's hint). Everything else is a plugin/web novel.
library;

class NovelPageInput {
  const NovelPageInput({
    required this.url,
    this.fileFormat,
    required this.hasBookFiles,
    required this.chapterCount,
    required this.fileMissing,
  });

  final String url;

  /// The stored format of a downloaded book (`epub`, `pdf`, `mobi`, `fb2.zip`, ...); null for a web novel.
  final String? fileFormat;
  final bool hasBookFiles;
  final int chapterCount;
  final bool fileMissing;
}

enum NovelEntryKind { web, book }

enum NovelPrimary { readChapters, openEpub, openPdf, openExternal, bookFiles, importAgain, none }

enum NovelReaderKind { chapters, epub, pdf, external, none }

/// `toc`: an EPUB's table of contents; `chapters`: a web novel's chapter list; `outline`: a PDF's outline when it has
/// one, else nothing; `none`: no Contents section.
enum NovelContentsKind { toc, chapters, outline, none }

class NovelPageState {
  const NovelPageState({
    required this.entry,
    required this.primary,
    required this.reader,
    required this.chapterList,
    required this.contents,
    required this.updates,
    required this.bookFilesAction,
    this.badge,
  });

  final NovelEntryKind entry;
  final NovelPrimary primary;
  final NovelReaderKind reader;

  /// The Contents section with its search is shown.
  final bool chapterList;
  final NovelContentsKind contents;

  /// Refresh, check for new chapters and update notices are shown.
  final bool updates;

  /// The "Book files" action is shown.
  final bool bookFilesAction;

  /// The format badge text (upper case), null for none.
  final String? badge;

  bool get isBook => entry == NovelEntryKind.book;

  static const hashPrefix = 'sha256:';

  /// A file downloaded from a plugin novel is stored as `<novel path>#file:<file url>`.
  static const downloadedMarker = '#file:';

  /// The one function every title page, library cell and reader label asks.
  factory NovelPageState.of(NovelPageInput input) {
    final format = input.fileFormat?.toLowerCase();
    if (input.url.startsWith(hashPrefix) && format != null && format.isNotEmpty) {
      return _book(format, input.fileMissing, input.chapterCount);
    }
    final hasChapters = input.chapterCount > 0;
    final filesOnly = !hasChapters && input.hasBookFiles;
    return NovelPageState(
      entry: NovelEntryKind.web,
      primary: hasChapters ? NovelPrimary.readChapters : (filesOnly ? NovelPrimary.bookFiles : NovelPrimary.none),
      reader: filesOnly ? NovelReaderKind.none : NovelReaderKind.chapters,
      chapterList: !filesOnly,
      contents: filesOnly ? NovelContentsKind.none : NovelContentsKind.chapters,
      updates: true,
      bookFilesAction: input.hasBookFiles,
    );
  }

  static NovelPageState _book(String format, bool missing, int chapterCount) {
    final NovelPrimary primary;
    final NovelReaderKind reader;
    if (missing) {
      (primary, reader) = (NovelPrimary.importAgain, NovelReaderKind.none);
    } else if (format == 'epub') {
      (primary, reader) = (NovelPrimary.openEpub, NovelReaderKind.epub);
    } else if (format == 'pdf') {
      (primary, reader) = (NovelPrimary.openPdf, NovelReaderKind.pdf);
    } else {
      (primary, reader) = (NovelPrimary.openExternal, NovelReaderKind.external);
    }
    final NovelContentsKind contents;
    if (missing) {
      contents = NovelContentsKind.none;
    } else if (format == 'epub') {
      contents = chapterCount > 0 ? NovelContentsKind.toc : NovelContentsKind.none;
    } else if (format == 'pdf') {
      contents = NovelContentsKind.outline;
    } else {
      contents = NovelContentsKind.none;
    }
    return NovelPageState(
      entry: NovelEntryKind.book,
      primary: primary,
      reader: reader,
      chapterList: contents == NovelContentsKind.toc,
      contents: contents,
      updates: false,
      bookFilesAction: false,
      badge: format.toUpperCase(),
    );
  }

  /// The url [NovelPageInput] is given for an entry: `sha256:<hex>` for any entry that holds a file or the hash of one
  /// (a Project Gutenberg or OPDS book keeps its catalog id as its url, e.g. `2701`), else the entry's own url
  /// (Android `NovelPageState.of(novel)`: `bookSha`).
  static String entryUrl({required String url, String? filePath, String? fileSha256}) {
    var sha = fileSha256;
    if (sha == null && filePath != null) {
      final name = filePath.split('/').where((p) => p.isNotEmpty).lastOrNull ?? '';
      final dot = name.indexOf('.');
      final stem = dot < 0 ? name : name.substring(0, dot);
      if (stem.isNotEmpty) sha = stem;
    }
    return sha == null ? url : '$hashPrefix$sha';
  }

  /// The stored format of an entry's file, from the fields the database keeps (it has no format column): the
  /// extension of [filePath] (everything after the first dot of the file name, so `fb2.zip` stays whole); a
  /// restored `sha256:` entry has no path, so its single `.pdf` chapter says PDF, else EPUB. Null for a web novel.
  static String? storedFormat({String? filePath, required String url, String? fileSha256, String? firstChapterUrl}) {
    if (filePath != null) {
      final parts = filePath.split('/').where((p) => p.isNotEmpty);
      final name = parts.isEmpty ? filePath : parts.last;
      final dot = name.indexOf('.');
      if (dot >= 0) {
        final ext = name.substring(dot + 1).toLowerCase();
        if (ext.isNotEmpty) return ext;
      }
      return 'epub';
    }
    if (!(url.startsWith(hashPrefix) || fileSha256 != null || url.contains(downloadedMarker))) return null;
    return (firstChapterUrl ?? '').toLowerCase().endsWith('.pdf') ? 'pdf' : 'epub';
  }
}
