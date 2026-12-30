/// What the details page needs from packages that are built elsewhere, as interfaces with a working default:
/// chapter downloads (the downloads package), the web view, sharing, picking a cover, and the tracking sheet. Each
/// default hides what it cannot do, so the page never shows a button that does nothing.
library;


import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/records.dart';

enum DownloadState { none, queued, downloading, failed, downloaded }

class ChapterDownloadStatus {
  const ChapterDownloadStatus(this.state, {this.progress = 0});
  final DownloadState state;

  /// 0..1 while [DownloadState.downloading].
  final double progress;

  static const none = ChapterDownloadStatus(DownloadState.none);
}

/// The downloads package's side (P8): which chapters of a manga are downloaded or in the queue, and the actions.
abstract interface class DownloadsGateway {
  /// False when no downloads package is wired; the page then shows no download buttons.
  bool get available;

  /// Chapter id to status, again whenever one changes.
  Stream<Map<int, ChapterDownloadStatus>> watch(int mangaId);

  void enqueue(List<ChapterRecord> chapters, MangaRecord manga, {required String sourceName});
  void delete(List<ChapterRecord> chapters, MangaRecord manga, {required String sourceName});
  void cancel(ChapterRecord chapter);

  /// The page count of a chapter downloaded as a folder (iOS `localPages(...).count`, which reads folders only), or
  /// null; the chapter rows' time estimates use it.
  Future<int?> downloadedPageCount(ChapterRecord chapter, MangaRecord manga);
}

class NoDownloads implements DownloadsGateway {
  const NoDownloads();
  @override
  bool get available => false;
  @override
  Stream<Map<int, ChapterDownloadStatus>> watch(int mangaId) => const Stream.empty();
  @override
  void enqueue(List<ChapterRecord> chapters, MangaRecord manga, {required String sourceName}) {}
  @override
  void delete(List<ChapterRecord> chapters, MangaRecord manga, {required String sourceName}) {}
  @override
  void cancel(ChapterRecord chapter) {}
  @override
  Future<int?> downloadedPageCount(ChapterRecord chapter, MangaRecord manga) async => null;
}

final downloadsGatewayProvider = Provider<DownloadsGateway>((ref) => const NoDownloads());

final chapterDownloadsProvider = StreamProvider.autoDispose.family<Map<int, ChapterDownloadStatus>, int>(
  (ref, mangaId) => ref.watch(downloadsGatewayProvider).watch(mangaId),
);

/// Links out of the page and the device's pickers.
abstract interface class DetailsPlatform {
  /// Whether a web view route exists (F1's `WebView/`).
  bool get canOpenWebView;
  Future<void> openWebView(BuildContext context, Uri url, {String? title});

  /// Shares text with the system share sheet; false when this build cannot (the caller copies instead).
  Future<bool> share(BuildContext context, {required String text, String? subject});

  /// Whether a gallery picker exists for a custom cover.
  bool get canPickCover;

  /// A picture for a custom cover from Photos, or with [fromFiles] from Files; null when cancelled.
  Future<Uint8List?> pickCover({bool fromFiles = false});
}

class DefaultDetailsPlatform implements DetailsPlatform {
  const DefaultDetailsPlatform();
  @override
  bool get canOpenWebView => false;
  @override
  Future<void> openWebView(BuildContext context, Uri url, {String? title}) async {}
  @override
  Future<bool> share(BuildContext context, {required String text, String? subject}) async {
    await Clipboard.setData(ClipboardData(text: text));
    return false;
  }

  @override
  bool get canPickCover => false;
  @override
  Future<Uint8List?> pickCover({bool fromFiles = false}) async => null;
}

final detailsPlatformProvider = Provider<DetailsPlatform>((ref) => const DefaultDetailsPlatform());

/// The tracking package's entry (P9): opens its sheet for a manga, and says which trackers the manga is linked to.
/// Null while that package is not wired; the header then has no Tracking button.
class DetailsTracking {
  const DetailsTracking({required this.open, this.linkedTrackers, this.chaptersMarkedRead, this.logo});

  final Future<void> Function(BuildContext context, MangaRecord manga) open;
  final Future<List<String>> Function(int mangaId)? linkedTrackers;

  /// Chapters marked read by hand on the page (iOS `tracking.chaptersMarkedRead`): sends the highest one to the
  /// manga's trackers when "Update progress after marking as read" is on.
  final void Function(List<ChapterRecord> chapters)? chaptersMarkedRead;

  /// A linked tracker's logo (by the name [linkedTrackers] gives), for the Tracking button (iOS `TrackerLogo`).
  final Widget? Function(String tracker, double size)? logo;
}

final detailsTrackingProvider = Provider<DetailsTracking?>((ref) => null);

/// Chapters marked read by hand on the page ("Remove after marking as read"; the downloads feature overrides it).
final detailsMarkedReadProvider = Provider<void Function(List<ChapterRecord> chapters, MangaRecord manga)?>((ref) => null);
