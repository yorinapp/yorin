/// Folder sync format 3, the model and its JSON (iOS `MangaData/Sync/SyncModels.swift`, `SyncCoding.swift`,
/// `SyncExtras.swift`; desktop `crates/yorin-sync`): what one device tells the others, every field with the time it
/// last changed. The files are byte-compatible with the native apps' (same keys, sorted, defaults left out), which
/// `contracts/fixtures/folder-sync` checks. No Flutter imports.
library;

import 'dart:convert';

typedef Millis = int;

/// Anything that turns itself into JSON values.
abstract interface class SyncJson {
  Object? toJson();
}

Object? _jsonOf(Object? value) => switch (value) {
  SyncJson() => value.toJson(),
  List() => [for (final e in value) _jsonOf(e)],
  _ => value,
};

/// The text Swift's `JSONEncoder` (`.sortedKeys`, `.withoutEscapingSlashes`) makes of [value]: keys sorted, no space,
/// whole doubles without a fraction.
String swiftJson(Object? value) {
  final out = StringBuffer();
  _write(out, _jsonOf(value));
  return out.toString();
}

void _write(StringBuffer out, Object? v) {
  switch (v) {
    case null:
      out.write('null');
    case bool():
      out.write(v ? 'true' : 'false');
    case int():
      out.write(v);
    case double():
      if (v.isFinite && v == v.truncateToDouble() && v.abs() < 1e15) {
        out.write(v.toInt());
      } else {
        out.write(v);
      }
    case String():
      out.write(jsonEncode(v));
    case List():
      out.write('[');
      for (var i = 0; i < v.length; i++) {
        if (i > 0) out.write(',');
        _write(out, v[i]);
      }
      out.write(']');
    case Map():
      final keys = v.keys.cast<String>().toList()..sort();
      out.write('{');
      for (var i = 0; i < keys.length; i++) {
        if (i > 0) out.write(',');
        out.write(jsonEncode(keys[i]));
        out.write(':');
        _write(out, v[keys[i]]);
      }
      out.write('}');
    default:
      throw ArgumentError('not JSON: $v');
  }
}

int _int(Object? v, [int fallback = 0]) => v is num ? v.toInt() : fallback;
double _double(Object? v) => v is num ? v.toDouble() : 0;

/// A value and when it last changed, in milliseconds (0: never since sync was set up; loses to any real change).
/// Encoded as `[value, time]`.
class Stamped<T> implements SyncJson {
  const Stamped(this.value, [this.at = 0]);

  final T value;
  final Millis at;

  /// The JSON of the value, which is what equality and ties are decided on.
  String get canonical => swiftJson(value);

  @override
  Object? toJson() => [_jsonOf(value), at];

  /// Last writer wins; a tie goes to the larger value (the same pick on every device).
  Stamped<T> merged(Stamped<T> other) {
    if (at != other.at) return at > other.at ? this : other;
    if (canonical == other.canonical) return this;
    return _winsTie(value, other.value) ? this : other;
  }

  Stamped<T> withValue(T value) => Stamped(value, at);

  static Stamped<T> decode<T>(Object? json, T Function(Object?) read, T fallback) {
    if (json is List && json.length >= 2) return Stamped(read(json[0]), _int(json[1]));
    return Stamped(fallback);
  }
}

bool _winsTie(Object? mine, Object? theirs) {
  if (mine is SyncLibraryState && theirs is SyncLibraryState) return mine.winsTie(theirs);
  return swiftJson([mine]).compareTo(swiftJson([theirs])) > 0;
}

/// A sync entry is left out of a file while it holds [defaultValue] and never changed.
void _putStamped<T>(Map<String, Object?> out, String key, Stamped<T> s, T defaultValue) {
  if (s.at == 0 && swiftJson(s.value) == swiftJson(defaultValue)) return;
  out[key] = s.toJson();
}

/// [_putStamped], for the media and novels files.
void putStamped<T>(Map<String, Object?> out, String key, Stamped<T> s, T defaultValue) =>
    _putStamped(out, key, s, defaultValue);

/// A JSON number as an int / double (0 when it is not one), for the media and novels files.
int jsonInt(Object? v, [int fallback = 0]) => _int(v, fallback);
double jsonDouble(Object? v) => _double(v);

/// Cross-device identity of a manga: its source and URL.
class SyncMangaKey implements Comparable<SyncMangaKey> {
  const SyncMangaKey(this.source, this.url);

  final int source;
  final String url;

  /// As `sync_changes.key` stores it.
  String get stored => '$source\n$url';

  @override
  int compareTo(SyncMangaKey other) {
    final c = source.compareTo(other.source);
    return c != 0 ? c : url.compareTo(other.url);
  }

  @override
  bool operator ==(Object other) => other is SyncMangaKey && other.source == source && other.url == url;

  @override
  int get hashCode => Object.hash(source, url);

  static SyncMangaKey? parse(String key) {
    final split = key.indexOf('\n');
    if (split < 0) return null;
    final source = int.tryParse(key.substring(0, split));
    return source == null ? null : SyncMangaKey(source, key.substring(split + 1));
  }
}

/// Library membership; a removal is `favorite == false` with a newer time.
class SyncLibraryState implements SyncJson {
  const SyncLibraryState(this.favorite, this.dateAdded);

  final bool favorite;
  final Millis dateAdded;

  /// In the library beats not in it, then the later date.
  bool winsTie(SyncLibraryState other) => favorite != other.favorite ? favorite : dateAdded > other.dateAdded;

  @override
  Object? toJson() => {'f': favorite, 'a': dateAdded};

  static SyncLibraryState read(Object? j) =>
      j is Map ? SyncLibraryState(j['f'] == true, _int(j['a'])) : const SyncLibraryState(false, 0);
}

/// The user's edits to a manga's details (`manga_custom_info`), without the source's values.
class SyncCustomInfo implements SyncJson {
  const SyncCustomInfo({this.title, this.author, this.artist, this.description, this.genre, this.status});

  final String? title;
  final String? author;
  final String? artist;
  final String? description;
  final String? genre;
  final int? status;

  @override
  Object? toJson() => {
    't': ?title,
    'au': ?author,
    'ar': ?artist,
    'd': ?description,
    'g': ?genre,
    's': ?status,
  };

  static SyncCustomInfo? read(Object? j) => j is Map
      ? SyncCustomInfo(
          title: j['t'] as String?,
          author: j['au'] as String?,
          artist: j['ar'] as String?,
          description: j['d'] as String?,
          genre: j['g'] as String?,
          status: (j['s'] as num?)?.toInt(),
        )
      : null;

  bool sameAs(SyncCustomInfo? other) => other != null && swiftJson(this) == swiftJson(other);
}

/// Which entry on a tracker; tokens never leave the device.
class SyncTrackLink implements SyncJson {
  const SyncTrackLink({
    required this.mediaId,
    this.libraryId,
    required this.title,
    this.url = '',
    this.totalChapters = 0,
    this.isPrivate = false,
  });

  final int mediaId;
  final int? libraryId;
  final String title;
  final String url;
  final int totalChapters;
  final bool isPrivate;

  @override
  Object? toJson() => {'m': mediaId, 'l': ?libraryId, 't': title, 'u': url, 'n': totalChapters, 'p': isPrivate};

  static SyncTrackLink read(Object? j) => j is Map
      ? SyncTrackLink(
          mediaId: _int(j['m']),
          libraryId: (j['l'] as num?)?.toInt(),
          title: (j['t'] as String?) ?? '',
          url: (j['u'] as String?) ?? '',
          totalChapters: _int(j['n']),
          isPrivate: j['p'] == true,
        )
      : const SyncTrackLink(mediaId: 0, title: '');
}

class SyncTrack implements SyncJson {
  const SyncTrack({
    required this.syncId,
    required this.link,
    this.status = const Stamped(0),
    this.score = const Stamped(0.0),
    this.progress = const Stamped(0.0),
    this.deleted = const Stamped(false),
  });

  final int syncId;
  final Stamped<SyncTrackLink> link;
  final Stamped<int> status;
  final Stamped<double> score;
  final Stamped<double> progress;
  final Stamped<bool> deleted;

  @override
  Object? toJson() => {
    'id': syncId,
    'l': link.toJson(),
    's': status.toJson(),
    'sc': score.toJson(),
    'p': progress.toJson(),
    'x': deleted.toJson(),
  };

  static SyncTrack? read(Object? j) {
    if (j is! Map || j['id'] is! num) return null;
    return SyncTrack(
      syncId: _int(j['id']),
      link: Stamped.decode(j['l'], SyncTrackLink.read, const SyncTrackLink(mediaId: 0, title: '')),
      status: Stamped.decode(j['s'], _int, 0),
      score: Stamped.decode(j['sc'], _double, 0.0),
      progress: Stamped.decode(j['p'], _double, 0.0),
      deleted: Stamped.decode(j['x'], (v) => v == true, false),
    );
  }
}

class SyncCategory implements SyncJson {
  const SyncCategory({
    required this.id,
    required this.name,
    this.order = const Stamped(0),
    this.flags = const Stamped(0),
    this.sort = const Stamped(''),
    this.deleted = const Stamped(false),
  });

  final String id;
  final Stamped<String> name;
  final Stamped<int> order;
  final Stamped<int> flags;

  /// The category's own manga sort: J2K's one-letter code in `manga_order`, or "" for the library sort.
  final Stamped<String> sort;
  final Stamped<bool> deleted;

  /// What a category's `manga_order` syncs as: a sort code, or "" for anything else (a manual order).
  static String syncedSort(String mangaOrder) => mangaOrder.length == 1 ? mangaOrder : '';

  @override
  Object? toJson() {
    final out = <String, Object?>{
      'id': id,
      'n': name.toJson(),
      'o': order.toJson(),
      'f': flags.toJson(),
      'x': deleted.toJson(),
    };
    _putStamped(out, 'so', sort, '');
    return out;
  }

  static SyncCategory? read(Object? j) {
    if (j is! Map || j['id'] is! String) return null;
    return SyncCategory(
      id: j['id'] as String,
      name: Stamped.decode(j['n'], (v) => v is String ? v : '', ''),
      order: Stamped.decode(j['o'], _int, 0),
      flags: Stamped.decode(j['f'], _int, 0),
      sort: Stamped.decode(j['so'], (v) => v is String ? v : '', ''),
      deleted: Stamped.decode(j['x'], (v) => v == true, false),
    );
  }
}

/// The device a chapter's reading position was last set on.
class SyncPositionDevice implements SyncJson {
  const SyncPositionDevice(this.id, this.name);

  final String id;
  final String name;

  @override
  Object? toJson() => {'i': id, 'n': name};

  static SyncPositionDevice? read(Object? j) =>
      j is Map && j['i'] is String && j['n'] is String ? SyncPositionDevice(j['i'] as String, j['n'] as String) : null;
}

/// What a device needs to create a chapter it does not have yet.
class SyncChapterInfo implements SyncJson {
  SyncChapterInfo({
    required this.name,
    required this.number,
    this.scanlator,
    required this.dateUpload,
    required this.sourceOrder,
    this.dateFetch,
  });

  final String name;
  final double number;
  final String? scanlator;
  final Millis dateUpload;
  final int sourceOrder;

  /// When the chapter arrived as a new chapter (after the manga was added), so Recents reaches every device.
  Millis? dateFetch;

  SyncChapterInfo clone() => SyncChapterInfo(
    name: name,
    number: number,
    scanlator: scanlator,
    dateUpload: dateUpload,
    sourceOrder: sourceOrder,
    dateFetch: dateFetch,
  );

  @override
  Object? toJson() => {
    'n': name,
    'c': number,
    's': ?scanlator,
    'd': dateUpload,
    'o': sourceOrder,
    'f': ?dateFetch,
  };

  static SyncChapterInfo? read(Object? j) => j is Map && j['n'] is String
      ? SyncChapterInfo(
          name: j['n'] as String,
          number: _double(j['c']),
          scanlator: j['s'] as String?,
          dateUpload: _int(j['d']),
          sourceOrder: _int(j['o']),
          dateFetch: (j['f'] as num?)?.toInt(),
        )
      : null;
}

class SyncChapter implements SyncJson {
  SyncChapter(this.url);

  final String url;
  SyncChapterInfo? info;
  Stamped<bool> read = const Stamped(false);
  Stamped<bool> bookmark = const Stamped(false);
  Stamped<int> lastPageRead = const Stamped(0);
  SyncPositionDevice? lastPageDevice;
  Millis lastRead = 0;
  Millis timeRead = 0;
  Millis historyCleared = 0;

  /// The history the merged values leave: none if it was cleared after the last read.
  bool get hasHistory => lastRead > 0 && lastRead > historyCleared;

  SyncChapter clone() => SyncChapter(url)
    ..info = info?.clone()
    ..read = read
    ..bookmark = bookmark
    ..lastPageRead = lastPageRead
    ..lastPageDevice = lastPageDevice
    ..lastRead = lastRead
    ..timeRead = timeRead
    ..historyCleared = historyCleared;

  @override
  Object? toJson() {
    final out = <String, Object?>{'u': url};
    if (info != null) out['i'] = info!.toJson();
    _putStamped(out, 'r', read, false);
    _putStamped(out, 'b', bookmark, false);
    _putStamped(out, 'p', lastPageRead, 0);
    if (lastPageDevice != null) out['pd'] = lastPageDevice!.toJson();
    if (lastRead != 0) out['h'] = lastRead;
    if (timeRead != 0) out['ht'] = timeRead;
    if (historyCleared != 0) out['hc'] = historyCleared;
    return out;
  }

  static SyncChapter? decode(Object? j) {
    if (j is! Map || j['u'] is! String) return null;
    return SyncChapter(j['u'] as String)
      ..info = SyncChapterInfo.read(j['i'])
      ..read = Stamped.decode(j['r'], (v) => v == true, false)
      ..bookmark = Stamped.decode(j['b'], (v) => v == true, false)
      ..lastPageRead = Stamped.decode(j['p'], _int, 0)
      ..lastPageDevice = SyncPositionDevice.read(j['pd'])
      ..lastRead = _int(j['h'])
      ..timeRead = _int(j['ht'])
      ..historyCleared = _int(j['hc']);
  }
}

class SyncManga implements SyncJson {
  SyncManga(this.key);

  final SyncMangaKey key;
  String title = '';
  String? author;
  String? artist;
  String? genre;
  int status = 0;
  String? thumbnailUrl;
  String? sourceName;

  Stamped<SyncLibraryState> library = const Stamped(SyncLibraryState(false, 0));
  Stamped<int> viewerFlags = const Stamped(0);
  Stamped<int> chapterFlags = const Stamped(0);

  /// Scanlators hidden from the chapters, sorted.
  Stamped<List<String>> excludedScanlators = const Stamped(<String>[]);

  /// Category ids (`SyncCategory.id`), sorted.
  Stamped<List<String>> categories = const Stamped(<String>[]);
  Stamped<SyncCustomInfo?> customInfo = const Stamped(null);
  List<SyncTrack> tracks = [];
  List<SyncChapter> chapters = [];

  /// A copy sharing the immutable parts, with its own lists.
  SyncManga copy() => SyncManga(key)
    ..title = title
    ..author = author
    ..artist = artist
    ..genre = genre
    ..status = status
    ..thumbnailUrl = thumbnailUrl
    ..sourceName = sourceName
    ..library = library
    ..viewerFlags = viewerFlags
    ..chapterFlags = chapterFlags
    ..excludedScanlators = excludedScanlators
    ..categories = categories
    ..customInfo = customInfo
    ..tracks = [...tracks]
    ..chapters = [for (final c in chapters) c.clone()];

  @override
  Object? toJson() {
    final out = <String, Object?>{
      's': key.source,
      'u': key.url,
      't': title,
      'au': ?author,
      'ar': ?artist,
      'g': ?genre,
      if (status != 0) 'st': status,
      'th': ?thumbnailUrl,
      'sn': ?sourceName,
      'l': library.toJson(),
    };
    _putStamped(out, 'v', viewerFlags, 0);
    _putStamped(out, 'cf', chapterFlags, 0);
    _putStamped(out, 'xs', excludedScanlators, const <String>[]);
    _putStamped(out, 'c', categories, const <String>[]);
    _putStamped<SyncCustomInfo?>(out, 'e', customInfo, null);
    if (tracks.isNotEmpty) out['tr'] = [for (final t in tracks) t.toJson()];
    if (chapters.isNotEmpty) out['ch'] = [for (final c in chapters) c.toJson()];
    return out;
  }

  static List<String> _strings(Object? v) => v is List ? [for (final e in v) if (e is String) e] : <String>[];

  static SyncManga? read(Object? j) {
    if (j is! Map || j['s'] is! num || j['u'] is! String) return null;
    return SyncManga(SyncMangaKey(_int(j['s']), j['u'] as String))
      ..title = (j['t'] as String?) ?? ''
      ..author = j['au'] as String?
      ..artist = j['ar'] as String?
      ..genre = j['g'] as String?
      ..status = _int(j['st'])
      ..thumbnailUrl = j['th'] as String?
      ..sourceName = j['sn'] as String?
      ..library = Stamped.decode(j['l'], SyncLibraryState.read, const SyncLibraryState(false, 0))
      ..viewerFlags = Stamped.decode(j['v'], _int, 0)
      ..chapterFlags = Stamped.decode(j['cf'], _int, 0)
      ..excludedScanlators = Stamped.decode(j['xs'], _strings, const <String>[])
      ..categories = Stamped.decode(j['c'], _strings, const <String>[])
      ..customInfo = Stamped.decode<SyncCustomInfo?>(j['e'], SyncCustomInfo.read, null)
      ..tracks = [if (j['tr'] is List) for (final t in j['tr'] as List) ?SyncTrack.read(t)]
      ..chapters = [if (j['ch'] is List) for (final c in j['ch'] as List) ?SyncChapter.decode(c)];
  }
}

class SyncSnapshot implements SyncJson {
  SyncSnapshot({List<SyncCategory>? categories, List<SyncManga>? manga})
    : categories = categories ?? [],
      manga = manga ?? [];

  List<SyncCategory> categories;
  List<SyncManga> manga;

  @override
  Object? toJson() => {
    'c': [for (final c in categories) c.toJson()],
    'm': [for (final m in manga) m.toJson()],
  };

  static SyncSnapshot read(Object? j) {
    if (j is! Map) return SyncSnapshot();
    return SyncSnapshot(
      categories: [if (j['c'] is List) for (final c in j['c'] as List) ?SyncCategory.read(c)],
      manga: [if (j['m'] is List) for (final m in j['m'] as List) ?SyncManga.read(m)],
    );
  }
}

/// A setting's value, tagged in JSON (`{"i": 2}`) because a plain number cannot tell an integer from a decimal.
/// Kept as the JSON map it came as, so another device's settings are read back untouched.
typedef SyncSettingValue = Map<String, Object?>;

/// Settings by key, and custom covers by manga key (`source \n url`, the name of a JPEG in `covers/`, null once reset).
class SyncExtras {
  SyncExtras({Map<String, Stamped<SyncSettingValue>>? settings, Map<String, Stamped<String?>>? covers})
    : settings = settings ?? {},
      covers = covers ?? {};

  final Map<String, Stamped<SyncSettingValue>> settings;
  final Map<String, Stamped<String?>> covers;

  bool get isEmpty => settings.isEmpty && covers.isEmpty;

  /// Per key, the latest change wins; the same result in any order.
  static SyncExtras merge(Iterable<SyncExtras> all) {
    final result = SyncExtras();
    for (final extras in all) {
      extras.settings.forEach((k, v) => result.settings[k] = result.settings[k]?.merged(v) ?? v);
      extras.covers.forEach((k, v) => result.covers[k] = result.covers[k]?.merged(v) ?? v);
    }
    return result;
  }

  Object? toJson() => {
    if (settings.isNotEmpty) 'st': {for (final e in settings.entries) e.key: e.value.toJson()},
    if (covers.isNotEmpty) 'cv': {for (final e in covers.entries) e.key: e.value.toJson()},
  };

  /// Entries this build cannot read are skipped, not fatal.
  static SyncExtras read(Object? j) {
    final extras = SyncExtras();
    if (j is! Map) return extras;
    final st = j['st'];
    if (st is Map) {
      st.forEach((k, v) {
        if (k is String && v is List && v.length >= 2 && v[0] is Map) {
          extras.settings[k] = Stamped(Map<String, Object?>.from(v[0] as Map), _int(v[1]));
        }
      });
    }
    final cv = j['cv'];
    if (cv is Map) {
      cv.forEach((k, v) {
        if (k is String && v is List && v.length >= 2 && (v[0] == null || v[0] is String)) {
          extras.covers[k] = Stamped(v[0] as String?, _int(v[1]));
        }
      });
    }
    return extras;
  }
}

/// One app install taking part in sync.
class SyncDevice implements SyncJson {
  const SyncDevice({
    required this.installId,
    required this.name,
    this.brand = 'Yorin',
    this.model = '',
    this.appVersion = '',
  });

  final String installId;
  final String name;
  final String brand;
  final String model;
  final String appVersion;

  @override
  Object? toJson() => {'id': installId, 'n': name, 'b': brand, 'm': model, 'v': appVersion};

  static SyncDevice? read(Object? j) {
    if (j is! Map || j['id'] is! String || (j['id'] as String).isEmpty) return null;
    return SyncDevice(
      installId: j['id'] as String,
      name: (j['n'] as String?) ?? '',
      brand: (j['b'] as String?) ?? '',
      model: (j['m'] as String?) ?? '',
      appVersion: (j['v'] as String?) ?? '',
    );
  }

  @override
  bool operator ==(Object other) => other is SyncDevice && swiftJson(this) == swiftJson(other);

  @override
  int get hashCode => swiftJson(this).hashCode;
}

/// A file from a newer build that older readers must not merge.
class SyncNewerFormat implements Exception {
  const SyncNewerFormat(this.deviceName);
  final String deviceName;
  @override
  String toString() => '$deviceName uses a newer sync format. Update the app on this device to sync with it.';
}

/// `Shiori Sync/devices/<installID>.json`: one device's snapshot and who wrote it.
///
/// `fv` is the version that wrote the file, `mr` the oldest reader that understands it.
class SyncFile {
  SyncFile({required this.device, required this.writtenAt, required this.snapshot, SyncExtras? extras})
    : extras = extras != null && !extras.isEmpty ? extras : null,
      format = formatVersion,
      minReader = minReaderVersion;

  /// 2 added `extras` and category sorts, 3 the device behind each reading position (`pd`).
  static const formatVersion = 3;
  static const minReaderVersion = 1;

  final int format;
  final int minReader;
  final SyncDevice device;
  final Millis writtenAt;
  final SyncSnapshot snapshot;
  final SyncExtras? extras;

  Object? toJson() => {
    'fv': format,
    'mr': minReader,
    'd': device.toJson(),
    'at': writtenAt,
    's': snapshot.toJson(),
    if (extras != null) 'x': extras!.toJson(),
  };

  List<int> encoded() => utf8.encode(swiftJson(toJson()));

  /// Reads a file, plain or gzipped JSON (the caller unzips).
  static SyncFile decode(List<int> bytes) {
    final json = jsonDecode(utf8.decode(bytes));
    if (json is! Map) throw const FormatException('not a sync file');
    final device = SyncDevice.read(json['d']);
    if (device == null) throw const FormatException('not a sync file');
    if (_int(json['mr'], 1) > formatVersion) throw SyncNewerFormat(device.name);
    final file = SyncFile(
      device: device,
      writtenAt: _int(json['at']),
      snapshot: SyncSnapshot.read(json['s']),
      extras: json['x'] == null ? null : SyncExtras.read(json['x']),
    );
    return file;
  }

  /// The version fields of a decoded file (kept for byte-identical re-encoding of older files).
  static ({int format, int minReader}) header(List<int> bytes) {
    final json = jsonDecode(utf8.decode(bytes));
    return json is Map ? (format: _int(json['fv'], 1), minReader: _int(json['mr'], 1)) : (format: 1, minReader: 1);
  }
}
