/// Rows of the media (anime, shows, movies) tables, as iOS `Media/MediaRecords.swift` and `MediaSourceRecords.swift`
/// map them. Dates are milliseconds since 1970. No Flutter imports.
library;

import '../../domain/library_pins.dart';
import 'records.dart';

int _int(Object? v) => v == null ? 0 : (v as num).toInt();
int? _intOrNull(Object? v) => v == null ? null : (v as num).toInt();
bool _bool(Object? v) => _int(v) != 0;
double _double(Object? v) => v == null ? 0 : (v as num).toDouble();

/// What a `media` row is. Codes are stored and backed up (`BackupAnime.7700`).
enum MediaKind {
  anime(0),
  tv(1),
  movie(2),
  other(3);

  const MediaKind(this.code);
  final int code;

  static MediaKind fromCode(int? code) =>
      MediaKind.values.firstWhere((k) => k.code == code, orElse: () => MediaKind.anime);
}

/// A row of `media`: a series or movie from one source. Movies are one entry with one episode.
class MediaRecord {
  const MediaRecord({
    this.id,
    this.kind = MediaKind.anime,
    required this.sourceId,
    required this.url,
    required this.title,
    this.description,
    this.genre,
    this.status = 0,
    this.thumbnailUrl,
    this.backgroundUrl,
    this.year,
    this.favorite = false,
    this.dateAdded = 0,
    this.episodeFlags = 0,
    this.viewerFlags = 0,
    this.updateStrategy = 0,
    this.initialized = false,
    this.lastUpdate = 0,
    this.parentId,
    this.seasonNumber = -1,
    this.fetchType = 0,
    this.notes = '',
  });

  static const columns = [
    '_id', 'kind', 'source_id', 'url', 'title', 'description', 'genre', 'status', 'thumbnail_url', //
    'background_url', 'year', 'favorite', 'date_added', 'episode_flags', 'viewer_flags', 'update_strategy',
    'initialized', 'last_update', 'parent_id', 'season_number', 'fetch_type', 'notes',
  ];

  factory MediaRecord.fromRow(Map<String, Object?> r, [String p = '']) => MediaRecord(
        id: _intOrNull(r['${p}_id']),
        kind: MediaKind.fromCode(_int(r['${p}kind'])),
        sourceId: _int(r['${p}source_id']),
        url: r['${p}url']! as String,
        title: r['${p}title']! as String,
        description: r['${p}description'] as String?,
        genre: r['${p}genre'] as String?,
        status: _int(r['${p}status']),
        thumbnailUrl: r['${p}thumbnail_url'] as String?,
        backgroundUrl: r['${p}background_url'] as String?,
        year: _intOrNull(r['${p}year']),
        favorite: _bool(r['${p}favorite']),
        dateAdded: _int(r['${p}date_added']),
        episodeFlags: _int(r['${p}episode_flags']),
        viewerFlags: _int(r['${p}viewer_flags']),
        updateStrategy: _int(r['${p}update_strategy']),
        initialized: _bool(r['${p}initialized']),
        lastUpdate: _int(r['${p}last_update']),
        parentId: _intOrNull(r['${p}parent_id']),
        seasonNumber: r['${p}season_number'] == null ? -1 : _double(r['${p}season_number']),
        fetchType: _int(r['${p}fetch_type']),
        notes: (r['${p}notes'] as String?) ?? '',
      );

  final int? id;
  final MediaKind kind;
  final int sourceId;
  final String url;
  final String title;
  final String? description;

  /// Comma-separated, as manga's `genre`.
  final String? genre;
  final int status;
  final String? thumbnailUrl;
  final String? backgroundUrl;
  final int? year;
  final bool favorite;
  final Millis dateAdded;
  final int episodeFlags;
  final int viewerFlags;
  final int updateStrategy;
  final bool initialized;
  final Millis lastUpdate;

  /// The entry this is a season of (Aniyomi's split seasons).
  final int? parentId;

  /// -1 when not a season.
  final double seasonNumber;
  final int fetchType;
  final String notes;

  List<String> get genres => [for (final g in (genre ?? '').split(',')) if (g.trim().isNotEmpty) g.trim()];

  /// Values for [columns] after `_id`, in order.
  List<Object?> get values => [
        kind.code, sourceId, url, title, description, genre, status, thumbnailUrl, backgroundUrl, year, //
        favorite ? 1 : 0, dateAdded, episodeFlags, viewerFlags, updateStrategy, initialized ? 1 : 0, lastUpdate,
        parentId, seasonNumber, fetchType, notes,
      ];

  MediaRecord copyWith({
    int? id,
    MediaKind? kind,
    int? sourceId,
    String? url,
    String? title,
    String? description,
    String? genre,
    int? status,
    String? thumbnailUrl,
    String? backgroundUrl,
    int? year,
    bool? favorite,
    Millis? dateAdded,
    int? episodeFlags,
    int? viewerFlags,
    int? updateStrategy,
    bool? initialized,
    Millis? lastUpdate,
    int? parentId,
    double? seasonNumber,
    int? fetchType,
    String? notes,
  }) =>
      MediaRecord(
        id: id ?? this.id,
        kind: kind ?? this.kind,
        sourceId: sourceId ?? this.sourceId,
        url: url ?? this.url,
        title: title ?? this.title,
        description: description ?? this.description,
        genre: genre ?? this.genre,
        status: status ?? this.status,
        thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
        backgroundUrl: backgroundUrl ?? this.backgroundUrl,
        year: year ?? this.year,
        favorite: favorite ?? this.favorite,
        dateAdded: dateAdded ?? this.dateAdded,
        episodeFlags: episodeFlags ?? this.episodeFlags,
        viewerFlags: viewerFlags ?? this.viewerFlags,
        updateStrategy: updateStrategy ?? this.updateStrategy,
        initialized: initialized ?? this.initialized,
        lastUpdate: lastUpdate ?? this.lastUpdate,
        parentId: parentId ?? this.parentId,
        seasonNumber: seasonNumber ?? this.seasonNumber,
        fetchType: fetchType ?? this.fetchType,
        notes: notes ?? this.notes,
      );
}

/// A row of `media_episode`.
class MediaEpisodeRecord {
  const MediaEpisodeRecord({
    this.id,
    required this.mediaId,
    required this.url,
    required this.name,
    this.scanlator,
    this.episodeNumber = -1,
    this.seasonNumber = -1,
    this.sourceOrder = 0,
    this.dateUpload = 0,
    this.dateFetch = 0,
    this.seen = false,
    this.bookmark = false,
    this.filler = false,
    this.positionMs = 0,
    this.durationMs = 0,
    this.summary,
    this.previewUrl,
  });

  static const columns = [
    '_id', 'media_id', 'url', 'name', 'scanlator', 'episode_number', 'season_number', 'source_order', //
    'date_upload', 'date_fetch', 'seen', 'bookmark', 'filler', 'position_ms', 'duration_ms', 'summary', 'preview_url',
  ];

  factory MediaEpisodeRecord.fromRow(Map<String, Object?> r, [String p = '']) => MediaEpisodeRecord(
        id: _intOrNull(r['${p}_id']),
        mediaId: _int(r['${p}media_id']),
        url: r['${p}url']! as String,
        name: r['${p}name']! as String,
        scanlator: r['${p}scanlator'] as String?,
        episodeNumber: r['${p}episode_number'] == null ? -1 : _double(r['${p}episode_number']),
        seasonNumber: r['${p}season_number'] == null ? -1 : _double(r['${p}season_number']),
        sourceOrder: _int(r['${p}source_order']),
        dateUpload: _int(r['${p}date_upload']),
        dateFetch: _int(r['${p}date_fetch']),
        seen: _bool(r['${p}seen']),
        bookmark: _bool(r['${p}bookmark']),
        filler: _bool(r['${p}filler']),
        positionMs: _int(r['${p}position_ms']),
        durationMs: _int(r['${p}duration_ms']),
        summary: r['${p}summary'] as String?,
        previewUrl: r['${p}preview_url'] as String?,
      );

  final int? id;
  final int mediaId;
  final String url;
  final String name;
  final String? scanlator;

  /// -1 when unknown.
  final double episodeNumber;

  /// -1 when unknown.
  final double seasonNumber;
  final int sourceOrder;
  final Millis dateUpload;
  final Millis dateFetch;
  final bool seen;
  final bool bookmark;
  final bool filler;
  final int positionMs;
  final int durationMs;
  final String? summary;
  final String? previewUrl;

  /// Whether a backup keeps this episode when full episode lists are off.
  bool get hasState => seen || bookmark || filler || positionMs > 0;

  List<Object?> get values => [
        mediaId, url, name, scanlator, episodeNumber, seasonNumber, sourceOrder, dateUpload, dateFetch, //
        seen ? 1 : 0, bookmark ? 1 : 0, filler ? 1 : 0, positionMs, durationMs, summary, previewUrl,
      ];

  MediaEpisodeRecord copyWith({
    int? id,
    int? mediaId,
    String? url,
    String? name,
    String? scanlator,
    double? episodeNumber,
    double? seasonNumber,
    int? sourceOrder,
    Millis? dateUpload,
    Millis? dateFetch,
    bool? seen,
    bool? bookmark,
    bool? filler,
    int? positionMs,
    int? durationMs,
    String? summary,
    String? previewUrl,
  }) =>
      MediaEpisodeRecord(
        id: id ?? this.id,
        mediaId: mediaId ?? this.mediaId,
        url: url ?? this.url,
        name: name ?? this.name,
        scanlator: scanlator ?? this.scanlator,
        episodeNumber: episodeNumber ?? this.episodeNumber,
        seasonNumber: seasonNumber ?? this.seasonNumber,
        sourceOrder: sourceOrder ?? this.sourceOrder,
        dateUpload: dateUpload ?? this.dateUpload,
        dateFetch: dateFetch ?? this.dateFetch,
        seen: seen ?? this.seen,
        bookmark: bookmark ?? this.bookmark,
        filler: filler ?? this.filler,
        positionMs: positionMs ?? this.positionMs,
        durationMs: durationMs ?? this.durationMs,
        summary: summary ?? this.summary,
        previewUrl: previewUrl ?? this.previewUrl,
      );

  /// This episode with the source's details (name, scanlator, numbers, upload date) taken from [incoming]; the
  /// scanlator is replaced even when the source no longer names one.
  MediaEpisodeRecord withSourceDetails(MediaEpisodeRecord incoming, int order) => MediaEpisodeRecord(
        id: id,
        mediaId: mediaId,
        url: url,
        name: incoming.name,
        scanlator: incoming.scanlator,
        episodeNumber: incoming.episodeNumber,
        seasonNumber: incoming.seasonNumber,
        sourceOrder: order,
        dateUpload: incoming.dateUpload,
        dateFetch: dateFetch,
        seen: seen,
        bookmark: bookmark,
        filler: filler || incoming.filler,
        positionMs: positionMs,
        durationMs: durationMs,
        summary: incoming.summary ?? summary,
        previewUrl: incoming.previewUrl ?? previewUrl,
      );
}

/// A row of `media_history`: when an episode was last watched and for how long in total.
class MediaHistoryRecord {
  const MediaHistoryRecord({this.id, required this.episodeId, required this.lastSeen, this.watchDurationMs = 0});

  static const columns = ['_id', 'episode_id', 'last_seen', 'watch_duration_ms'];

  factory MediaHistoryRecord.fromRow(Map<String, Object?> r, [String p = '']) => MediaHistoryRecord(
        id: _intOrNull(r['${p}_id']),
        episodeId: _int(r['${p}episode_id']),
        lastSeen: _int(r['${p}last_seen']),
        watchDurationMs: _int(r['${p}watch_duration_ms']),
      );

  final int? id;
  final int episodeId;
  final Millis lastSeen;
  final int watchDurationMs;
}

/// A row of `media_category`. Media categories are separate from manga's.
class MediaCategoryRecord {
  const MediaCategoryRecord({
    this.id,
    required this.name,
    required this.order,
    this.flags = 0,
    required this.syncUuid,
    this.section,
  });

  factory MediaCategoryRecord.fromRow(Map<String, Object?> r) => MediaCategoryRecord(
        id: _intOrNull(r['_id']),
        name: r['name']! as String,
        order: _int(r['sort']),
        flags: _int(r['flags']),
        syncUuid: (r['sync_uuid'] as String?) ?? '',
        section: MediaCategorySection.parse(r['section'] as String?),
      );

  final int? id;
  final String name;

  /// The library it belongs to (`anime` or `movies`); null = shared by both.
  final MediaCategorySection? section;

  /// Position among categories (`sort` column).
  final int order;
  final int flags;
  final String syncUuid;
}

/// A row of `media_track`: a media entry on a tracker. Tracker ids are in `BackupFieldPlan.TrackerID`.
class MediaTrackRecord {
  const MediaTrackRecord({
    this.id,
    required this.mediaId,
    required this.trackerId,
    required this.remoteId,
    this.libraryId,
    this.title = '',
    this.lastEpisodeSeen = 0,
    this.totalEpisodes = 0,
    this.status = 0,
    this.score = 0,
    this.remoteUrl = '',
    this.startDate = 0,
    this.finishDate = 0,
    this.isPrivate = false,
  });

  static const columns = [
    '_id', 'media_id', 'tracker_id', 'remote_id', 'library_id', 'title', 'last_episode_seen', 'total_episodes', //
    'status', 'score', 'remote_url', 'start_date', 'finish_date', 'private',
  ];

  factory MediaTrackRecord.fromRow(Map<String, Object?> r) => MediaTrackRecord(
        id: _intOrNull(r['_id']),
        mediaId: _int(r['media_id']),
        trackerId: _int(r['tracker_id']),
        remoteId: _int(r['remote_id']),
        libraryId: _intOrNull(r['library_id']),
        title: (r['title'] as String?) ?? '',
        lastEpisodeSeen: _double(r['last_episode_seen']),
        totalEpisodes: _int(r['total_episodes']),
        status: _int(r['status']),
        score: _double(r['score']),
        remoteUrl: (r['remote_url'] as String?) ?? '',
        startDate: _int(r['start_date']),
        finishDate: _int(r['finish_date']),
        isPrivate: _bool(r['private']),
      );

  final int? id;
  final int mediaId;
  final int trackerId;
  final int remoteId;
  final int? libraryId;
  final String title;
  final double lastEpisodeSeen;
  final int totalEpisodes;
  final int status;
  final double score;
  final String remoteUrl;
  final Millis startDate;
  final Millis finishDate;
  final bool isPrivate;

  List<Object?> get values => [
        mediaId, trackerId, remoteId, libraryId, title, lastEpisodeSeen, totalEpisodes, status, score, remoteUrl, //
        startDate, finishDate, isPrivate ? 1 : 0,
      ];
}

/// A row of `stremio_addon`: an installed add-on, by its transport url (the manifest url minus `/manifest.json`).
class StremioAddonRecord {
  const StremioAddonRecord({
    required this.transportUrl,
    this.manifestJson = '',
    this.position = 0,
    this.enabled = true,
    this.addedAt = 0,
  });

  factory StremioAddonRecord.fromRow(Map<String, Object?> r) => StremioAddonRecord(
        transportUrl: r['transport_url']! as String,
        manifestJson: (r['manifest_json'] as String?) ?? '',
        position: _int(r['position']),
        enabled: _bool(r['enabled']),
        addedAt: _int(r['added_at']),
      );

  final String transportUrl;
  final String manifestJson;
  final int position;
  final bool enabled;
  final Millis addedAt;
}

/// A row of `media_source_repo`. [kind] is `shiori` (our signed index) or `zangetsu`.
class MediaSourceRepoRecord {
  const MediaSourceRepoRecord({required this.url, this.name = '', this.kind = 'shiori', this.signingKey});

  factory MediaSourceRepoRecord.fromRow(Map<String, Object?> r) => MediaSourceRepoRecord(
        url: r['url']! as String,
        name: (r['name'] as String?) ?? '',
        kind: (r['kind'] as String?) ?? 'shiori',
        signingKey: r['signing_key'] as String?,
      );

  final String url;
  final String name;
  final String kind;
  final String? signingKey;
}

/// A row of `media_mapping`: catalog entry (`anilist` + id, `cinemeta` + imdb id, …) → the url of the same series
/// on one source.
class MediaMappingRecord {
  const MediaMappingRecord({
    this.id,
    required this.catalogProvider,
    required this.catalogId,
    required this.sourceId,
    required this.url,
    this.manual = false,
    this.updatedAt = 0,
  });

  factory MediaMappingRecord.fromRow(Map<String, Object?> r) => MediaMappingRecord(
        id: _intOrNull(r['_id']),
        catalogProvider: r['catalog_provider']! as String,
        catalogId: r['catalog_id']! as String,
        sourceId: _int(r['source_id']),
        url: r['url']! as String,
        manual: _bool(r['manual']),
        updatedAt: _int(r['updated_at']),
      );

  final int? id;
  final String catalogProvider;
  final String catalogId;
  final int sourceId;
  final String url;

  /// Chosen by the user ("change"), so the matcher leaves it alone.
  final bool manual;
  final Millis updatedAt;
}
