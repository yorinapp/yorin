/// What the Novels pages (library, browse, title page) need from the parts of the Books feature that are built
/// elsewhere: the reader and the files (imported books, book servers, Project Gutenberg), tracking and search. Each
/// has a working default, so the pages run on their own; the owning feature overrides [novelPlatformProvider].
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/novel_records.dart';
import '../../domain/novels/novel_contents.dart';
import '../../domain/novels/novel_ids.dart';
import '../../domain/novels/novel_page_state.dart';
import '../../domain/novels/pdf_reading.dart';

/// The Books side of the Novels pages (iOS `NovelFiles`, `NovelBookSources`, `NovelImporter`, `NovelBookFilesSheet`,
/// `NovelTrackingSheet`, `NovelSearchView`).
abstract interface class NovelPlatform {
  /// The file format of an entry that is a whole book on this device (`epub`, `pdf`, `mobi`), else null.
  String? fileFormat(NovelRecord novel, {String? firstChapterUrl});

  /// Whether [sourceId] is a source of whole books (imported files, Project Gutenberg, a book server).
  bool isBookSource(int sourceId);

  /// The name of a book source (a saved book server); null for a source it does not know.
  String? bookSourceName(int sourceId);

  /// The cover saved at import for a book with this file hash.
  Future<ImageProvider?> localCover(String sha256);

  /// A book whose file is gone from this device.
  Future<bool> fileMissing(NovelRecord novel);

  /// An EPUB's table of contents as a tree over its spine chapters; null falls back to the spine as a flat list.
  Future<List<NovelContentsNode>?> bookContents(NovelRecord novel, List<NovelChapterRecord> chapters);

  /// A PDF's outline.
  Future<List<PdfOutlineEntry>> pdfOutline(NovelRecord novel);

  /// "Open in another app" for a format Yorin cannot read.
  bool get canOpenExternal;
  Future<void> openExternal(BuildContext context, NovelRecord novel);

  /// The Files picker for books: copies each into the app and returns the id of the last one added, or null.
  bool get canImport;
  Future<int?> importBooks(BuildContext context);

  /// "Import from trackers".
  bool get canImportFromTrackers;
  Future<void> importFromTrackers(BuildContext context);

  /// The plugin's book files sheet ("Download book", "Download & read"). Returns the book to open, and whether it
  /// takes the page's place.
  bool get canOpenBookFiles;
  Future<NovelBookFilesResult?> openBookFiles(BuildContext context, NovelRecord novel, {required bool readWhenDone});

  /// The tracking sheet of a novel, and the names of the trackers it is on.
  bool get canTrack;
  Future<void> openTracking(BuildContext context, NovelRecord novel);
  Future<List<String>> trackerNames(int novelId);

  /// Reports chapters read to the trackers.
  Future<void> chaptersRead(int novelId, List<double> numbers);

  /// "Search elsewhere" and a tapped author: the Novels search for [query].
  bool get canSearch;
  Future<void> openSearch(BuildContext context, String query);
}

class DefaultNovelPlatform implements NovelPlatform {
  const DefaultNovelPlatform();

  @override
  String? fileFormat(NovelRecord novel, {String? firstChapterUrl}) => NovelPageState.storedFormat(
        filePath: novel.filePath,
        url: novel.url,
        fileSha256: novel.fileSha256,
        firstChapterUrl: firstChapterUrl,
      );

  @override
  bool isBookSource(int sourceId) => sourceId == NovelIds.localSourceId || sourceId == NovelIds.gutenbergSourceId;

  @override
  String? bookSourceName(int sourceId) => null;

  @override
  Future<ImageProvider?> localCover(String sha256) async => null;

  @override
  Future<bool> fileMissing(NovelRecord novel) async => false;

  @override
  Future<List<NovelContentsNode>?> bookContents(NovelRecord novel, List<NovelChapterRecord> chapters) async => null;

  @override
  Future<List<PdfOutlineEntry>> pdfOutline(NovelRecord novel) async => const [];

  @override
  bool get canOpenExternal => false;
  @override
  Future<void> openExternal(BuildContext context, NovelRecord novel) async {}

  @override
  bool get canImport => false;
  @override
  Future<int?> importBooks(BuildContext context) async => null;

  @override
  bool get canImportFromTrackers => false;
  @override
  Future<void> importFromTrackers(BuildContext context) async {}

  @override
  bool get canOpenBookFiles => false;
  @override
  Future<NovelBookFilesResult?> openBookFiles(BuildContext context, NovelRecord novel, {required bool readWhenDone}) async =>
      null;

  @override
  bool get canTrack => false;
  @override
  Future<void> openTracking(BuildContext context, NovelRecord novel) async {}
  @override
  Future<List<String>> trackerNames(int novelId) async => const [];

  @override
  Future<void> chaptersRead(int novelId, List<double> numbers) async {}

  @override
  bool get canSearch => false;
  @override
  Future<void> openSearch(BuildContext context, String query) async {}
}

final novelPlatformProvider = Provider<NovelPlatform>((ref) => const DefaultNovelPlatform());

/// More sections for the Books Browse list, above Sources (Project Gutenberg and the book servers, built with the
/// Books feature). Each builder returns a sliver.
typedef NovelBrowseSection = Widget Function(BuildContext context, WidgetRef ref);

final novelBrowseSectionsProvider = Provider<List<NovelBrowseSection>>((ref) => const []);

/// Removes the cookies a site (and its subdomains) set in the browser and the sources' jar (iOS
/// `NovelSourceState.clearCookies`). Null hides "Clear cookies for this site".
final novelClearCookiesProvider = Provider<Future<void> Function(String site)?>((ref) => null);

/// "Load through browser" per host (iOS `NovelBrowserHosts`): the hosts a plugin's requests may go through a hidden
/// web view for. Null hides the switches.
abstract interface class NovelBrowserHostsGateway {
  /// The hosts the switch is offered for: those the plugin requested and its site.
  List<String> hostsFor({required String pluginId, required String site});
  bool isOn(String host);
  void setOn(String host, {required bool on});
}

final novelBrowserHostsProvider = Provider<NovelBrowserHostsGateway?>((ref) => null);

/// What the Book files sheet leaves the title page to do (iOS `NovelBookFilesSheet`'s `onReplaced` and `navigate`):
/// open [novelId], in the page's place when the book took a files-only entry's place ([replace]), else on top.
class NovelBookFilesResult {
  const NovelBookFilesResult(this.novelId, {required this.replace});
  final int novelId;
  final bool replace;
}
