/// Where a title's tracker entries live: `manga_sync` for manga, `novel_track` for novels. The tracker code works on
/// [TrackRecord] for both (a novel's id is in `mangaId`); this converts at the database edge.
library;

import '../db/novel_records.dart';
import '../db/records.dart';
import '../db/repositories/novel_repository.dart';
import '../db/repositories/track_repository.dart';

enum TrackKind { manga, novel }

abstract interface class TrackStorage {
  List<TrackRecord> tracksOf(int ownerId);
  TrackRecord save(TrackRecord track);
  void delete(int ownerId, int syncId);
}

class MangaTrackStorage implements TrackStorage {
  MangaTrackStorage(this.repository);
  final TrackRepository repository;

  @override
  List<TrackRecord> tracksOf(int ownerId) => repository.tracksOf(ownerId);

  @override
  TrackRecord save(TrackRecord track) => repository.save(track);

  @override
  void delete(int ownerId, int syncId) => repository.delete(ownerId, syncId);
}

class NovelTrackStorage implements TrackStorage {
  NovelTrackStorage(this.repository);
  final NovelRepository repository;

  static TrackRecord toTrack(NovelTrackRecord n) => TrackRecord(
        id: n.id,
        mangaId: n.novelId,
        syncId: n.trackerId,
        mediaId: n.remoteId,
        libraryId: n.libraryId,
        title: n.title,
        lastChapterRead: n.lastChapterRead,
        totalChapters: n.totalChapters,
        status: n.status,
        score: n.score,
        trackingUrl: n.remoteUrl,
        startDate: n.startDate,
        finishDate: n.finishDate,
        isPrivate: n.isPrivate,
      );

  static NovelTrackRecord fromTrack(TrackRecord t) => NovelTrackRecord(
        id: t.id,
        novelId: t.mangaId,
        trackerId: t.syncId,
        remoteId: t.mediaId,
        libraryId: t.libraryId,
        title: t.title,
        lastChapterRead: t.lastChapterRead,
        totalChapters: t.totalChapters,
        status: t.status,
        score: t.score,
        remoteUrl: t.trackingUrl,
        startDate: t.startDate,
        finishDate: t.finishDate,
        isPrivate: t.isPrivate,
      );

  @override
  List<TrackRecord> tracksOf(int ownerId) => [for (final n in repository.tracksOf(ownerId)) toTrack(n)];

  @override
  TrackRecord save(TrackRecord track) => toTrack(repository.saveTrack(fromTrack(track)));

  @override
  void delete(int ownerId, int syncId) => repository.deleteTrack(ownerId, syncId);
}
