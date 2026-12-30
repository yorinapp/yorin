/// Wires the tracking package into the pages that are built elsewhere: the details page's Tracking button, the
/// Library's tracked filter, and the reader's progress sync. The integrator adds [trackingProviderOverrides] to the
/// root `ProviderScope` (see the P9 report for the exact lines).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../data/tracking/track_storage.dart';
import '../../data/tracking/tracker_id.dart';
import '../../data/tracking/tracker_models.dart';
import '../../data/tracking/tracking_manager.dart';
import '../details/details_hooks.dart';
import '../library/library_hooks.dart';
import 'tracking_sheet.dart';
import 'tracking_widgets.dart' show TrackerLogo;

/// The overrides that connect the tracking package: [detailsTrackingProvider] (the Tracking button and the linked
/// trackers of a manga) and [libraryHasTrackingProvider] (the tracked filter).
List<Override> trackingProviderOverrides() => [
      detailsTrackingProvider.overrideWith(
        (ref) => DetailsTracking(
          open: (BuildContext context, MangaRecord manga) {
            final id = manga.id;
            if (id == null) return Future.value();
            return showTrackingSheet(context, ownerId: id, title: manga.title, sourceUrl: manga.url);
          },
          linkedTrackers: (mangaId) async => linkedMangaTrackers(ref.read(trackRepositoryProvider).tracksOf(mangaId)),
          chaptersMarkedRead: (chapters) => ref.read(trackingManagerProvider.notifier).chaptersMarkedRead(chapters),
          logo: (name, size) {
            for (final tracker in TrackerId.values) {
              if (tracker.title == name) return TrackerLogo(tracker: tracker, size: size);
            }
            return null;
          },
        ),
      ),
      libraryHasTrackingProvider.overrideWith((ref) => ref.watch(trackingManagerProvider.select((s) => s.anyMangaTracker))),
    ];

/// iOS `MangaDetailsModel.trackedBy`: the manga trackers holding one of [tracks], in tracker order (the bar shows the
/// first one's logo).
List<String> linkedMangaTrackers(List<TrackRecord> tracks) => [
      for (final tracker in TrackerId.mangaTrackers)
        if (tracks.any((t) => t.syncId == tracker.id)) tracker.title,
    ];

/// What the reader calls when a chapter is finished (iOS `chapterRead`): sends progress to the manga's trackers if
/// "Update progress after reading" is on, and answers the toast line ("Synced to AniList · ch 144"), or null when
/// nothing was sent.
Future<String?> trackChapterFinished(WidgetRef ref, {required int mangaId, required double chapterNumber}) async {
  final results = await ref.read(trackingManagerProvider.notifier).chapterRead(mangaId, chapterNumber);
  return TrackSyncResult.message(results);
}

/// What a novel reader calls when a chapter is finished (iOS `NovelTrackingManager`).
Future<String?> trackNovelChapterFinished(
  WidgetRef ref, {
  required int novelId,
  required double chapterNumber,
  int totalChapters = 0,
}) async {
  final results = await ref.read(trackingManagerProvider.notifier).novelChapterRead(novelId, chapterNumber, totalChapters: totalChapters);
  return TrackSyncResult.message(results);
}

/// The sheet for a novel (AniList, MyAnimeList, Hardcover); a book lists Hardcover first.
Future<void> showNovelTrackingSheet(BuildContext context, {required int novelId, required String title, bool isBook = false}) =>
    showTrackingSheet(context, ownerId: novelId, title: title, kind: TrackKind.novel, bookFirst: isBook);
