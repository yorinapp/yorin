// Tachiyomi's manga messages (J2K/Mihon `data/backup/models/*.kt`), as iOS reads and writes them
// (`BackupModels.swift`). Fields declared without a default in Kotlin are always written.
import 'dart:typed_data';

import '../../../domain/library_pins.dart';
import '../value.dart';
import '../wire.dart';
import 'track_fields.dart';

/// `BackupManga` (top-level 1).
class BackupManga with BackupValue {
  BackupManga({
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
    this.chapters = const [],
    this.categories = const [],
    this.tracking = const [],
    this.favorite = true,
    this.chapterFlags = 0,
    this.viewerFlags,
    this.history = const [],
    this.updateStrategy = 0,
    this.favoriteModifiedAt,
    this.excludedScanlators = const [],
    this.notes = '',
    this.initialized = false,
    this.nextUpdate = 0,
    this.pinnedAt = 0,
  });

  final int source;
  final String url;
  final String title;
  final String? artist;
  final String? author;
  final String? description;
  final List<String> genre;
  final int status;
  final String? thumbnailUrl;
  final int dateAdded;
  final List<BackupChapter> chapters;

  /// Category `order` values, as J2K stores them.
  final List<int> categories;
  final List<BackupTracking> tracking;
  final bool favorite;
  final int chapterFlags;

  /// Field 103; old backups only have field 14 (`viewer`), read into this when 103 is absent.
  final int? viewerFlags;
  final List<BackupHistory> history;
  final int updateStrategy;

  /// Mihon's 107, 110, 111 and 113: passed through, written only when set.
  final int? favoriteModifiedAt;
  final List<String> excludedScanlators;
  final String notes;
  final bool initialized;
  final int nextUpdate;

  /// Yorin's 7700: when the manga was pinned to the top of the library (ms); 0 = not pinned.
  final int pinnedAt;

  factory BackupManga.decode(List<int> bytes) {
    var source = 0, url = '', title = '', status = 0, dateAdded = 0;
    String? artist, author, description, thumbnailUrl;
    final genre = <String>[], scanlators = <String>[];
    final chapters = <BackupChapter>[];
    final categories = <int>[];
    final tracking = <BackupTracking>[];
    final history = <BackupHistory>[];
    var favorite = true, initialized = false;
    var chapterFlags = 0, legacyViewer = 0, updateStrategy = 0, nextUpdate = 0, pinnedAt = 0;
    int? viewerFlags, favoriteModifiedAt;
    var notes = '';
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
        case 14:
          legacyViewer = r.readInt();
        case 16:
          chapters.add(BackupChapter.decode(r.readBytes()));
        case 17:
          categories.addAll(r.readPackedInts());
        case 18:
          tracking.add(BackupTracking.decode(r.readBytes()));
        case 100:
          favorite = r.readBool();
        case 101:
          chapterFlags = r.readInt();
        // 102 is the old history list, with fields 0/1/2.
        case 102:
          history.add(BackupHistory.decode(r.readBytes(), urlField: 0));
        case 103:
          viewerFlags = r.readInt();
        case 104:
          history.add(BackupHistory.decode(r.readBytes()));
        case 105:
          updateStrategy = r.readInt();
        case 107:
          favoriteModifiedAt = r.readInt();
        case 108:
          scanlators.add(r.readString());
        case 110:
          notes = r.readString();
        case 111:
          initialized = r.readBool();
        case 113:
          nextUpdate = r.readInt();
        case 7700:
          pinnedAt = r.readInt();
        default:
          r.skip();
      }
    }
    if (viewerFlags == null && legacyViewer != 0) viewerFlags = legacyViewer;
    return BackupManga(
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
      chapters: chapters,
      categories: categories,
      tracking: tracking,
      favorite: favorite,
      chapterFlags: chapterFlags,
      viewerFlags: viewerFlags,
      history: history,
      updateStrategy: updateStrategy,
      favoriteModifiedAt: favoriteModifiedAt,
      excludedScanlators: scanlators,
      notes: notes,
      initialized: initialized,
      nextUpdate: nextUpdate,
      pinnedAt: pinnedAt,
    );
  }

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
    for (final c in chapters) {
      w.writeBytes(16, c.encode());
    }
    for (final c in categories) {
      w.writeInt(17, c, always: true);
    }
    for (final t in tracking) {
      w.writeBytes(18, t.encode());
    }
    w.writeBool(100, favorite, always: true);
    w.writeInt(101, chapterFlags);
    if (viewerFlags != null) w.writeInt(103, viewerFlags!, always: true);
    for (final h in history) {
      w.writeBytes(104, h.encode());
    }
    w.writeInt(105, updateStrategy);
    if (favoriteModifiedAt != null) {
      w.writeInt(107, favoriteModifiedAt!, always: true);
    }
    for (final s in excludedScanlators) {
      w.writeString(108, s, always: true);
    }
    w.writeString(110, notes);
    w.writeBool(111, initialized);
    w.writeInt(113, nextUpdate);
    // Not written when unpinned, so an unpinned manga keeps its pre-pin bytes.
    if (pinnedAt > 0) w.writeInt(7700, pinnedAt, always: true);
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
    chapters,
    categories,
    tracking,
    favorite,
    chapterFlags,
    viewerFlags,
    history,
    updateStrategy,
    favoriteModifiedAt,
    excludedScanlators,
    notes,
    initialized,
    nextUpdate,
    pinnedAt,
  ];
}

/// `BackupChapter`.
class BackupChapter with BackupValue {
  BackupChapter({
    required this.url,
    required this.name,
    this.scanlator,
    this.read = false,
    this.bookmark = false,
    this.lastPageRead = 0,
    this.dateFetch = 0,
    this.dateUpload = 0,
    this.chapterNumber = 0,
    this.sourceOrder = 0,
    this.pagesLeft = 0,
  });

  final String url;
  final String name;
  final String? scanlator;
  final bool read;
  final bool bookmark;
  final int lastPageRead;
  final int dateFetch;
  final int dateUpload;

  /// A `Float` on the wire.
  final double chapterNumber;
  final int sourceOrder;

  /// J2K's field 800.
  final int pagesLeft;

  factory BackupChapter.decode(List<int> bytes) {
    var url = '', name = '';
    String? scanlator;
    var read = false, bookmark = false;
    var lastPageRead = 0,
        dateFetch = 0,
        dateUpload = 0,
        sourceOrder = 0,
        pagesLeft = 0;
    var number = 0.0;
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
          read = r.readBool();
        case 5:
          bookmark = r.readBool();
        case 6:
          lastPageRead = r.readInt();
        case 7:
          dateFetch = r.readInt();
        case 8:
          dateUpload = r.readInt();
        case 9:
          number = r.readFloat();
        case 10:
          sourceOrder = r.readInt();
        case 800:
          pagesLeft = r.readInt();
        default:
          r.skip();
      }
    }
    return BackupChapter(
      url: url,
      name: name,
      scanlator: scanlator,
      read: read,
      bookmark: bookmark,
      lastPageRead: lastPageRead,
      dateFetch: dateFetch,
      dateUpload: dateUpload,
      chapterNumber: number,
      sourceOrder: sourceOrder,
      pagesLeft: pagesLeft,
    );
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeString(1, url, always: true);
    w.writeString(2, name, always: true);
    w.writeString(3, scanlator);
    w.writeBool(4, read);
    w.writeBool(5, bookmark);
    w.writeInt(6, lastPageRead);
    w.writeInt(7, dateFetch);
    w.writeInt(8, dateUpload);
    w.writeFloat(9, chapterNumber);
    w.writeInt(10, sourceOrder);
    w.writeInt(800, pagesLeft);
  });

  @override
  List<Object?> get props => [
    url,
    name,
    scanlator,
    read,
    bookmark,
    lastPageRead,
    dateFetch,
    dateUpload,
    chapterNumber,
    sourceOrder,
    pagesLeft,
  ];
}

/// `BackupCategory`: manga (2), anime (502) and novel (7702) categories.
class BackupCategory with BackupValue {
  BackupCategory({
    required this.name,
    this.order = 0,
    this.flags = 0,
    this.id = 0,
    this.section,
  });

  final String name;
  final int order;
  final int flags;

  /// The category's id in the app that wrote it (field 3). Always read; written only for anime
  /// and novel categories, so manga categories keep their bytes.
  final int id;

  /// Yorin's 7700: the library a media category belongs to, `anime` or `movies`; null = shared. Written only with
  /// `includeSection` (media categories), so manga and novel categories never carry it.
  final String? section;

  factory BackupCategory.decode(List<int> bytes) {
    var name = '';
    var order = 0, flags = 0, id = 0;
    String? section;
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          name = r.readString();
        case 2:
          order = r.readInt();
        case 3:
          id = r.readInt();
        case 100:
          flags = r.readInt();
        case 7700:
          section = r.readString();
        default:
          r.skip();
      }
    }
    return BackupCategory(name: name, order: order, flags: flags, id: id, section: section);
  }

  Uint8List encode({bool includeId = false, bool includeSection = false}) => encodeMessage((w) {
    w.writeString(1, name, always: true);
    w.writeInt(2, order);
    if (includeId) w.writeInt(3, id);
    w.writeInt(100, flags);
    final own = includeSection ? MediaCategorySection.parse(section) : null;
    if (own != null) w.writeString(7700, own.name, always: true);
  });

  @override
  List<Object?> get props => [name, order, flags, id, section];
}

/// `BackupHistory` (manga 104), also anime and novel history: 1 url, 2 last read, 3 duration (ms).
class BackupHistory with BackupValue {
  BackupHistory({
    required this.url,
    required this.lastRead,
    this.readDuration = 0,
  });

  final String url;
  final int lastRead;
  final int readDuration;

  /// [urlField] is 0 for the old history list (manga 102), whose fields are 0/1/2.
  factory BackupHistory.decode(List<int> bytes, {int urlField = 1}) {
    var url = '';
    var lastRead = 0, duration = 0;
    final r = ProtoReader(bytes);
    while (r.next()) {
      final f = r.field;
      if (f == urlField) {
        url = r.readString();
      } else if (f == urlField + 1) {
        lastRead = r.readInt();
      } else if (f == urlField + 2) {
        duration = r.readInt();
      } else {
        r.skip();
      }
    }
    return BackupHistory(url: url, lastRead: lastRead, readDuration: duration);
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeString(1, url, always: true);
    w.writeInt(2, lastRead, always: true);
    w.writeInt(3, readDuration);
  });

  @override
  List<Object?> get props => [url, lastRead, readDuration];
}

/// `BackupTracking` (manga).
class BackupTracking with BackupValue {
  BackupTracking({
    required this.syncId,
    this.libraryId = 0,
    this.mediaId = 0,
    this.trackingUrl = '',
    this.title = '',
    this.lastChapterRead = 0,
    this.totalChapters = 0,
    this.score = 0,
    this.status = 0,
    this.startedReadingDate = 0,
    this.finishedReadingDate = 0,
    this.isPrivate = false,
  });

  final int syncId;
  final int libraryId;

  /// Field 100; old backups only have the 32-bit id in field 3, read into this.
  final int mediaId;
  final String trackingUrl;
  final String title;
  final double lastChapterRead;
  final int totalChapters;
  final double score;
  final int status;
  final int startedReadingDate;
  final int finishedReadingDate;
  final bool isPrivate;

  factory BackupTracking.decode(List<int> bytes) {
    final t = TrackFields.decode(bytes);
    return BackupTracking(
      syncId: t.syncId,
      libraryId: t.libraryId,
      mediaId: t.mediaId,
      trackingUrl: t.trackingUrl,
      title: t.title,
      lastChapterRead: t.last,
      totalChapters: t.total,
      score: t.score,
      status: t.status,
      startedReadingDate: t.started,
      finishedReadingDate: t.finished,
      isPrivate: t.isPrivate,
    );
  }

  Uint8List encode() => TrackFields(
    syncId: syncId,
    libraryId: libraryId,
    mediaId: mediaId,
    trackingUrl: trackingUrl,
    title: title,
    last: lastChapterRead,
    total: totalChapters,
    score: score,
    status: status,
    started: startedReadingDate,
    finished: finishedReadingDate,
    isPrivate: isPrivate,
  ).encode();

  @override
  List<Object?> get props => [
    syncId,
    libraryId,
    mediaId,
    trackingUrl,
    title,
    lastChapterRead,
    totalChapters,
    score,
    status,
    startedReadingDate,
    finishedReadingDate,
    isPrivate,
  ];
}
