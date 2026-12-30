/// What the reader asks of features built elsewhere (downloads, tracking, reading habits, Friends). Each is optional;
/// the app overrides [readerHooksProvider] with the real ones.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/records.dart';
import '../../domain/manga.dart';

class ReaderHooks {
  const ReaderHooks({
    this.localPages,
    this.isDownloaded,
    this.chapterOpened,
    this.lastPageReached,
    this.chapterFinished,
    this.queueOffer,
    this.wrap,
  });

  /// The pages of a downloaded chapter (`file:` URIs), read before the source is asked; null when not on disk.
  final Future<List<ReaderPage>?> Function(ChapterRecord chapter, MangaRecord manga)? localPages;

  /// Whether a chapter is on disk (the chapter transition's "Downloaded").
  final Future<bool> Function(ChapterRecord chapter, MangaRecord manga)? isDownloaded;

  /// A page of the chapter is showing (iOS `DownloadAhead.pageShown`, on every page).
  final void Function(ChapterRecord chapter, MangaRecord manga)? chapterOpened;

  /// The last page of a chapter showed (iOS `ReaderModel.saveProgress` at the last page, every time): sync is told,
  /// delete after reading runs, and with [track] the trackers are updated (the reader asks once per chapter while it
  /// is open, again after a failure). Returns the trackers' outcome.
  final Future<ReaderTrackOutcome> Function(
    WidgetRef ref, {
    required int mangaId,
    required SourceChapter chapter,
    required bool track,
  })? lastPageReached;

  /// A chapter became read for the first time (iOS `writeProgress` when `setProgress` finished it): the reading goal
  /// and the Reading plan. [wantsToast] is false while the reader already shows a line (the trackers'). Returns the
  /// toast line, if any, and the Reading plan's nudge card (iOS `PlanNudgeCard`).
  final Future<ReaderFinish> Function(
    WidgetRef ref, {
    required int mangaId,
    required SourceChapter chapter,
    required bool wantsToast,
  })? chapterFinished;

  /// The binge queue's next series, offered on the newest chapter's transition (iOS `QueueNextOffer`).
  final Widget Function(BuildContext context, MangaRecord manga)? queueOffer;

  /// Wraps the reader page (the reading lock); [chapter] changes when another chapter opens.
  final Widget Function(BuildContext context, Widget reader, {required Object? chapter, required VoidCallback close})? wrap;
}

/// The trackers' answer for a chapter read to its end (iOS `TrackSyncResult.message` and the failures' haptic).
class ReaderTrackOutcome {
  const ReaderTrackOutcome({this.message, this.trackers = 0, this.failures = 0});

  /// The toast line, or null with nothing to say.
  final String? message;

  /// Trackers asked, and how many of them failed.
  final int trackers;
  final int failures;
}

/// What finishing a chapter leads to in the reader.
class ReaderFinish {
  const ReaderFinish({this.toast, this.nudge});
  final String? toast;

  /// The Reading plan's "that's N of this series today" card over the bottom of the reader: [dismiss] hides it,
  /// [closeReader] closes the reader (before its next-in-plan opens another).
  final Widget Function(BuildContext context, VoidCallback dismiss, VoidCallback closeReader)? nudge;
}

final readerHooksProvider = Provider<ReaderHooks>((ref) => const ReaderHooks());
