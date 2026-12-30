// Novel messages (top-level 7701, docs/media-backup-format.md "Novels"), as iOS and desktop read
// and write them (`BackupNovelModels.swift`).
import 'dart:typed_data';

import '../value.dart';
import '../wire.dart';
import 'manga.dart';
import 'media_refs.dart';
import 'track_fields.dart';

/// `BackupNovel`: a web novel, light novel or book.
class BackupNovel with BackupValue {
  BackupNovel({
    required this.source,
    required this.url,
    this.title = '',
    this.author,
    this.artist,
    this.description,
    this.genres = const [],
    this.status = 0,
    this.coverUrl,
    this.kind = 0,
    this.dateAdded = 0,
    this.favorite = true,
    this.categories = const [],
    this.chapters = const [],
    this.history = const [],
    this.tracks = const [],
    this.externalIds = const [],
    this.viewerFlags = 0,
    this.annotations = const [],
    this.pinnedAt = 0,
  });

  final int source;
  final String url;
  final String title;
  final String? author;
  final String? artist;
  final String? description;
  final List<String> genres;
  final int status;

  /// Never a local file path.
  final String? coverUrl;

  /// 0 web novel, 1 light novel, 2 book.
  final int kind;
  final int dateAdded;
  final bool favorite;

  /// Novel category `order` values, as for manga.
  final List<int> categories;
  final List<BackupNovelChapter> chapters;
  final List<BackupHistory> history;
  final List<BackupNovelTrack> tracks;
  final List<BackupExternalId> externalIds;
  final int viewerFlags;
  final List<BackupNovelAnnotation> annotations;

  /// When the novel was pinned to the top of the library (ms); 0 = not pinned.
  final int pinnedAt;

  factory BackupNovel.decode(List<int> bytes) {
    var source = 0, url = '', title = '', status = 0, kind = 0, dateAdded = 0, pinnedAt = 0;
    var viewerFlags = 0;
    String? author, artist, description, coverUrl;
    var favorite = true;
    final genres = <String>[];
    final categories = <int>[];
    final chapters = <BackupNovelChapter>[];
    final history = <BackupHistory>[];
    final tracks = <BackupNovelTrack>[];
    final externalIds = <BackupExternalId>[];
    final annotations = <BackupNovelAnnotation>[];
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
          author = r.readString();
        case 5:
          artist = r.readString();
        case 6:
          description = r.readString();
        case 7:
          genres.add(r.readString());
        case 8:
          status = r.readInt();
        case 9:
          coverUrl = r.readString();
        case 10:
          kind = r.readInt();
        case 11:
          dateAdded = r.readInt();
        case 12:
          favorite = r.readBool();
        case 13:
          categories.addAll(r.readPackedInts());
        case 14:
          chapters.add(BackupNovelChapter.decode(r.readBytes()));
        case 15:
          history.add(BackupHistory.decode(r.readBytes()));
        case 16:
          tracks.add(BackupNovelTrack.decode(r.readBytes()));
        case 17:
          externalIds.add(BackupExternalId.decode(r.readBytes()));
        case 18:
          viewerFlags = r.readInt();
        case 19:
          annotations.add(BackupNovelAnnotation.decode(r.readBytes()));
        case 7700:
          pinnedAt = r.readInt();
        default:
          r.skip();
      }
    }
    return BackupNovel(
      source: source,
      url: url,
      title: title,
      author: author,
      artist: artist,
      description: description,
      genres: genres,
      status: status,
      coverUrl: coverUrl,
      kind: kind,
      dateAdded: dateAdded,
      favorite: favorite,
      categories: categories,
      chapters: chapters,
      history: history,
      tracks: tracks,
      externalIds: externalIds,
      viewerFlags: viewerFlags,
      annotations: annotations,
      pinnedAt: pinnedAt,
    );
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeInt(1, source, always: true);
    w.writeString(2, url, always: true);
    w.writeString(3, title);
    w.writeString(4, author);
    w.writeString(5, artist);
    w.writeString(6, description);
    for (final g in genres) {
      w.writeString(7, g, always: true);
    }
    w.writeInt(8, status);
    w.writeString(9, coverUrl);
    w.writeInt(10, kind);
    w.writeInt(11, dateAdded);
    w.writeBool(12, favorite, always: true);
    for (final c in categories) {
      w.writeInt(13, c, always: true);
    }
    for (final c in chapters) {
      w.writeBytes(14, c.encode());
    }
    for (final h in history) {
      w.writeBytes(15, h.encode());
    }
    for (final t in tracks) {
      w.writeBytes(16, t.encode());
    }
    for (final x in externalIds) {
      w.writeBytes(17, x.encode());
    }
    w.writeInt(18, viewerFlags);
    for (final a in annotations) {
      w.writeBytes(19, a.encode());
    }
    if (pinnedAt > 0) w.writeInt(7700, pinnedAt, always: true);
  });

  @override
  List<Object?> get props => [
    source,
    url,
    title,
    author,
    artist,
    description,
    genres,
    status,
    coverUrl,
    kind,
    dateAdded,
    favorite,
    categories,
    chapters,
    history,
    tracks,
    externalIds,
    viewerFlags,
    annotations,
    pinnedAt,
  ];
}

/// `BackupNovelChapter`.
class BackupNovelChapter with BackupValue {
  BackupNovelChapter({
    required this.url,
    required this.name,
    this.number = -1,
    this.volume = '',
    this.read = false,
    this.bookmark = false,
    this.locator,
    this.progress = 0,
    this.dateFetch = 0,
    this.dateUpload = 0,
    this.lastRead = 0,
  });

  final String url;
  final String name;

  /// A `Float` on the wire; -1 when unknown. As on iOS, 0 isn't written and reads back as -1.
  final double number;

  /// The volume name; empty when none.
  final String volume;
  final bool read;
  final bool bookmark;

  /// Opaque, made by the shared novel reader; written as stored.
  final String? locator;

  /// 0…1 through the chapter (a `Double`).
  final double progress;
  final int dateFetch;
  final int dateUpload;
  final int lastRead;

  factory BackupNovelChapter.decode(List<int> bytes) {
    var url = '', name = '', volume = '';
    var number = -1.0, progress = 0.0;
    var read = false, bookmark = false;
    String? locator;
    var dateFetch = 0, dateUpload = 0, lastRead = 0;
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          url = r.readString();
        case 2:
          name = r.readString();
        case 3:
          number = r.readFloat();
        case 4:
          volume = r.readString();
        case 5:
          read = r.readBool();
        case 6:
          bookmark = r.readBool();
        case 7:
          locator = r.readString();
        case 8:
          progress = r.readDouble();
        case 9:
          dateFetch = r.readInt();
        case 10:
          dateUpload = r.readInt();
        case 11:
          lastRead = r.readInt();
        default:
          r.skip();
      }
    }
    return BackupNovelChapter(
      url: url,
      name: name,
      number: number,
      volume: volume,
      read: read,
      bookmark: bookmark,
      locator: locator,
      progress: progress,
      dateFetch: dateFetch,
      dateUpload: dateUpload,
      lastRead: lastRead,
    );
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeString(1, url, always: true);
    w.writeString(2, name, always: true);
    w.writeFloat(3, number);
    w.writeString(4, volume);
    w.writeBool(5, read);
    w.writeBool(6, bookmark);
    w.writeString(7, locator);
    w.writeDouble(8, progress);
    w.writeInt(9, dateFetch);
    w.writeInt(10, dateUpload);
    w.writeInt(11, lastRead);
  });

  @override
  List<Object?> get props => [
    url,
    name,
    number,
    volume,
    read,
    bookmark,
    locator,
    progress,
    dateFetch,
    dateUpload,
    lastRead,
  ];
}

/// `BackupNovelAnnotation` (`BackupNovel.19`): a bookmark with a location, or a highlight.
class BackupNovelAnnotation with BackupValue {
  BackupNovelAnnotation({
    required this.chapterUrl,
    required this.locator,
    this.kind = 0,
    this.color = 0,
    this.text = '',
    this.note = '',
    this.createdAt = 0,
    this.updatedAt = 0,
  });

  final String chapterUrl;
  final String locator;

  /// 0 bookmark, 1 highlight.
  final int kind;

  /// 0…3, an index into the reader's palette.
  final int color;
  final String text;
  final String note;
  final int createdAt;
  final int updatedAt;

  factory BackupNovelAnnotation.decode(List<int> bytes) {
    var chapterUrl = '', locator = '', text = '', note = '';
    var kind = 0, color = 0, createdAt = 0, updatedAt = 0;
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          chapterUrl = r.readString();
        case 2:
          locator = r.readString();
        case 3:
          kind = r.readInt();
        case 4:
          color = r.readInt();
        case 5:
          text = r.readString();
        case 6:
          note = r.readString();
        case 7:
          createdAt = r.readInt();
        case 8:
          updatedAt = r.readInt();
        default:
          r.skip();
      }
    }
    return BackupNovelAnnotation(
      chapterUrl: chapterUrl,
      locator: locator,
      kind: kind,
      color: color,
      text: text,
      note: note,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeString(1, chapterUrl, always: true);
    w.writeString(2, locator, always: true);
    w.writeInt(3, kind);
    w.writeInt(4, color);
    w.writeString(5, text);
    w.writeString(6, note);
    w.writeInt(7, createdAt);
    w.writeInt(8, updatedAt);
  });

  @override
  List<Object?> get props => [
    chapterUrl,
    locator,
    kind,
    color,
    text,
    note,
    createdAt,
    updatedAt,
  ];
}

/// `BackupNovelTrack`: the anime track layout with chapter names; field 3 is reserved.
class BackupNovelTrack with BackupValue {
  BackupNovelTrack({
    required this.syncId,
    this.libraryId = 0,
    this.remoteId = 0,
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

  /// MyAnimeList 1, AniList 2, Hardcover 7702, Novel Updates 7710, NovelList 7711.
  final int syncId;
  final int libraryId;
  final int remoteId;
  final String trackingUrl;
  final String title;
  final double lastChapterRead;
  final int totalChapters;
  final double score;
  final int status;
  final int startedReadingDate;
  final int finishedReadingDate;
  final bool isPrivate;

  factory BackupNovelTrack.decode(List<int> bytes) {
    final t = TrackFields.decode(bytes, readLegacyId: false);
    return BackupNovelTrack(
      syncId: t.syncId,
      libraryId: t.libraryId,
      remoteId: t.mediaId,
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
    mediaId: remoteId,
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
    remoteId,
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
