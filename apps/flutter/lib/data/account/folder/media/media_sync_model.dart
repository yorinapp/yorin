/// Folder sync, the media file (iOS `MangaData/Sync/MediaSyncModels.swift`, `MangaSync/MediaSyncFile.swift`,
/// `docs/media-sync.md`): what one device tells the others about watching (Anime, Movies & TV), every field with the
/// time it last changed, in `Shiori Sync/media/<installID>.json.gz`. The files are byte-compatible with the native
/// apps' (same keys, sorted, defaults left out), which `contracts/fixtures/folder-sync/ios-media.json` checks.
/// No Flutter imports.
library;

import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:isolate';

import '../manga/sync_model.dart';

/// Cross-device identity of a media entry: its source and URL.
typedef MediaSyncKey = SyncMangaKey;

/// What a device needs to create an episode it does not have yet, so its state lands straight away.
class MediaSyncEpisodeInfo implements SyncJson {
  const MediaSyncEpisodeInfo({
    required this.name,
    required this.number,
    this.season = -1,
    this.sourceOrder = 0,
    this.dateUpload = 0,
  });

  final String name;
  final double number;
  final double season;
  final int sourceOrder;
  final Millis dateUpload;

  @override
  Object? toJson() => {'n': name, 'e': number, 's': season, 'o': sourceOrder, 'd': dateUpload};

  static MediaSyncEpisodeInfo? read(Object? j) => j is Map && j['n'] is String && j['e'] is num
      ? MediaSyncEpisodeInfo(
          name: j['n'] as String,
          number: jsonDouble(j['e']),
          season: j['s'] is num ? jsonDouble(j['s']) : -1,
          sourceOrder: jsonInt(j['o']),
          dateUpload: jsonInt(j['d']),
        )
      : null;
}

/// An episode's watch state and history. The position is last-writer-wins and travels with the device that set it.
class MediaSyncEpisode implements SyncJson {
  MediaSyncEpisode(this.url);

  final String url;
  MediaSyncEpisodeInfo? info;

  /// Last writer wins; on a tie seen beats unseen.
  Stamped<bool> seen = const Stamped(false);
  Stamped<bool> bookmark = const Stamped(false);

  /// Milliseconds into the episode.
  Stamped<int> position = const Stamped(0);
  SyncPositionDevice? positionDevice;

  /// Episode length in milliseconds, the largest any device measured (0 unknown).
  Millis durationMs = 0;
  Millis lastSeen = 0;
  Millis watchMs = 0;
  Millis historyCleared = 0;

  /// The history the merged values leave: none if it was cleared after the last watch.
  bool get hasHistory => lastSeen > 0 && lastSeen > historyCleared;

  MediaSyncEpisode clone() => MediaSyncEpisode(url)
    ..info = info
    ..seen = seen
    ..bookmark = bookmark
    ..position = position
    ..positionDevice = positionDevice
    ..durationMs = durationMs
    ..lastSeen = lastSeen
    ..watchMs = watchMs
    ..historyCleared = historyCleared;

  @override
  Object? toJson() {
    final out = <String, Object?>{'u': url};
    if (info != null) out['i'] = info!.toJson();
    putStamped(out, 'w', seen, false);
    putStamped(out, 'b', bookmark, false);
    putStamped(out, 'p', position, 0);
    if (positionDevice != null) out['pd'] = positionDevice!.toJson();
    if (durationMs != 0) out['du'] = durationMs;
    if (lastSeen != 0) out['h'] = lastSeen;
    if (watchMs != 0) out['ht'] = watchMs;
    if (historyCleared != 0) out['hc'] = historyCleared;
    return out;
  }

  static MediaSyncEpisode? read(Object? j) {
    if (j is! Map || j['u'] is! String) return null;
    return MediaSyncEpisode(j['u'] as String)
      ..info = MediaSyncEpisodeInfo.read(j['i'])
      ..seen = Stamped.decode(j['w'], (v) => v == true, false)
      ..bookmark = Stamped.decode(j['b'], (v) => v == true, false)
      ..position = Stamped.decode(j['p'], jsonInt, 0)
      ..positionDevice = SyncPositionDevice.read(j['pd'])
      ..durationMs = jsonInt(j['du'])
      ..lastSeen = jsonInt(j['h'])
      ..watchMs = jsonInt(j['ht'])
      ..historyCleared = jsonInt(j['hc']);
  }
}

/// Which entry on a tracker; tokens never leave the device. Used by the novels file too.
class MediaSyncTrackLink implements SyncJson {
  const MediaSyncTrackLink({
    required this.remoteId,
    this.libraryId,
    required this.title,
    this.url = '',
    this.total = 0,
    this.isPrivate = false,
  });

  final int remoteId;
  final int? libraryId;
  final String title;
  final String url;

  /// Total episodes (media) or chapters (novels).
  final int total;
  final bool isPrivate;

  @override
  Object? toJson() => {'r': remoteId, 'l': ?libraryId, 't': title, 'u': url, 'n': total, 'p': isPrivate};

  static MediaSyncTrackLink read(Object? j) => j is Map
      ? MediaSyncTrackLink(
          remoteId: jsonInt(j['r']),
          libraryId: (j['l'] as num?)?.toInt(),
          title: (j['t'] as String?) ?? '',
          url: (j['u'] as String?) ?? '',
          total: jsonInt(j['n']),
          isPrivate: j['p'] == true,
        )
      : const MediaSyncTrackLink(remoteId: 0, title: '');
}

/// A tracker entry (`media_track`, `novel_track`), by tracker id.
class MediaSyncTrack implements SyncJson {
  const MediaSyncTrack({
    required this.trackerId,
    required this.link,
    this.status = const Stamped(0),
    this.score = const Stamped(0.0),
    this.progress = const Stamped(0.0),
    this.dates = const Stamped(<int>[0, 0]),
    this.deleted = const Stamped(false),
  });

  final int trackerId;
  final Stamped<MediaSyncTrackLink> link;
  final Stamped<int> status;
  final Stamped<double> score;
  final Stamped<double> progress;

  /// Start and finish dates in milliseconds, as `[start, finish]`.
  final Stamped<List<int>> dates;
  final Stamped<bool> deleted;

  @override
  Object? toJson() => {
    'id': trackerId,
    'l': link.toJson(),
    's': status.toJson(),
    'sc': score.toJson(),
    'p': progress.toJson(),
    'd': dates.toJson(),
    'x': deleted.toJson(),
  };

  static List<int> _dates(Object? v) => v is List ? [for (final e in v) jsonInt(e)] : <int>[0, 0];

  static MediaSyncTrack? read(Object? j) {
    if (j is! Map || j['id'] is! num) return null;
    return MediaSyncTrack(
      trackerId: jsonInt(j['id']),
      link: Stamped.decode(j['l'], MediaSyncTrackLink.read, const MediaSyncTrackLink(remoteId: 0, title: '')),
      status: Stamped.decode(j['s'], jsonInt, 0),
      score: Stamped.decode(j['sc'], jsonDouble, 0.0),
      progress: Stamped.decode(j['p'], jsonDouble, 0.0),
      dates: Stamped.decode(j['d'], _dates, const <int>[0, 0]),
      deleted: Stamped.decode(j['x'], (v) => v == true, false),
    );
  }
}

class MediaSyncEntry implements SyncJson {
  MediaSyncEntry(this.key);

  final MediaSyncKey key;

  /// 0 anime (left out), 1 TV, 2 movie, 3 other.
  int kind = 0;
  String title = '';
  String? thumbnailUrl;
  String? backgroundUrl;
  int? year;

  /// `media_external_id` (mal, anilist, imdb, tmdb, ...), merged as a union.
  Map<String, String> externalIds = {};

  Stamped<SyncLibraryState> library = const Stamped(SyncLibraryState(false, 0));
  Stamped<int> episodeFlags = const Stamped(0);
  Stamped<int> viewerFlags = const Stamped(0);

  /// Media category ids (`media_category.sync_uuid`), sorted.
  Stamped<List<String>> categories = const Stamped(<String>[]);
  List<MediaSyncTrack> tracks = [];
  List<MediaSyncEpisode> episodes = [];

  MediaSyncEntry copy() => MediaSyncEntry(key)
    ..kind = kind
    ..title = title
    ..thumbnailUrl = thumbnailUrl
    ..backgroundUrl = backgroundUrl
    ..year = year
    ..externalIds = {...externalIds}
    ..library = library
    ..episodeFlags = episodeFlags
    ..viewerFlags = viewerFlags
    ..categories = categories
    ..tracks = [...tracks]
    ..episodes = [for (final e in episodes) e.clone()];

  @override
  Object? toJson() {
    final out = <String, Object?>{
      's': key.source,
      'u': key.url,
      if (kind != 0) 'k': kind,
      't': title,
      'th': ?thumbnailUrl,
      'bg': ?backgroundUrl,
      'y': ?year,
      if (externalIds.isNotEmpty) 'ids': externalIds,
      'l': library.toJson(),
    };
    putStamped(out, 'ef', episodeFlags, 0);
    putStamped(out, 'v', viewerFlags, 0);
    putStamped(out, 'c', categories, const <String>[]);
    if (tracks.isNotEmpty) out['tr'] = [for (final t in tracks) t.toJson()];
    if (episodes.isNotEmpty) out['ep'] = [for (final e in episodes) e.toJson()];
    return out;
  }

  static List<String> _strings(Object? v) => v is List ? [for (final e in v) if (e is String) e] : <String>[];

  static Map<String, String> readIds(Object? j) =>
      j is Map ? {for (final e in j.entries) if (e.key is String && e.value is String) e.key as String: e.value as String} : {};

  static MediaSyncEntry? read(Object? j) {
    if (j is! Map || j['s'] is! num || j['u'] is! String) return null;
    return MediaSyncEntry(SyncMangaKey(jsonInt(j['s']), j['u'] as String))
      ..kind = jsonInt(j['k'])
      ..title = (j['t'] as String?) ?? ''
      ..thumbnailUrl = j['th'] as String?
      ..backgroundUrl = j['bg'] as String?
      ..year = (j['y'] as num?)?.toInt()
      ..externalIds = readIds(j['ids'])
      ..library = Stamped.decode(j['l'], SyncLibraryState.read, const SyncLibraryState(false, 0))
      ..episodeFlags = Stamped.decode(j['ef'], jsonInt, 0)
      ..viewerFlags = Stamped.decode(j['v'], jsonInt, 0)
      ..categories = Stamped.decode(j['c'], _strings, const <String>[])
      ..tracks = [if (j['tr'] is List) for (final t in j['tr'] as List) ?MediaSyncTrack.read(t)]
      ..episodes = [if (j['ep'] is List) for (final e in j['ep'] as List) ?MediaSyncEpisode.read(e)];
  }
}

class MediaSyncSnapshot implements SyncJson {
  MediaSyncSnapshot({List<SyncCategory>? categories, List<MediaSyncEntry>? media})
    : categories = categories ?? [],
      media = media ?? [];

  /// Media categories; the `sort` field is unused.
  List<SyncCategory> categories;
  List<MediaSyncEntry> media;

  bool get isEmpty => categories.isEmpty && media.isEmpty;

  @override
  Object? toJson() => {
    'c': [for (final c in categories) c.toJson()],
    'm': [for (final m in media) m.toJson()],
  };

  static MediaSyncSnapshot read(Object? j) {
    if (j is! Map) return MediaSyncSnapshot();
    return MediaSyncSnapshot(
      categories: [if (j['c'] is List) for (final c in j['c'] as List) ?SyncCategory.read(c)],
      media: [if (j['m'] is List) for (final m in j['m'] as List) ?MediaSyncEntry.read(m)],
    );
  }
}

/// `Shiori Sync/media/<installID>.json.gz`: one device's media snapshot and who wrote it, gzipped JSON.
///
/// `fv` is the version that wrote the file, `mr` the oldest reader that understands it.
class MediaSyncFile {
  MediaSyncFile({required this.device, required this.writtenAt, required this.snapshot})
    : format = formatVersion,
      minReader = minReaderVersion;

  static const formatVersion = 1;
  static const minReaderVersion = 1;

  final int format;
  final int minReader;
  final SyncDevice device;
  final Millis writtenAt;
  final MediaSyncSnapshot snapshot;

  Object? toJson() => {'fv': format, 'mr': minReader, 'd': device.toJson(), 'at': writtenAt, 's': snapshot.toJson()};

  /// The file's JSON text, before gzip.
  List<int> encodedPlain() => utf8.encode(swiftJson(toJson()));

  /// Gzipped JSON bytes, made off the main isolate.
  Future<List<int>> encoded() => Isolate.run(() => gzip.encode(encodedPlain()));

  /// Reads a file's plain JSON (the caller unzips). A newer `mr` throws [SyncNewerFormat].
  static MediaSyncFile decode(List<int> bytes) {
    final json = jsonDecode(utf8.decode(bytes));
    if (json is! Map) throw const FormatException('not a sync file');
    final device = SyncDevice.read(json['d']);
    if (device == null) throw const FormatException('not a sync file');
    if (jsonInt(json['mr'], 1) > formatVersion) throw SyncNewerFormat(device.name);
    return MediaSyncFile(
      device: device,
      writtenAt: jsonInt(json['at']),
      snapshot: MediaSyncSnapshot.read(json['s']),
    );
  }
}
