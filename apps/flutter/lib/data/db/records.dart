/// Rows of the canonical tables, as iOS `Records.swift` maps them (J2K's table and column names).
/// Dates are milliseconds since 1970 (`Millis`). No Flutter imports.
library;

import 'dart:math';

import '../../domain/manga.dart';

typedef Millis = int;

Millis nowMillis() => DateTime.now().millisecondsSinceEpoch;

int _int(Object? v) => v == null ? 0 : (v as num).toInt();
int? _intOrNull(Object? v) => v == null ? null : (v as num).toInt();
bool _bool(Object? v) => _int(v) != 0;
double _double(Object? v) => v == null ? 0 : (v as num).toDouble();

/// `table.col AS "prefixcol", ...` for selecting a record's columns out of a join without name clashes.
String aliasedColumns(String table, List<String> columns, String prefix) =>
    columns.map((c) => '$table.$c AS "$prefix$c"').join(', ');

/// A row of `mangas`. Mirrors iOS `MangaRecord` (J2K's `Manga`).
class MangaRecord {
  const MangaRecord({
    this.id,
    required this.source,
    required this.url,
    required this.title,
    this.artist,
    this.author,
    this.description,
    this.genre,
    this.status = 0,
    this.thumbnailUrl,
    this.favorite = false,
    this.lastUpdate = 0,
    this.initialized = false,
    this.viewerFlags = 0,
    this.hideTitle = false,
    this.chapterFlags = 0,
    this.dateAdded = 0,
    this.filteredScanlators,
    this.updateStrategy = 0,
    this.memo = '{}',
  });

  /// A new row for a source listing entry (iOS `MangaRecord(source:manga:)`).
  factory MangaRecord.fromSource(int source, SourceManga manga) => MangaRecord(
        source: source,
        url: manga.url,
        title: manga.title,
        artist: manga.artist,
        author: manga.author,
        description: manga.description,
        genre: manga.genres.isEmpty ? null : manga.genres.join(', '),
        status: manga.status.code,
        thumbnailUrl: manga.thumbnailUrl,
        initialized: manga.initialized,
      );

  static const columns = [
    '_id', 'source', 'url', 'artist', 'author', 'description', 'genre', 'title', 'status', 'thumbnail_url', //
    'favorite', 'last_update', 'initialized', 'viewer', 'hideTitle', 'chapter_flags', 'date_added',
    'filtered_scanlators', 'update_strategy', 'memo',
  ];

  factory MangaRecord.fromRow(Map<String, Object?> r, [String p = '']) => MangaRecord(
        id: _intOrNull(r['${p}_id']),
        source: _int(r['${p}source']),
        url: r['${p}url'] as String,
        artist: r['${p}artist'] as String?,
        author: r['${p}author'] as String?,
        description: r['${p}description'] as String?,
        genre: r['${p}genre'] as String?,
        title: r['${p}title'] as String,
        status: _int(r['${p}status']),
        thumbnailUrl: r['${p}thumbnail_url'] as String?,
        favorite: _bool(r['${p}favorite']),
        lastUpdate: _int(r['${p}last_update']),
        initialized: _bool(r['${p}initialized']),
        viewerFlags: _int(r['${p}viewer']),
        hideTitle: _bool(r['${p}hideTitle']),
        chapterFlags: _int(r['${p}chapter_flags']),
        dateAdded: _int(r['${p}date_added']),
        filteredScanlators: r['${p}filtered_scanlators'] as String?,
        updateStrategy: _int(r['${p}update_strategy']),
        memo: (r['${p}memo'] as String?) ?? '{}',
      );

  final int? id;
  final int source;
  final String url;
  final String? artist;
  final String? author;
  final String? description;
  final String? genre;
  final String title;
  final int status;
  final String? thumbnailUrl;
  final bool favorite;
  final Millis lastUpdate;
  final bool initialized;

  /// Reading mode and orientation bits (J2K's `viewer_flags`, column `viewer`).
  final int viewerFlags;
  final bool hideTitle;
  final int chapterFlags;
  final Millis dateAdded;

  /// Scanlators hidden in this manga's chapter list, `[a][b]`-encoded as in J2K.
  final String? filteredScanlators;
  final int updateStrategy;
  final String memo;

  /// Values for [columns] after `_id`, in order.
  List<Object?> get values => [
        source, url, artist, author, description, genre, title, status, thumbnailUrl, favorite ? 1 : 0, //
        lastUpdate, initialized ? 1 : 0, viewerFlags, hideTitle ? 1 : 0, chapterFlags, dateAdded,
        filteredScanlators, updateStrategy, memo,
      ];

  /// The fields a source knows about.
  SourceManga get sourceManga => SourceManga(
        url: url,
        title: title,
        thumbnailUrl: thumbnailUrl,
        author: author,
        artist: artist,
        description: description,
        genres: [
          for (final g in (genre ?? '').split(',')) if (g.trim().isNotEmpty) g.trim(),
        ],
        status: MangaStatus.fromCode(status),
        initialized: initialized,
      );

  MangaRecord copyWith({
    int? id,
    int? source,
    String? url,
    String? title,
    String? thumbnailUrl,
    bool? favorite,
    Millis? lastUpdate,
    Millis? dateAdded,
    int? viewerFlags,
    int? chapterFlags,
    String? filteredScanlators,
    bool? initialized,
    bool? hideTitle,
    int? updateStrategy,
    String? memo,
  }) =>
      MangaRecord(
        id: id ?? this.id,
        source: source ?? this.source,
        url: url ?? this.url,
        title: title ?? this.title,
        artist: artist,
        author: author,
        description: description,
        genre: genre,
        status: status,
        thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
        favorite: favorite ?? this.favorite,
        lastUpdate: lastUpdate ?? this.lastUpdate,
        initialized: initialized ?? this.initialized,
        viewerFlags: viewerFlags ?? this.viewerFlags,
        hideTitle: hideTitle ?? this.hideTitle,
        chapterFlags: chapterFlags ?? this.chapterFlags,
        dateAdded: dateAdded ?? this.dateAdded,
        filteredScanlators: filteredScanlators ?? this.filteredScanlators,
        updateStrategy: updateStrategy ?? this.updateStrategy,
        memo: memo ?? this.memo,
      );

  /// This manga with the details a source or the user's edits give, null values stored as null.
  MangaRecord withInfo({
    required String title,
    required String? author,
    required String? artist,
    required String? description,
    required String? genre,
    required int status,
    String? thumbnailUrl,
    bool keepThumbnail = true,
  }) =>
      MangaRecord(
        id: id,
        source: source,
        url: url,
        title: title,
        artist: artist,
        author: author,
        description: description,
        genre: genre,
        status: status,
        thumbnailUrl: keepThumbnail ? this.thumbnailUrl : thumbnailUrl,
        favorite: favorite,
        lastUpdate: lastUpdate,
        initialized: initialized,
        viewerFlags: viewerFlags,
        hideTitle: hideTitle,
        chapterFlags: chapterFlags,
        dateAdded: dateAdded,
        filteredScanlators: filteredScanlators,
        updateStrategy: updateStrategy,
        memo: memo,
      );

  /// This manga with [value] as its hidden scanlators (null clears them).
  MangaRecord withFilteredScanlators(String? value) => MangaRecord(
        id: id,
        source: source,
        url: url,
        title: title,
        artist: artist,
        author: author,
        description: description,
        genre: genre,
        status: status,
        thumbnailUrl: thumbnailUrl,
        favorite: favorite,
        lastUpdate: lastUpdate,
        initialized: initialized,
        viewerFlags: viewerFlags,
        hideTitle: hideTitle,
        chapterFlags: chapterFlags,
        dateAdded: dateAdded,
        filteredScanlators: value,
        updateStrategy: updateStrategy,
        memo: memo,
      );

  /// Copies what a source returned, as J2K's `copyFrom` and iOS `MangaRecord.apply(_:)`: the url and title when
  /// not empty, optional fields only when present; status always; initialized once either was.
  MangaRecord applyingSource(SourceManga network) => MangaRecord(
        id: id,
        source: source,
        url: network.url.isNotEmpty ? network.url : url,
        title: network.title.isNotEmpty ? network.title : title,
        artist: network.artist ?? artist,
        author: network.author ?? author,
        description: network.description ?? description,
        genre: network.genres.isNotEmpty ? network.genres.join(', ') : genre,
        status: network.status.code,
        thumbnailUrl: network.thumbnailUrl ?? thumbnailUrl,
        favorite: favorite,
        lastUpdate: lastUpdate,
        initialized: initialized || network.initialized,
        viewerFlags: viewerFlags,
        hideTitle: hideTitle,
        chapterFlags: chapterFlags,
        dateAdded: dateAdded,
        filteredScanlators: filteredScanlators,
        updateStrategy: updateStrategy,
        memo: memo,
      );

  /// The genre tags, split and trimmed (iOS `SManga.genres`).
  List<String> get genres => [for (final g in (genre ?? '').split(',')) if (g.trim().isNotEmpty) g.trim()];

  /// The chapter sort, filter and display bits.
  ChapterFlags get chapterOptions => ChapterFlags(chapterFlags);
}

/// J2K's `chapter_flags` bits (`Manga.CHAPTER_*`): sort direction and key, read/downloaded/bookmarked filters, and
/// whether chapters show names or numbers. Mirrors iOS `ChapterFlags`; immutable, the setters return a new value.
class ChapterFlags {
  const ChapterFlags(this.rawValue);

  final int rawValue;

  static const sortAscendingBit = 0x00000001;
  static const sortLocalBit = 0x00001000;
  static const filterLocalBit = 0x00002000;
  static const readMask = 0x00000006;
  static const downloadedMask = 0x00000018;
  static const bookmarkedMask = 0x00000060;
  static const sortingMask = 0x00000300;
  static const displayMask = 0x00100000;

  ChapterFlags _set(int value, int mask) => ChapterFlags((rawValue & ~mask) | (value & mask));

  TriFilter _tri(int mask, int only, int exclude) {
    final v = rawValue & mask;
    if (v == only) return TriFilter.only;
    if (v == exclude) return TriFilter.exclude;
    return TriFilter.all;
  }

  ChapterFlags _setTri(TriFilter value, int mask, int only, int exclude) =>
      _set(value == TriFilter.only ? only : (value == TriFilter.exclude ? exclude : 0), mask);

  bool get sortDescending => rawValue & sortAscendingBit == 0;
  ChapterFlags withSortDescending(bool value) => _set(value ? 0 : sortAscendingBit, sortAscendingBit);

  ChapterSorting get sorting => ChapterSorting.fromBits(rawValue & sortingMask);
  ChapterFlags withSorting(ChapterSorting value) => _set(value.bits, sortingMask);

  /// Unread only ([TriFilter.only]) or read only ([TriFilter.exclude]).
  TriFilter get unreadFilter => _tri(readMask, 0x02, 0x04);
  ChapterFlags withUnreadFilter(TriFilter v) => _setTri(v, readMask, 0x02, 0x04);

  TriFilter get downloadedFilter => _tri(downloadedMask, 0x08, 0x10);
  ChapterFlags withDownloadedFilter(TriFilter v) => _setTri(v, downloadedMask, 0x08, 0x10);

  TriFilter get bookmarkedFilter => _tri(bookmarkedMask, 0x20, 0x40);
  ChapterFlags withBookmarkedFilter(TriFilter v) => _setTri(v, bookmarkedMask, 0x20, 0x40);

  /// Show chapter numbers instead of names.
  bool get displayNumber => rawValue & displayMask != 0;
  ChapterFlags withDisplayNumber(bool v) => _set(v ? displayMask : 0, displayMask);

  /// The manga uses its own sort rather than the global default.
  bool get usesLocalSort => rawValue & sortLocalBit != 0;
  ChapterFlags withLocalSort(bool v) => _set(v ? sortLocalBit : 0, sortLocalBit);

  /// The manga uses its own filters rather than the global default.
  bool get usesLocalFilter => rawValue & filterLocalBit != 0;
  ChapterFlags withLocalFilter(bool v) => _set(v ? filterLocalBit : 0, filterLocalBit);

  @override
  bool operator ==(Object other) => other is ChapterFlags && other.rawValue == rawValue;

  @override
  int get hashCode => rawValue.hashCode;
}

/// A three-way filter, as J2K's SHOW_ALL / SHOW_X / SHOW_NOT_X.
enum TriFilter { all, only, exclude }

enum ChapterSorting {
  source(0x0000),
  number(0x0100),
  uploadDate(0x0200);

  const ChapterSorting(this.bits);
  final int bits;

  static ChapterSorting fromBits(int bits) =>
      ChapterSorting.values.firstWhere((s) => s.bits == bits, orElse: () => ChapterSorting.source);
}

/// A row of `chapters`. Mirrors iOS `ChapterRecord` (J2K's `Chapter`).
class ChapterRecord {
  const ChapterRecord({
    this.id,
    required this.mangaId,
    required this.url,
    required this.name,
    this.scanlator,
    this.read = false,
    this.bookmark = false,
    this.lastPageRead = 0,
    this.pagesLeft = 0,
    this.chapterNumber = -1,
    this.sourceOrder = 0,
    this.dateFetch = 0,
    this.dateUpload = 0,
    this.memo = '{}',
  });

  static const columns = [
    '_id', 'manga_id', 'url', 'name', 'scanlator', 'read', 'bookmark', 'last_page_read', 'pages_left', //
    'chapter_number', 'source_order', 'date_fetch', 'date_upload', 'memo',
  ];

  factory ChapterRecord.fromRow(Map<String, Object?> r, [String p = '']) => ChapterRecord(
        id: _intOrNull(r['${p}_id']),
        mangaId: _int(r['${p}manga_id']),
        url: r['${p}url'] as String,
        name: r['${p}name'] as String,
        scanlator: r['${p}scanlator'] as String?,
        read: _bool(r['${p}read']),
        bookmark: _bool(r['${p}bookmark']),
        lastPageRead: _int(r['${p}last_page_read']),
        pagesLeft: _int(r['${p}pages_left']),
        chapterNumber: _double(r['${p}chapter_number']),
        sourceOrder: _int(r['${p}source_order']),
        dateFetch: _int(r['${p}date_fetch']),
        dateUpload: _int(r['${p}date_upload']),
        memo: (r['${p}memo'] as String?) ?? '{}',
      );

  final int? id;
  final int mangaId;
  final String url;
  final String name;
  final String? scanlator;
  final bool read;
  final bool bookmark;
  final int lastPageRead;
  final int pagesLeft;
  final double chapterNumber;

  /// Position in the source's list, 0 = newest.
  final int sourceOrder;
  final Millis dateFetch;
  final Millis dateUpload;
  final String memo;

  /// J2K's `isRecognizedNumber`.
  bool get isRecognizedNumber => chapterNumber >= 0;

  /// Values for [columns] after `_id`, in order.
  List<Object?> get values => [
        mangaId, url, name, scanlator, read ? 1 : 0, bookmark ? 1 : 0, lastPageRead, pagesLeft, chapterNumber, //
        sourceOrder, dateFetch, dateUpload, memo,
      ];

  ChapterRecord withId(int id) => copyWith(id: id);

  ChapterRecord copyWith({
    int? id,
    int? mangaId,
    String? url,
    String? name,
    String? scanlator,
    bool clearScanlator = false,
    bool? read,
    bool? bookmark,
    int? lastPageRead,
    int? pagesLeft,
    double? chapterNumber,
    int? sourceOrder,
    Millis? dateFetch,
    Millis? dateUpload,
    String? memo,
  }) =>
      ChapterRecord(
        id: id ?? this.id,
        mangaId: mangaId ?? this.mangaId,
        url: url ?? this.url,
        name: name ?? this.name,
        scanlator: clearScanlator ? null : (scanlator ?? this.scanlator),
        read: read ?? this.read,
        bookmark: bookmark ?? this.bookmark,
        lastPageRead: lastPageRead ?? this.lastPageRead,
        pagesLeft: pagesLeft ?? this.pagesLeft,
        chapterNumber: chapterNumber ?? this.chapterNumber,
        sourceOrder: sourceOrder ?? this.sourceOrder,
        dateFetch: dateFetch ?? this.dateFetch,
        dateUpload: dateUpload ?? this.dateUpload,
        memo: memo ?? this.memo,
      );

  /// The fields a source knows about.
  SourceChapter get sourceChapter => SourceChapter(
        url: url,
        name: name,
        dateUpload: dateUpload,
        chapterNumber: chapterNumber,
        scanlator: scanlator,
      );
}

/// A row of `categories`. Mirrors iOS `CategoryRecord`; `sync_uuid` is filled by a trigger.
class CategoryRecord {
  const CategoryRecord({
    this.id,
    required this.name,
    required this.order,
    this.flags = 0,
    this.mangaOrder = '',
    this.syncUuid,
  });

  /// J2K's default category, which is not stored.
  static const defaultId = 0;

  factory CategoryRecord.fromRow(Map<String, Object?> r) => CategoryRecord(
        id: _intOrNull(r['_id']),
        name: r['name'] as String,
        order: _int(r['sort']),
        flags: _int(r['flags']),
        mangaOrder: (r['manga_order'] as String?) ?? '',
        syncUuid: r['sync_uuid'] as String?,
      );

  final int? id;
  final String name;

  /// Position among categories (`sort` column).
  final int order;
  final int flags;

  /// Manual manga order, or a one-letter library sort code, `/`-separated as in J2K.
  final String mangaOrder;
  final String? syncUuid;
}

/// A row of `history`: when a chapter was last read and for how long in total.
class HistoryRecord {
  const HistoryRecord({this.id, required this.chapterId, required this.lastRead, this.timeRead = 0});

  static const columns = ['history_id', 'history_chapter_id', 'history_last_read', 'history_time_read'];

  factory HistoryRecord.fromRow(Map<String, Object?> r, [String p = '']) => HistoryRecord(
        id: _intOrNull(r['${p}history_id']),
        chapterId: _int(r['${p}history_chapter_id']),
        lastRead: _int(r['${p}history_last_read']),
        timeRead: _int(r['${p}history_time_read']),
      );

  final int? id;
  final int chapterId;
  final Millis lastRead;

  /// Total reading time in milliseconds.
  final Millis timeRead;
}

/// A row of `manga_sync`: a manga's entry on a tracker. Mirrors iOS `TrackRecord` (J2K's `Track`).
class TrackRecord {
  const TrackRecord({
    this.id,
    required this.mangaId,
    required this.syncId,
    required this.mediaId,
    this.libraryId,
    required this.title,
    this.lastChapterRead = 0,
    this.totalChapters = 0,
    this.status = 0,
    this.score = 0,
    this.trackingUrl = '',
    this.startDate = 0,
    this.finishDate = 0,
    this.isPrivate = false,
  });

  static const columns = [
    '_id', 'manga_id', 'sync_id', 'remote_id', 'library_id', 'title', 'last_chapter_read', 'total_chapters', //
    'status', 'score', 'remote_url', 'start_date', 'finish_date', 'private',
  ];

  factory TrackRecord.fromRow(Map<String, Object?> r) => TrackRecord(
        id: _intOrNull(r['_id']),
        mangaId: _int(r['manga_id']),
        syncId: _int(r['sync_id']),
        mediaId: _int(r['remote_id']),
        libraryId: _intOrNull(r['library_id']),
        title: (r['title'] as String?) ?? '',
        lastChapterRead: _double(r['last_chapter_read']),
        totalChapters: _int(r['total_chapters']),
        status: _int(r['status']),
        score: _double(r['score']),
        trackingUrl: (r['remote_url'] as String?) ?? '',
        startDate: _int(r['start_date']),
        finishDate: _int(r['finish_date']),
        isPrivate: _bool(r['private']),
      );

  final int? id;
  final int mangaId;

  /// Which tracker (J2K's TrackManager ids: 1 MAL, 2 AniList, 3 Kitsu, …).
  final int syncId;

  /// The entry's id on the tracker (`remote_id`).
  final int mediaId;
  final int? libraryId;
  final String title;
  final double lastChapterRead;
  final int totalChapters;
  final int status;
  final double score;
  final String trackingUrl;
  final Millis startDate;
  final Millis finishDate;
  final bool isPrivate;

  /// Values for [columns] after `_id`, in order.
  List<Object?> get values => [
        mangaId, syncId, mediaId, libraryId, title, lastChapterRead, totalChapters, status, score, trackingUrl, //
        startDate, finishDate, isPrivate ? 1 : 0,
      ];

  TrackRecord copyWith({
    int? id,
    int? mangaId,
    int? mediaId,
    int? libraryId,
    String? title,
    double? lastChapterRead,
    int? totalChapters,
    int? status,
    double? score,
    String? trackingUrl,
    Millis? startDate,
    Millis? finishDate,
    bool? isPrivate,
  }) =>
      TrackRecord(
        id: id ?? this.id,
        mangaId: mangaId ?? this.mangaId,
        syncId: syncId,
        mediaId: mediaId ?? this.mediaId,
        libraryId: libraryId ?? this.libraryId,
        title: title ?? this.title,
        lastChapterRead: lastChapterRead ?? this.lastChapterRead,
        totalChapters: totalChapters ?? this.totalChapters,
        status: status ?? this.status,
        score: score ?? this.score,
        trackingUrl: trackingUrl ?? this.trackingUrl,
        startDate: startDate ?? this.startDate,
        finishDate: finishDate ?? this.finishDate,
        isPrivate: isPrivate ?? this.isPrivate,
      );
}

/// A row of `sources`: the last known name of a source, for manga whose extension is missing.
class SourceRecord {
  const SourceRecord({required this.id, required this.name, required this.lang});

  factory SourceRecord.fromRow(Map<String, Object?> r) =>
      SourceRecord(id: _int(r['_id']), name: r['name'] as String, lang: (r['lang'] as String?) ?? '');

  final int id;
  final String name;
  final String lang;
}

/// `?, ?, ?` for [count] values.
String questionMarks(int count) => List.filled(count, '?').join(', ');

final _random = Random.secure();

/// A random lowercase UUID (v4), as iOS `UUID().uuidString.lowercased()` gives the media and novel categories'
/// `sync_uuid`.
String newSyncUuid() {
  final b = List<int>.generate(16, (_) => _random.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}
