/// The Books side of the Novels pages, implemented: imported files, book servers, Project Gutenberg, the plugin's book
/// files sheet, "open in another app" and Hardcover/AniList/MAL tracking (iOS `NovelFiles`, `NovelBookSources`,
/// `NovelImporter`, `NovelTrackingSheet`). The app overrides [novelPlatformProvider] with [booksNovelPlatformProvider]
/// and registers the rest of [booksWiring] (see the report's wiring notes).
library;

import 'package:yorin/design/widgets/glass.dart' show GlassBackdrop;
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show MethodChannel, MissingPluginException, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/db/novel_records.dart';
import '../../../data/db/providers.dart';
import '../../../data/tracking/track_storage.dart';
import '../../../data/tracking/tracker_id.dart';
import '../../../data/tracking/tracking_manager.dart';
import '../../../domain/novels/novel_contents.dart';
import '../../../domain/novels/novel_ids.dart';
import '../../../domain/novels/pdf_reading.dart';
import '../../../design/theme.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../browse/browse_mode_content.dart';
import '../../tracking/tracking_sheet.dart';
import '../browse/novel_browse_tab.dart';
import '../novel_hooks.dart';
import '../novels_routes.dart';
import 'book_catalog_screen.dart';
import 'book_files.dart';
import 'book_files_sheet.dart';
import 'book_importer.dart';
import 'book_servers.dart';
import 'novel_tracker_importer.dart';
import '../../search/novel_search_page.dart';
import '../../../design/widgets/yorin_alert.dart';
import '../../../l10n/l10n.dart';

/// A file the user picked: its path (a copy the app can read).
class PickedBookFile {
  const PickedBookFile(this.path);
  final String path;
}

/// The Files picker for books (`.epub`, `.pdf`). Implement with the `file_picker` package (see the wiring).
abstract interface class BookFilePicker {
  Future<List<PickedBookFile>> pick();
}

/// Null hides "Import a book file" until the app provides a picker.
final bookFilePickerProvider = Provider<BookFilePicker?>((ref) => null);

/// Opens a stored file in another app. The default asks the system to view it; override for a share sheet.
abstract interface class BookExternalOpener {
  Future<bool> open(File file);
}

/// On iOS the system's "Open in…" menu of the apps that take the file, or the share sheet when none does (iOS
/// `OpenInAnotherApp`, channel `app.yorin/open_in` in the Runner); elsewhere the system's viewer for the file.
class SystemBookExternalOpener implements BookExternalOpener {
  const SystemBookExternalOpener();

  static const _channel = MethodChannel('app.yorin/open_in');

  @override
  Future<bool> open(File file) async {
    if (Platform.isIOS) {
      try {
        return await _channel.invokeMethod<bool>('open', file.path) ?? false;
      } on MissingPluginException {
        return false;
      } on PlatformException {
        return false;
      }
    }
    return launchUrl(Uri.file(file.path), mode: LaunchMode.externalApplication);
  }
}

final bookExternalOpenerProvider = Provider<BookExternalOpener>((ref) => const SystemBookExternalOpener());

/// The outline of a PDF (iOS `NovelFiles` outline). Null falls back to an empty outline.
typedef PdfOutlineReader = Future<List<PdfOutlineEntry>> Function(File file);
final bookPdfOutlineProvider = Provider<PdfOutlineReader?>((ref) => null);

class BooksNovelPlatform extends DefaultNovelPlatform {
  BooksNovelPlatform(this._ref);
  final Ref _ref;

  NovelFiles? get _files => _ref.read(novelFilesProvider).value;

  Future<NovelFiles> _filesReady() => _ref.read(novelFilesProvider.future);

  @override
  bool isBookSource(int sourceId) =>
      sourceId == NovelIds.localSourceId ||
      sourceId == NovelIds.gutenbergSourceId ||
      _ref.read(bookServerStoreProvider.notifier).server(sourceId) != null;

  @override
  String? bookSourceName(int sourceId) => _ref.read(bookServerStoreProvider.notifier).server(sourceId)?.name;

  @override
  Future<ImageProvider?> localCover(String sha256) async {
    final NovelFiles files = await _filesReady();
    final file = files.coverFile(sha256);
    return await file.exists() ? FileImage(file) : null;
  }

  @override
  Future<bool> fileMissing(NovelRecord novel) async {
    final format = fileFormat(novel);
    if (format == null) return false;
    final NovelFiles files = await _filesReady();
    return files.bookFile(novel) == null;
  }

  @override
  Future<List<PdfOutlineEntry>> pdfOutline(NovelRecord novel) async {
    final reader = _ref.read(bookPdfOutlineProvider);
    final file = _files?.bookFile(novel);
    if (reader == null || file == null) return const [];
    try {
      return await reader(file);
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<NovelContentsNode>?> bookContents(NovelRecord novel, List<NovelChapterRecord> chapters) async => null;

  @override
  bool get canOpenExternal => true;

  @override
  Future<void> openExternal(BuildContext context, NovelRecord novel) async {
    final file = _files?.bookFile(novel);
    if (file == null) return;
    final ok = await _ref.read(bookExternalOpenerProvider).open(file);
    if (!ok && context.mounted) {
      await showCupertinoDialog<void>(
        context: context,
        builder: (dialog) => YorinAlertDialog(
          title: Text(dialog.l10n.novelsBooksNoAppTitle),
          content: Text(dialog.l10n.novelsBooksNoAppMessage),
          actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(dialog.l10n.commonOk))],
        ),
      );
    }
  }

  @override
  bool get canImport => _ref.read(bookFilePickerProvider) != null;

  @override
  Future<int?> importBooks(BuildContext context) async {
    final picker = _ref.read(bookFilePickerProvider);
    if (picker == null) return null;
    final picked = await picker.pick();
    if (picked.isEmpty) return null;
    // iOS `NovelImporter.run`: an "Importing…" card over the page while the files copy in.
    final overlay = context.mounted ? Overlay.maybeOf(context, rootOverlay: true) : null;
    final progress = OverlayEntry(builder: (_) => const BookImportingCard());
    overlay?.insert(progress);
    int? last;
    final failures = <String>[];
    try {
      final importer = await _ref.read(novelImporterProvider.future);
      for (final file in picked) {
        try {
          last = (await importer.importBook(File(file.path))).novelId;
        } catch (e) {
          failures.add('${file.path.split(Platform.pathSeparator).last}: $e');
        }
      }
    } finally {
      if (overlay != null) progress.remove();
    }
    if (failures.isNotEmpty && context.mounted) {
      await showCupertinoDialog<void>(
        context: context,
        builder: (dialog) => YorinAlertDialog(
          title: Text(dialog.l10n.novelsBooksImportFailed),
          content: Text(failures.join('\n')),
          actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(dialog.l10n.commonOk))],
        ),
      );
    }
    // iOS opens the book only when one file was picked or none failed.
    return importedToOpen(last, picked: picked.length, failed: failures.length);
  }

  /// iOS `NovelLibraryView` "Import from trackers": `NovelTrackerImportSheet`.
  @override
  bool get canImportFromTrackers => true;
  @override
  Future<void> importFromTrackers(BuildContext context) => showNovelTrackerImportSheet(context);

  @override
  bool get canOpenBookFiles => true;

  @override
  Future<NovelBookFilesResult?> openBookFiles(BuildContext context, NovelRecord novel, {required bool readWhenDone}) =>
      showNovelBookFilesSheet(context, novel, readWhenDone: readWhenDone);

  @override
  bool get canTrack => true;

  @override
  Future<void> openTracking(BuildContext context, NovelRecord novel) async {
    final id = novel.id;
    if (id == null) return;
    await showTrackingSheet(
      context,
      ownerId: id,
      title: novel.title,
      kind: TrackKind.novel,
      bookFirst: novel.kind == NovelKind.book,
    );
  }

  /// An author tap and "Search elsewhere" open the novel search (iOS `NovelSearchView(initialQuery:)`).
  @override
  bool get canSearch => true;
  @override
  Future<void> openSearch(BuildContext context, String query) => NovelSearchPage.open(context, query);

  @override
  Future<List<String>> trackerNames(int novelId) async {
    final manager = _ref.read(trackingManagerProvider.notifier);
    return [
      for (final t in manager.storage(TrackKind.novel).tracksOf(novelId))
        ?TrackerId.fromId(t.syncId)?.title,
    ];
  }

  @override
  Future<void> chaptersRead(int novelId, List<double> numbers) async {
    if (numbers.isEmpty) return;
    final highest = numbers.reduce((a, b) => a > b ? a : b);
    final total = _ref.read(novelRepositoryProvider).chaptersOf(novelId).length;
    await _ref.read(trackingManagerProvider.notifier).novelChapterRead(novelId, highest, totalChapters: total);
  }
}

/// iOS `NovelImporter.run`: the book to open after an import, only when one file was picked or none failed.
int? importedToOpen(int? last, {required int picked, required int failed}) =>
    last != null && (picked == 1 || failed == 0) ? last : null;

/// iOS `ProgressView("Importing…")` on a material card, over the page while books import.
class BookImportingCard extends StatelessWidget {
  const BookImportingCard({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Center(
      child: Semantics(
        label: context.l10n.novelsBooksImporting,
        liveRegion: true,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: GlassBackdrop(
            solid: palette.background,
            filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
            child: Container(
              padding: const EdgeInsets.all(20),
              color: palette.card(dark: context.isDark).withValues(alpha: 0.8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CupertinoActivityIndicator(),
                  const SizedBox(height: 8),
                  Text(context.l10n.novelsBooksImporting, style: IosType.body.copyWith(color: palette.secondaryText, decoration: TextDecoration.none)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final booksNovelPlatformProvider = Provider<NovelPlatform>(BooksNovelPlatform.new);

/// Imports a book opened from outside (an [ImportBookLink]): copies it into the library and answers the id to open.
Future<ImportedBook> importOpenedBook(WidgetRef ref, String path) async {
  final importer = await ref.read(novelImporterProvider.future);
  final file = File(path);
  final imported = await importer.importBook(file);
  // A file shared with "Copy to" lands in an Inbox folder; the library has its own copy now.
  if (path.contains('/Inbox/')) {
    try {
      await file.delete();
    } catch (_) {}
  }
  return imported;
}

/// The routes the Books part builds (Project Gutenberg, a book server's catalog).
const booksRouteBuilders = _BooksRouteBuilders();

class _BooksRouteBuilders {
  const _BooksRouteBuilders();

  NovelRouteBuilders with_({
    Widget Function(BuildContext context, int novelId, int chapterId, NovelReaderArgs args)? reader,
  }) =>
      NovelRouteBuilders(
        reader: reader,
        gutenberg: (context) => const GutenbergScreen(),
        bookServer: (context, sourceId) => BookServerScreen(sourceId: sourceId),
      );
}

/// What Browse shows for Books (iOS `BrowseScreen` for `.novels`): `NovelBrowseView` as Discover, in Traditional and
/// in Modern, and the plugins list as Sources.
BrowseModeContent booksBrowseContent() => novelBrowseContent(
  openSource: (context, id) {
    final sourceId = int.tryParse(id);
    if (sourceId != null) pushNovelPage(context, NovelRoutes.source(sourceId));
  },
);
