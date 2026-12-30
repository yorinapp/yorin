/// Rows of the novel tables (web novels, light novels, books), as iOS `Novels/NovelRecords.swift` maps them. Dates are
/// milliseconds since 1970. No Flutter imports.
library;

import 'records.dart';

int _int(Object? v) => v == null ? 0 : (v as num).toInt();
int? _intOrNull(Object? v) => v == null ? null : (v as num).toInt();
bool _bool(Object? v) => _int(v) != 0;
double _double(Object? v) => v == null ? 0 : (v as num).toDouble();

/// What a `novel` row is. Codes are stored and backed up (`BackupNovel.10`).
enum NovelKind {
  web(0),
  light(1),
  book(2);

  const NovelKind(this.code);
  final int code;

  static NovelKind fromCode(int? code) => NovelKind.values.firstWhere((k) => k.code == code, orElse: () => NovelKind.web);
}

/// A row of `novel`. Books imported from a file have [filePath] set and the local-books source id.
class NovelRecord {
  const NovelRecord({
    this.id,
    required this.sourceId,
    required this.url,
    required this.title,
    this.author,
    this.artist,
    this.description,
    this.genre,
    this.status = 0,
    this.coverUrl,
    this.kind = NovelKind.web,
    this.favorite = false,
    this.dateAdded = 0,
    this.lastUpdate = 0,
    this.initialized = false,
    this.viewerFlags = 0,
    this.chapterFlags = 0,
    this.filePath,
    this.fileSha256,
  });

  static const columns = [
    '_id', 'source_id', 'url', 'title', 'author', 'artist', 'description', 'genre', 'status', 'cover_url', 'kind', //
    'favorite', 'date_added', 'last_update', 'initialized', 'viewer_flags', 'chapter_flags', 'file_path', 'file_sha256',
  ];

  factory NovelRecord.fromRow(Map<String, Object?> r, [String p = '']) => NovelRecord(
        id: _intOrNull(r['${p}_id']),
        sourceId: _int(r['${p}source_id']),
        url: r['${p}url']! as String,
        title: r['${p}title']! as String,
        author: r['${p}author'] as String?,
        artist: r['${p}artist'] as String?,
        description: r['${p}description'] as String?,
        genre: r['${p}genre'] as String?,
        status: _int(r['${p}status']),
        coverUrl: r['${p}cover_url'] as String?,
        kind: NovelKind.fromCode(_int(r['${p}kind'])),
        favorite: _bool(r['${p}favorite']),
        dateAdded: _int(r['${p}date_added']),
        lastUpdate: _int(r['${p}last_update']),
        initialized: _bool(r['${p}initialized']),
        viewerFlags: _int(r['${p}viewer_flags']),
        chapterFlags: _int(r['${p}chapter_flags']),
        filePath: r['${p}file_path'] as String?,
        fileSha256: r['${p}file_sha256'] as String?,
      );

  final int? id;
  final int sourceId;
  final String url;
  final String title;
  final String? author;
  final String? artist;
  final String? description;

  /// Comma-separated, as manga's `genre`.
  final String? genre;
  final int status;
  final String? coverUrl;
  final NovelKind kind;
  final bool favorite;
  final Millis dateAdded;
  final Millis lastUpdate;
  final bool initialized;
  final int viewerFlags;
  final int chapterFlags;

  /// Local file of an imported book; never backed up.
  final String? filePath;

  /// Matches a re-imported book to a restored entry.
  final String? fileSha256;

  List<String> get genres => [for (final g in (genre ?? '').split(',')) if (g.trim().isNotEmpty) g.trim()];

  List<Object?> get values => [
        sourceId, url, title, author, artist, description, genre, status, coverUrl, kind.code, favorite ? 1 : 0, //
        dateAdded, lastUpdate, initialized ? 1 : 0, viewerFlags, chapterFlags, filePath, fileSha256,
      ];

  NovelRecord copyWith({
    int? id,
    int? sourceId,
    String? url,
    String? title,
    String? author,
    String? artist,
    String? description,
    String? genre,
    int? status,
    String? coverUrl,
    NovelKind? kind,
    bool? favorite,
    Millis? dateAdded,
    Millis? lastUpdate,
    bool? initialized,
    int? viewerFlags,
    int? chapterFlags,
    String? filePath,
    String? fileSha256,
  }) =>
      NovelRecord(
        id: id ?? this.id,
        sourceId: sourceId ?? this.sourceId,
        url: url ?? this.url,
        title: title ?? this.title,
        author: author ?? this.author,
        artist: artist ?? this.artist,
        description: description ?? this.description,
        genre: genre ?? this.genre,
        status: status ?? this.status,
        coverUrl: coverUrl ?? this.coverUrl,
        kind: kind ?? this.kind,
        favorite: favorite ?? this.favorite,
        dateAdded: dateAdded ?? this.dateAdded,
        lastUpdate: lastUpdate ?? this.lastUpdate,
        initialized: initialized ?? this.initialized,
        viewerFlags: viewerFlags ?? this.viewerFlags,
        chapterFlags: chapterFlags ?? this.chapterFlags,
        filePath: filePath ?? this.filePath,
        fileSha256: fileSha256 ?? this.fileSha256,
      );
}

/// What a source's details call returns for a novel; null fields keep what is stored.
class NovelDetails {
  const NovelDetails({
    this.title,
    this.author,
    this.artist,
    this.description,
    this.genres,
    this.status,
    this.coverUrl,
  });

  final String? title;
  final String? author;
  final String? artist;
  final String? description;
  final List<String>? genres;
  final int? status;
  final String? coverUrl;
}

/// A row of `novel_chapter`.
class NovelChapterRecord {
  const NovelChapterRecord({
    this.id,
    required this.novelId,
    required this.url,
    required this.name,
    this.number = -1,
    this.volume = -1,
    this.sourceOrder = 0,
    this.dateUpload = 0,
    this.dateFetch = 0,
    this.read = false,
    this.bookmark = false,
    this.locator,
    this.progress = 0,
    this.lastRead = 0,
    this.downloaded = false,
  });

  static const columns = [
    '_id', 'novel_id', 'url', 'name', 'number', 'volume', 'source_order', 'date_upload', 'date_fetch', 'read', //
    'bookmark', 'locator', 'progress', 'last_read', 'downloaded',
  ];

  factory NovelChapterRecord.fromRow(Map<String, Object?> r, [String p = '']) => NovelChapterRecord(
        id: _intOrNull(r['${p}_id']),
        novelId: _int(r['${p}novel_id']),
        url: r['${p}url']! as String,
        name: r['${p}name']! as String,
        number: r['${p}number'] == null ? -1 : _double(r['${p}number']),
        volume: r['${p}volume'] == null ? -1 : _double(r['${p}volume']),
        sourceOrder: _int(r['${p}source_order']),
        dateUpload: _int(r['${p}date_upload']),
        dateFetch: _int(r['${p}date_fetch']),
        read: _bool(r['${p}read']),
        bookmark: _bool(r['${p}bookmark']),
        locator: r['${p}locator'] as String?,
        progress: _double(r['${p}progress']),
        lastRead: _int(r['${p}last_read']),
        downloaded: _bool(r['${p}downloaded']),
      );

  final int? id;
  final int novelId;
  final String url;
  final String name;

  /// -1 when unknown.
  final double number;

  /// -1 when unknown.
  final double volume;
  final int sourceOrder;
  final Millis dateUpload;
  final Millis dateFetch;
  final bool read;
  final bool bookmark;

  /// Opaque JSON from the reader (position inside the chapter).
  final String? locator;

  /// 0...1 within the chapter.
  final double progress;
  final Millis lastRead;
  final bool downloaded;

  /// Whether a backup keeps this chapter when full chapter lists are off.
  bool get hasState => read || bookmark || locator != null || progress > 0;

  List<Object?> get values => [
        novelId, url, name, number, volume, sourceOrder, dateUpload, dateFetch, read ? 1 : 0, bookmark ? 1 : 0, //
        locator, progress, lastRead, downloaded ? 1 : 0,
      ];

  NovelChapterRecord copyWith({
    int? id,
    int? novelId,
    String? url,
    String? name,
    double? number,
    double? volume,
    int? sourceOrder,
    Millis? dateUpload,
    Millis? dateFetch,
    bool? read,
    bool? bookmark,
    String? locator,
    bool clearLocator = false,
    double? progress,
    Millis? lastRead,
    bool? downloaded,
  }) =>
      NovelChapterRecord(
        id: id ?? this.id,
        novelId: novelId ?? this.novelId,
        url: url ?? this.url,
        name: name ?? this.name,
        number: number ?? this.number,
        volume: volume ?? this.volume,
        sourceOrder: sourceOrder ?? this.sourceOrder,
        dateUpload: dateUpload ?? this.dateUpload,
        dateFetch: dateFetch ?? this.dateFetch,
        read: read ?? this.read,
        bookmark: bookmark ?? this.bookmark,
        locator: clearLocator ? null : (locator ?? this.locator),
        progress: progress ?? this.progress,
        lastRead: lastRead ?? this.lastRead,
        downloaded: downloaded ?? this.downloaded,
      );
}

/// A row of `novel_history`: when a chapter was last read and for how long in total.
class NovelHistoryRecord {
  const NovelHistoryRecord({this.id, required this.chapterId, required this.lastRead, this.readDurationMs = 0});

  factory NovelHistoryRecord.fromRow(Map<String, Object?> r) => NovelHistoryRecord(
        id: _intOrNull(r['_id']),
        chapterId: _int(r['chapter_id']),
        lastRead: _int(r['last_read']),
        readDurationMs: _int(r['read_duration_ms']),
      );

  final int? id;
  final int chapterId;
  final Millis lastRead;
  final int readDurationMs;
}

/// A row of `novel_category`. Novel categories are separate from manga's and media's.
class NovelCategoryRecord {
  const NovelCategoryRecord({this.id, required this.name, required this.order, this.flags = 0, required this.syncUuid});

  factory NovelCategoryRecord.fromRow(Map<String, Object?> r) => NovelCategoryRecord(
        id: _intOrNull(r['_id']),
        name: r['name']! as String,
        order: _int(r['sort']),
        flags: _int(r['flags']),
        syncUuid: (r['sync_uuid'] as String?) ?? '',
      );

  final int? id;
  final String name;
  final int order;
  final int flags;
  final String syncUuid;
}

/// A row of `novel_track`: a novel on a tracker. Tracker ids are in `BackupFieldPlan.TrackerID`.
class NovelTrackRecord {
  const NovelTrackRecord({
    this.id,
    required this.novelId,
    required this.trackerId,
    required this.remoteId,
    this.libraryId,
    this.title = '',
    this.lastChapterRead = 0,
    this.totalChapters = 0,
    this.status = 0,
    this.score = 0,
    this.remoteUrl = '',
    this.startDate = 0,
    this.finishDate = 0,
    this.isPrivate = false,
  });

  static const columns = [
    '_id', 'novel_id', 'tracker_id', 'remote_id', 'library_id', 'title', 'last_chapter_read', 'total_chapters', //
    'status', 'score', 'remote_url', 'start_date', 'finish_date', 'private',
  ];

  factory NovelTrackRecord.fromRow(Map<String, Object?> r) => NovelTrackRecord(
        id: _intOrNull(r['_id']),
        novelId: _int(r['novel_id']),
        trackerId: _int(r['tracker_id']),
        remoteId: _int(r['remote_id']),
        libraryId: _intOrNull(r['library_id']),
        title: (r['title'] as String?) ?? '',
        lastChapterRead: _double(r['last_chapter_read']),
        totalChapters: _int(r['total_chapters']),
        status: _int(r['status']),
        score: _double(r['score']),
        remoteUrl: (r['remote_url'] as String?) ?? '',
        startDate: _int(r['start_date']),
        finishDate: _int(r['finish_date']),
        isPrivate: _bool(r['private']),
      );

  final int? id;
  final int novelId;
  final int trackerId;
  final int remoteId;
  final int? libraryId;
  final String title;
  final double lastChapterRead;
  final int totalChapters;
  final int status;
  final double score;
  final String remoteUrl;
  final Millis startDate;
  final Millis finishDate;
  final bool isPrivate;

  List<Object?> get values => [
        novelId, trackerId, remoteId, libraryId, title, lastChapterRead, totalChapters, status, score, remoteUrl, //
        startDate, finishDate, isPrivate ? 1 : 0,
      ];
}

/// A row of `novel_source_repo`: a plugin repository (an LNReader-style index url).
class NovelSourceRepoRecord {
  const NovelSourceRepoRecord({
    this.id,
    required this.url,
    this.name = '',
    this.kind = 'lnreader',
    this.addedAt = 0,
    this.position = 0,
  });

  factory NovelSourceRepoRecord.fromRow(Map<String, Object?> r) => NovelSourceRepoRecord(
        id: _intOrNull(r['_id']),
        url: r['url']! as String,
        name: (r['name'] as String?) ?? '',
        kind: (r['kind'] as String?) ?? 'lnreader',
        addedAt: _int(r['added_at']),
        position: _int(r['position']),
      );

  final int? id;
  final String url;
  final String name;
  final String kind;
  final Millis addedAt;
  final int position;
}
