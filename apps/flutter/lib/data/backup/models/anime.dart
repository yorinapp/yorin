// Aniyomi's anime messages (top-level 501), with our 77xx additions, as iOS reads and writes them
// (`BackupAnimeModels.swift`, docs/media-backup-format.md "BackupAnime"). Fields Aniyomi declares
// without a default are always written: kotlinx refuses a message that lacks them.
import 'dart:typed_data';

import '../value.dart';
import '../wire.dart';
import 'manga.dart';
import 'media_refs.dart';
import 'track_fields.dart';

/// `BackupAnime`. Movies are one entry with one episode.
class BackupAnime with BackupValue {
  BackupAnime({
    required this.source,
    required this.url,
    this.title = '',
    this.artist,
    this.author,
    this.description,
    this.genre = const [],
    this.status = 0,
    this.thumbnailUrl,
    this.dateAdded = 0,
    this.episodes = const [],
    this.categories = const [],
    this.tracking = const [],
    this.favorite = true,
    this.episodeFlags = 0,
    this.viewerFlags = 0,
    this.history = const [],
    this.updateStrategy = 0,
    this.lastModifiedAt = 0,
    this.favoriteModifiedAt,
    this.version = 0,
    this.backgroundUrl,
    this.parentId,
    this.id,
    this.seasonFlags = 0,
    this.seasonNumber = -1,
    this.seasonSourceOrder = 0,
    this.fetchType = 0,
    this.kind = 0,
    this.externalIds = const [],
    this.year,
    this.stremioRef,
    this.pinnedAt = 0,
  });

  final int source;
  final String url;
  final String title;

  /// Aniyomi's; we keep none for media, so they only pass through a re-encode.
  final String? artist;
  final String? author;
  final String? description;
  final List<String> genre;
  final int status;
  final String? thumbnailUrl;
  final int dateAdded;
  final List<BackupEpisode> episodes;

  /// Category `order` values, as for manga.
  final List<int> categories;
  final List<BackupAnimeTracking> tracking;
  final bool favorite;
  final int episodeFlags;
  final int viewerFlags;
  final List<BackupHistory> history;
  final int updateStrategy;
  final int lastModifiedAt;
  final int? favoriteModifiedAt;
  final int version;
  final String? backgroundUrl;

  /// Aniyomi's season links: [id] is the entry's id in the app that wrote it, [parentId] its
  /// parent season's.
  final int? parentId;
  final int? id;

  /// Read, never written (we hold none).
  final int seasonFlags;

  /// -1 (Aniyomi's default) is not written.
  final double seasonNumber;

  /// Read, never written (we hold none).
  final int seasonSourceOrder;
  final int fetchType;

  /// Ours (7700): 0 anime, 1 TV, 2 movie, 3 other.
  final int kind;
  final List<BackupExternalId> externalIds;
  final int? year;
  final BackupStremioRef? stremioRef;

  /// Ours (7704): when the entry was pinned to the top of the library (ms); 0 = not pinned.
  final int pinnedAt;

  factory BackupAnime.decode(List<int> bytes) {
    var source = 0, url = '', title = '', status = 0, dateAdded = 0;
    String? artist, author, description, thumbnailUrl, backgroundUrl;
    final genre = <String>[];
    final episodes = <BackupEpisode>[];
    final categories = <int>[];
    final tracking = <BackupAnimeTracking>[];
    final history = <BackupHistory>[];
    final externalIds = <BackupExternalId>[];
    var favorite = true;
    var episodeFlags = 0,
        viewerFlags = 0,
        updateStrategy = 0,
        lastModifiedAt = 0;
    var version = 0,
        seasonFlags = 0,
        seasonSourceOrder = 0,
        fetchType = 0,
        kind = 0;
    var seasonNumber = -1.0;
    int? favoriteModifiedAt, parentId, id, year;
    BackupStremioRef? stremioRef;
    var pinnedAt = 0;
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          source = r.readInt();
        case 2:
          url = r.readString();
        case 3:
          title = r.readString();
        case 4:
          artist = r.readString();
        case 5:
          author = r.readString();
        case 6:
          description = r.readString();
        case 7:
          genre.add(r.readString());
        case 8:
          status = r.readInt();
        case 9:
          thumbnailUrl = r.readString();
        case 13:
          dateAdded = r.readInt();
        case 16:
          episodes.add(BackupEpisode.decode(r.readBytes()));
        case 17:
          categories.addAll(r.readPackedInts());
        case 18:
          tracking.add(BackupAnimeTracking.decode(r.readBytes()));
        case 100:
          favorite = r.readBool();
        case 101:
          episodeFlags = r.readInt();
        case 103:
          viewerFlags = r.readInt();
        case 104:
          history.add(BackupHistory.decode(r.readBytes()));
        case 105:
          updateStrategy = r.readInt();
        case 106:
          lastModifiedAt = r.readInt();
        case 107:
          favoriteModifiedAt = r.readInt();
        case 109:
          version = r.readInt();
        case 500:
          backgroundUrl = r.readString();
        case 502:
          parentId = r.readInt();
        case 503:
          id = r.readInt();
        case 504:
          seasonFlags = r.readInt();
        case 505:
          seasonNumber = r.readDouble();
        case 506:
          seasonSourceOrder = r.readInt();
        case 507:
          fetchType = r.readInt();
        case 7700:
          kind = r.readInt();
        case 7701:
          externalIds.add(BackupExternalId.decode(r.readBytes()));
        case 7702:
          year = r.readInt();
        case 7703:
          stremioRef = BackupStremioRef.decode(r.readBytes());
        case 7704:
          pinnedAt = r.readInt();
        default:
          r.skip();
      }
    }
    return BackupAnime(
      source: source,
      url: url,
      title: title,
      artist: artist,
      author: author,
      description: description,
      genre: genre,
      status: status,
      thumbnailUrl: thumbnailUrl,
      dateAdded: dateAdded,
      episodes: episodes,
      categories: categories,
      tracking: tracking,
      favorite: favorite,
      episodeFlags: episodeFlags,
      viewerFlags: viewerFlags,
      history: history,
      updateStrategy: updateStrategy,
      lastModifiedAt: lastModifiedAt,
      favoriteModifiedAt: favoriteModifiedAt,
      version: version,
      backgroundUrl: backgroundUrl,
      parentId: parentId,
      id: id,
      seasonFlags: seasonFlags,
      seasonNumber: seasonNumber,
      seasonSourceOrder: seasonSourceOrder,
      fetchType: fetchType,
      kind: kind,
      externalIds: externalIds,
      year: year,
      stremioRef: stremioRef,
      pinnedAt: pinnedAt,
    );
  }

  /// Never writes 504/506 (we hold no season flags or season source order) or 501 (broken in
  /// Aniyomi); 4/5 only when a decoded backup carried them.
  Uint8List encode() => encodeMessage((w) {
    w.writeInt(1, source, always: true);
    w.writeString(2, url, always: true);
    w.writeString(3, title);
    w.writeString(4, artist);
    w.writeString(5, author);
    w.writeString(6, description);
    for (final g in genre) {
      w.writeString(7, g, always: true);
    }
    w.writeInt(8, status);
    w.writeString(9, thumbnailUrl);
    w.writeInt(13, dateAdded);
    for (final e in episodes) {
      w.writeBytes(16, e.encode());
    }
    for (final c in categories) {
      w.writeInt(17, c, always: true);
    }
    for (final t in tracking) {
      w.writeBytes(18, t.encode());
    }
    w.writeBool(100, favorite, always: true);
    w.writeInt(101, episodeFlags);
    w.writeInt(103, viewerFlags);
    for (final h in history) {
      w.writeBytes(104, h.encode());
    }
    w.writeInt(105, updateStrategy);
    w.writeInt(106, lastModifiedAt);
    if (favoriteModifiedAt != null) {
      w.writeInt(107, favoriteModifiedAt!, always: true);
    }
    w.writeInt(109, version);
    w.writeString(500, backgroundUrl);
    if (parentId != null) w.writeInt(502, parentId!, always: true);
    if (id != null) w.writeInt(503, id!, always: true);
    if (seasonNumber != -1) w.writeDouble(505, seasonNumber, always: true);
    w.writeInt(507, fetchType);
    w.writeInt(7700, kind);
    for (final x in externalIds) {
      w.writeBytes(7701, x.encode());
    }
    if (year != null) w.writeInt(7702, year!, always: true);
    if (stremioRef != null) w.writeBytes(7703, stremioRef!.encode());
    if (pinnedAt > 0) w.writeInt(7704, pinnedAt, always: true);
  });

  @override
  List<Object?> get props => [
    source,
    url,
    title,
    artist,
    author,
    description,
    genre,
    status,
    thumbnailUrl,
    dateAdded,
    episodes,
    categories,
    tracking,
    favorite,
    episodeFlags,
    viewerFlags,
    history,
    updateStrategy,
    lastModifiedAt,
    favoriteModifiedAt,
    version,
    backgroundUrl,
    parentId,
    id,
    seasonFlags,
    seasonNumber,
    seasonSourceOrder,
    fetchType,
    kind,
    externalIds,
    year,
    stremioRef,
    pinnedAt,
  ];
}

/// `BackupEpisode`. Despite their names, [lastSecondSeen] and [totalSeconds] are milliseconds.
class BackupEpisode with BackupValue {
  BackupEpisode({
    required this.url,
    required this.name,
    this.scanlator,
    this.seen = false,
    this.bookmark = false,
    this.lastSecondSeen = 0,
    this.dateFetch = 0,
    this.dateUpload = 0,
    this.episodeNumber = 0,
    this.sourceOrder = 0,
    this.lastModifiedAt = 0,
    this.version = 0,
    this.totalSeconds = 0,
    this.fillermark = false,
    this.summary,
    this.previewUrl,
    this.seasonNumber = -1,
  });

  final String url;
  final String name;
  final String? scanlator;
  final bool seen;
  final bool bookmark;
  final int lastSecondSeen;
  final int dateFetch;
  final int dateUpload;

  /// A `Float` on the wire.
  final double episodeNumber;
  final int sourceOrder;
  final int lastModifiedAt;
  final int version;
  final int totalSeconds;
  final bool fillermark;
  final String? summary;
  final String? previewUrl;

  /// Ours (7700); -1 when unknown, and then not written.
  final double seasonNumber;

  factory BackupEpisode.decode(List<int> bytes) {
    var url = '', name = '';
    String? scanlator, summary, previewUrl;
    var seen = false, bookmark = false, filler = false;
    var position = 0, dateFetch = 0, dateUpload = 0, sourceOrder = 0;
    var lastModifiedAt = 0, version = 0, duration = 0;
    var number = 0.0, season = -1.0;
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          url = r.readString();
        case 2:
          name = r.readString();
        case 3:
          scanlator = r.readString();
        case 4:
          seen = r.readBool();
        case 5:
          bookmark = r.readBool();
        case 6:
          position = r.readInt();
        case 7:
          dateFetch = r.readInt();
        case 8:
          dateUpload = r.readInt();
        case 9:
          number = r.readFloat();
        case 10:
          sourceOrder = r.readInt();
        case 11:
          lastModifiedAt = r.readInt();
        case 12:
          version = r.readInt();
        case 16:
          duration = r.readInt();
        case 501:
          filler = r.readBool();
        case 502:
          summary = r.readString();
        case 503:
          previewUrl = r.readString();
        case 7700:
          season = r.readDouble();
        default:
          r.skip();
      }
    }
    return BackupEpisode(
      url: url,
      name: name,
      scanlator: scanlator,
      seen: seen,
      bookmark: bookmark,
      lastSecondSeen: position,
      dateFetch: dateFetch,
      dateUpload: dateUpload,
      episodeNumber: number,
      sourceOrder: sourceOrder,
      lastModifiedAt: lastModifiedAt,
      version: version,
      totalSeconds: duration,
      fillermark: filler,
      summary: summary,
      previewUrl: previewUrl,
      seasonNumber: season,
    );
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeString(1, url, always: true);
    w.writeString(2, name, always: true);
    w.writeString(3, scanlator);
    w.writeBool(4, seen);
    w.writeBool(5, bookmark);
    w.writeInt(6, lastSecondSeen);
    w.writeInt(7, dateFetch);
    w.writeInt(8, dateUpload);
    w.writeFloat(9, episodeNumber);
    w.writeInt(10, sourceOrder);
    w.writeInt(11, lastModifiedAt);
    w.writeInt(12, version);
    w.writeInt(16, totalSeconds);
    w.writeBool(501, fillermark);
    w.writeString(502, summary);
    w.writeString(503, previewUrl);
    if (seasonNumber != -1) w.writeDouble(7700, seasonNumber, always: true);
  });

  @override
  List<Object?> get props => [
    url,
    name,
    scanlator,
    seen,
    bookmark,
    lastSecondSeen,
    dateFetch,
    dateUpload,
    episodeNumber,
    sourceOrder,
    lastModifiedAt,
    version,
    totalSeconds,
    fillermark,
    summary,
    previewUrl,
    seasonNumber,
  ];
}

/// `BackupAnimeTracking`: the manga track layout with episode names.
class BackupAnimeTracking with BackupValue {
  BackupAnimeTracking({
    required this.syncId,
    this.libraryId = 0,
    this.mediaId = 0,
    this.trackingUrl = '',
    this.title = '',
    this.lastEpisodeSeen = 0,
    this.totalEpisodes = 0,
    this.score = 0,
    this.status = 0,
    this.startedWatchingDate = 0,
    this.finishedWatchingDate = 0,
    this.isPrivate = false,
  });

  /// Tracker id: MyAnimeList 1, AniList 2, Kitsu 3, Simkl 101, Trakt 7701.
  final int syncId;
  final int libraryId;
  final int mediaId;
  final String trackingUrl;
  final String title;
  final double lastEpisodeSeen;
  final int totalEpisodes;
  final double score;
  final int status;
  final int startedWatchingDate;
  final int finishedWatchingDate;
  final bool isPrivate;

  factory BackupAnimeTracking.decode(List<int> bytes) {
    final t = TrackFields.decode(bytes);
    return BackupAnimeTracking(
      syncId: t.syncId,
      libraryId: t.libraryId,
      mediaId: t.mediaId,
      trackingUrl: t.trackingUrl,
      title: t.title,
      lastEpisodeSeen: t.last,
      totalEpisodes: t.total,
      score: t.score,
      status: t.status,
      startedWatchingDate: t.started,
      finishedWatchingDate: t.finished,
      isPrivate: t.isPrivate,
    );
  }

  Uint8List encode() => TrackFields(
    syncId: syncId,
    libraryId: libraryId,
    mediaId: mediaId,
    trackingUrl: trackingUrl,
    title: title,
    last: lastEpisodeSeen,
    total: totalEpisodes,
    score: score,
    status: status,
    started: startedWatchingDate,
    finished: finishedWatchingDate,
    isPrivate: isPrivate,
  ).encode();

  @override
  List<Object?> get props => [
    syncId,
    libraryId,
    mediaId,
    trackingUrl,
    title,
    lastEpisodeSeen,
    totalEpisodes,
    score,
    status,
    startedWatchingDate,
    finishedWatchingDate,
    isPrivate,
  ];
}
