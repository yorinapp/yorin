/// Folder sync, the novels file (iOS `MangaData/Sync/NovelSyncModels.swift`, `MangaSync/NovelSyncFile.swift`,
/// `docs/media-sync.md` "Novels"): what one device tells the others about web novels, light novels and books, in
/// `Shiori Sync/novels/<installID>.json.gz`. The media file's envelope and rules with the reading position as a
/// locator. No Flutter imports.
library;

import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:isolate';

import '../manga/sync_model.dart';
import '../media/media_sync_model.dart';

/// Cross-device identity of a novel: its source and URL (a local book: `sha256:<hex>`).
typedef NovelSyncKey = SyncMangaKey;

/// What a device needs to create a chapter it does not have yet.
class NovelSyncChapterInfo implements SyncJson {
  const NovelSyncChapterInfo({required this.name, required this.number, this.volume = '', this.dateUpload = 0});

  final String name;
  final double number;

  /// The volume name; empty when none.
  final String volume;
  final Millis dateUpload;

  @override
  Object? toJson() => {'n': name, 'no': number, if (volume.isNotEmpty) 'vo': volume, 'd': dateUpload};

  static NovelSyncChapterInfo? read(Object? j) => j is Map && j['n'] is String && j['no'] is num
      ? NovelSyncChapterInfo(
          name: j['n'] as String,
          number: jsonDouble(j['no']),
          volume: (j['vo'] as String?) ?? '',
          dateUpload: jsonInt(j['d']),
        )
      : null;
}

/// A reading position inside a chapter: the reader's opaque locator and the progress 0...1, always together.
class NovelSyncLocator implements SyncJson {
  const NovelSyncLocator([this.locator = '', this.progress = 0]);

  final String locator;
  final double progress;

  @override
  Object? toJson() => {'l': locator, 'p': progress};

  static NovelSyncLocator read(Object? j) =>
      j is Map ? NovelSyncLocator((j['l'] as String?) ?? '', jsonDouble(j['p'])) : const NovelSyncLocator();
}

/// A chapter's read state, position and history. The locator is last-writer-wins (reading again from the start lowers
/// it) and travels with the device that set it.
class NovelSyncChapter implements SyncJson {
  NovelSyncChapter(this.url);

  final String url;
  NovelSyncChapterInfo? info;

  /// Last writer wins; on a tie read beats unread.
  Stamped<bool> read = const Stamped(false);
  Stamped<bool> bookmark = const Stamped(false);
  Stamped<NovelSyncLocator> locator = const Stamped(NovelSyncLocator());
  SyncPositionDevice? locatorDevice;
  Millis lastRead = 0;
  Millis readMs = 0;
  Millis historyCleared = 0;

  bool get hasHistory => lastRead > 0 && lastRead > historyCleared;

  NovelSyncChapter clone() => NovelSyncChapter(url)
    ..info = info
    ..read = read
    ..bookmark = bookmark
    ..locator = locator
    ..locatorDevice = locatorDevice
    ..lastRead = lastRead
    ..readMs = readMs
    ..historyCleared = historyCleared;

  @override
  Object? toJson() {
    final out = <String, Object?>{'u': url};
    if (info != null) out['i'] = info!.toJson();
    putStamped(out, 'r', read, false);
    putStamped(out, 'b', bookmark, false);
    putStamped(out, 'lo', locator, const NovelSyncLocator());
    if (locatorDevice != null) out['ld'] = locatorDevice!.toJson();
    if (lastRead != 0) out['h'] = lastRead;
    if (readMs != 0) out['ht'] = readMs;
    if (historyCleared != 0) out['hc'] = historyCleared;
    return out;
  }

  static NovelSyncChapter? decode(Object? j) {
    if (j is! Map || j['u'] is! String) return null;
    return NovelSyncChapter(j['u'] as String)
      ..info = NovelSyncChapterInfo.read(j['i'])
      ..read = Stamped.decode(j['r'], (v) => v == true, false)
      ..bookmark = Stamped.decode(j['b'], (v) => v == true, false)
      ..locator = Stamped.decode(j['lo'], NovelSyncLocator.read, const NovelSyncLocator())
      ..locatorDevice = SyncPositionDevice.read(j['ld'])
      ..lastRead = jsonInt(j['h'])
      ..readMs = jsonInt(j['ht'])
      ..historyCleared = jsonInt(j['hc']);
  }
}

class NovelSyncEntry implements SyncJson {
  NovelSyncEntry(this.key);

  final NovelSyncKey key;

  /// 0 web (left out), 1 light, 2 book.
  int kind = 0;
  String title = '';
  String? author;
  String? thumbnailUrl;

  /// `novel_external_id` (anilist, mal, hardcover, openlibrary, isbn), merged as a union.
  Map<String, String> externalIds = {};

  Stamped<SyncLibraryState> library = const Stamped(SyncLibraryState(false, 0));
  Stamped<int> chapterFlags = const Stamped(0);
  Stamped<int> viewerFlags = const Stamped(0);

  /// Novel category ids (`novel_category.sync_uuid`), sorted.
  Stamped<List<String>> categories = const Stamped(<String>[]);
  List<MediaSyncTrack> tracks = [];
  List<NovelSyncChapter> chapters = [];

  NovelSyncEntry copy() => NovelSyncEntry(key)
    ..kind = kind
    ..title = title
    ..author = author
    ..thumbnailUrl = thumbnailUrl
    ..externalIds = {...externalIds}
    ..library = library
    ..chapterFlags = chapterFlags
    ..viewerFlags = viewerFlags
    ..categories = categories
    ..tracks = [...tracks]
    ..chapters = [for (final c in chapters) c.clone()];

  @override
  Object? toJson() {
    final out = <String, Object?>{
      's': key.source,
      'u': key.url,
      if (kind != 0) 'k': kind,
      't': title,
      'a': ?author,
      'th': ?thumbnailUrl,
      if (externalIds.isNotEmpty) 'ids': externalIds,
      'l': library.toJson(),
    };
    putStamped(out, 'cf', chapterFlags, 0);
    putStamped(out, 'v', viewerFlags, 0);
    putStamped(out, 'c', categories, const <String>[]);
    if (tracks.isNotEmpty) out['tr'] = [for (final t in tracks) t.toJson()];
    if (chapters.isNotEmpty) out['ch'] = [for (final c in chapters) c.toJson()];
    return out;
  }

  static List<String> _strings(Object? v) => v is List ? [for (final e in v) if (e is String) e] : <String>[];

  static NovelSyncEntry? read(Object? j) {
    if (j is! Map || j['s'] is! num || j['u'] is! String) return null;
    return NovelSyncEntry(SyncMangaKey(jsonInt(j['s']), j['u'] as String))
      ..kind = jsonInt(j['k'])
      ..title = (j['t'] as String?) ?? ''
      ..author = j['a'] as String?
      ..thumbnailUrl = j['th'] as String?
      ..externalIds = MediaSyncEntry.readIds(j['ids'])
      ..library = Stamped.decode(j['l'], SyncLibraryState.read, const SyncLibraryState(false, 0))
      ..chapterFlags = Stamped.decode(j['cf'], jsonInt, 0)
      ..viewerFlags = Stamped.decode(j['v'], jsonInt, 0)
      ..categories = Stamped.decode(j['c'], _strings, const <String>[])
      ..tracks = [if (j['tr'] is List) for (final t in j['tr'] as List) ?MediaSyncTrack.read(t)]
      ..chapters = [if (j['ch'] is List) for (final c in j['ch'] as List) ?NovelSyncChapter.decode(c)];
  }
}

class NovelSyncSnapshot implements SyncJson {
  NovelSyncSnapshot({List<SyncCategory>? categories, List<NovelSyncEntry>? novels})
    : categories = categories ?? [],
      novels = novels ?? [];

  /// Novel categories; the `sort` field is unused.
  List<SyncCategory> categories;
  List<NovelSyncEntry> novels;

  bool get isEmpty => categories.isEmpty && novels.isEmpty;

  @override
  Object? toJson() => {
    'c': [for (final c in categories) c.toJson()],
    'n': [for (final n in novels) n.toJson()],
  };

  static NovelSyncSnapshot read(Object? j) {
    if (j is! Map) return NovelSyncSnapshot();
    return NovelSyncSnapshot(
      categories: [if (j['c'] is List) for (final c in j['c'] as List) ?SyncCategory.read(c)],
      novels: [if (j['n'] is List) for (final n in j['n'] as List) ?NovelSyncEntry.read(n)],
    );
  }
}

/// `Shiori Sync/novels/<installID>.json.gz`: one device's novels snapshot and who wrote it, gzipped JSON.
class NovelSyncFile {
  NovelSyncFile({required this.device, required this.writtenAt, required this.snapshot})
    : format = formatVersion,
      minReader = minReaderVersion;

  static const formatVersion = 1;
  static const minReaderVersion = 1;

  final int format;
  final int minReader;
  final SyncDevice device;
  final Millis writtenAt;
  final NovelSyncSnapshot snapshot;

  Object? toJson() => {'fv': format, 'mr': minReader, 'd': device.toJson(), 'at': writtenAt, 's': snapshot.toJson()};

  /// The file's JSON text, before gzip.
  List<int> encodedPlain() => utf8.encode(swiftJson(toJson()));

  /// Gzipped JSON bytes, made off the main isolate.
  Future<List<int>> encoded() => Isolate.run(() => gzip.encode(encodedPlain()));

  /// Reads a file's plain JSON (the caller unzips). A newer `mr` throws [SyncNewerFormat].
  static NovelSyncFile decode(List<int> bytes) {
    final json = jsonDecode(utf8.decode(bytes));
    if (json is! Map) throw const FormatException('not a sync file');
    final device = SyncDevice.read(json['d']);
    if (device == null) throw const FormatException('not a sync file');
    if (jsonInt(json['mr'], 1) > formatVersion) throw SyncNewerFormat(device.name);
    return NovelSyncFile(
      device: device,
      writtenAt: jsonInt(json['at']),
      snapshot: NovelSyncSnapshot.read(json['s']),
    );
  }
}
