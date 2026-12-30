/// Media core models (port of `MediaCore/MediaModels.swift`). Plain Dart.
library;

import 'package:collection/collection.dart';

/// How a stream is packaged. `unknown` streams are still tried; only MKV needs a dedicated engine.
enum StreamContainer {
  hls,
  mp4,
  mkv,
  unknown;

  String get rawValue => name;

  static StreamContainer? fromRaw(String? raw) => values.firstWhereOrNull((c) => c.name == raw);

  /// Guesses the container from the URL path (query and fragment ignored): the last path segment's extension
  /// first, then any `.m3u8` anywhere in the path.
  static StreamContainer sniff(String url) {
    final path = urlPath(url).toLowerCase();
    final last = path.split('/').last;
    final dot = last.lastIndexOf('.');
    if (dot >= 0) {
      switch (last.substring(dot + 1)) {
        case 'm3u8':
        case 'm3u':
          return StreamContainer.hls;
        case 'mp4':
        case 'm4v':
        case 'mov':
          return StreamContainer.mp4;
        case 'mkv':
          return StreamContainer.mkv;
      }
    }
    return path.contains('.m3u8') ? StreamContainer.hls : StreamContainer.unknown;
  }

  /// The path part of a URL string without query, fragment, scheme or host. Empty when there is no path.
  static String urlPath(String url) {
    var rest = url;
    final cut = rest.indexOf(RegExp('[?#]'));
    if (cut >= 0) rest = rest.substring(0, cut);
    final scheme = rest.indexOf('://');
    if (scheme < 0) return rest;
    rest = rest.substring(scheme + 3);
    final slash = rest.indexOf('/');
    if (slash < 0) return '';
    return rest.substring(slash);
  }
}

/// Which audio a stream carries, as the source labels it.
enum StreamKind {
  sub,
  dub,
  raw,
  unknown;

  String get rawValue => name;

  /// Case-insensitive; anything else is `unknown`.
  static StreamKind parse(String? raw) {
    final lower = (raw ?? '').toLowerCase();
    return values.firstWhereOrNull((k) => k.name == lower) ?? StreamKind.unknown;
  }
}

/// A subtitle track offered alongside a stream (or found by an add-on).
class SubtitleRef {
  const SubtitleRef({required this.url, required this.label, this.lang, this.format, this.isDefault});

  final String url;
  final String label;

  /// Language code as the provider gave it (ISO 639-1 or 639-2), or a site's label ("English"), when known.
  final String? lang;

  /// `vtt`, `srt` or `ass` when the source said; null means sniff it.
  final String? format;

  /// The source marks this track as the one to show first.
  final bool? isDefault;

  Map<String, Object?> toJson() => {
    'url': url,
    'label': label,
    if (lang != null) 'lang': lang,
    if (format != null) 'format': format,
    if (isDefault != null) 'isDefault': isDefault,
  };

  static SubtitleRef fromJson(Map<String, Object?> json) => SubtitleRef(
    url: json['url'] as String? ?? '',
    label: json['label'] as String? ?? '',
    lang: json['lang'] as String?,
    format: json['format'] as String?,
    isDefault: json['isDefault'] as bool?,
  );

  @override
  bool operator ==(Object other) =>
      other is SubtitleRef &&
      other.url == url &&
      other.label == label &&
      other.lang == lang &&
      other.format == format &&
      other.isDefault == isDefault;

  @override
  int get hashCode => Object.hash(url, label, lang, format, isDefault);

  @override
  String toString() => 'SubtitleRef($label, $lang, $url)';
}

/// The kinds of skippable interval AniSkip (and sources) report.
enum SkipType {
  op('op'),
  ed('ed'),
  mixedOp('mixed-op'),
  mixedEd('mixed-ed'),
  recap('recap');

  const SkipType(this.rawValue);
  final String rawValue;

  static SkipType? fromRaw(String? raw) => values.firstWhereOrNull((t) => t.rawValue == raw);
}

/// One skippable interval, in milliseconds.
class SkipSegment {
  const SkipSegment({required this.type, required this.startMs, required this.endMs});

  final SkipType type;
  final int startMs;
  final int endMs;

  SkipSegment copyWith({int? startMs, int? endMs}) =>
      SkipSegment(type: type, startMs: startMs ?? this.startMs, endMs: endMs ?? this.endMs);

  Map<String, Object?> toJson() => {'type': type.rawValue, 'startMs': startMs, 'endMs': endMs};

  static SkipSegment? fromJson(Map<String, Object?> json) {
    final type = SkipType.fromRaw(json['type'] as String?);
    if (type == null) return null;
    return SkipSegment(
      type: type,
      startMs: (json['startMs'] as num?)?.toInt() ?? 0,
      endMs: (json['endMs'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SkipSegment && other.type == type && other.startMs == startMs && other.endMs == endMs;

  @override
  int get hashCode => Object.hash(type, startMs, endMs);

  @override
  String toString() => 'SkipSegment(${type.rawValue}, $startMs–$endMs)';
}

const _mapEq = MapEquality<String, String>();
const _listEq = ListEquality<Object?>();

/// One playable stream returned by a media source's `getVideoSources`.
class MediaStream {
  /// `container` defaults to a guess from the URL.
  MediaStream({
    required this.url,
    this.quality,
    this.label,
    StreamContainer? container,
    this.headers = const {},
    this.kind = StreamKind.unknown,
    this.audioLang,
    this.subtitles = const [],
    this.skips = const [],
    this.debrid,
    this.cached,
    this.sizeBytes,
    this.responseHeaders = const {},
    this.filename,
    this.infoHash,
    this.fileIdx,
    this.videoHash,
  }) : container = container ?? StreamContainer.sniff(url);

  final String url;
  final String? quality;
  final String? label;
  final StreamContainer container;
  final Map<String, String> headers;
  final StreamKind kind;
  final String? audioLang;
  final List<SubtitleRef> subtitles;
  final List<SkipSegment> skips;

  /// The debrid service serving it (`StreamFacts.debrid`: "rd", "tb" …), null for a plain web stream.
  final String? debrid;

  /// Whether the debrid service holds the file: null = unknown.
  final bool? cached;
  final int? sizeBytes;

  /// `behaviorHints.proxyHeaders.response`: headers the add-on wants on the answers the player sees (the loopback
  /// proxy adds them where an engine plays through it).
  final Map<String, String> responseHeaders;

  /// The video's file name (`behaviorHints.filename`), for subtitle add-ons; null when the add-on gave none.
  final String? filename;

  /// The torrent behind a debrid stream, when the add-on says (failover skips another copy of the same file).
  final String? infoHash;
  final int? fileIdx;

  /// The OpenSubtitles hash the add-on gave (`behaviorHints.videoHash`).
  final String? videoHash;

  /// A debrid stream the service doesn't hold yet: the picker lists it, autoplay and failover never pick it.
  bool get isUncachedDebrid => debrid != null && cached == false;

  MediaStream copyWith({
    String? url,
    String? quality,
    String? label,
    StreamContainer? container,
    Map<String, String>? headers,
    StreamKind? kind,
    String? audioLang,
    List<SubtitleRef>? subtitles,
    List<SkipSegment>? skips,
    String? debrid,
    bool? cached,
    int? sizeBytes,
    Map<String, String>? responseHeaders,
    String? filename,
    String? infoHash,
    int? fileIdx,
    String? videoHash,
  }) => MediaStream(
    url: url ?? this.url,
    quality: quality ?? this.quality,
    label: label ?? this.label,
    container: container ?? this.container,
    headers: headers ?? this.headers,
    kind: kind ?? this.kind,
    audioLang: audioLang ?? this.audioLang,
    subtitles: subtitles ?? this.subtitles,
    skips: skips ?? this.skips,
    debrid: debrid ?? this.debrid,
    cached: cached ?? this.cached,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    responseHeaders: responseHeaders ?? this.responseHeaders,
    filename: filename ?? this.filename,
    infoHash: infoHash ?? this.infoHash,
    fileIdx: fileIdx ?? this.fileIdx,
    videoHash: videoHash ?? this.videoHash,
  );

  @override
  bool operator ==(Object other) =>
      other is MediaStream &&
      other.url == url &&
      other.quality == quality &&
      other.label == label &&
      other.container == container &&
      _mapEq.equals(other.headers, headers) &&
      other.kind == kind &&
      other.audioLang == audioLang &&
      _listEq.equals(other.subtitles, subtitles) &&
      _listEq.equals(other.skips, skips) &&
      other.debrid == debrid &&
      other.cached == cached &&
      other.sizeBytes == sizeBytes &&
      _mapEq.equals(other.responseHeaders, responseHeaders) &&
      other.filename == filename &&
      other.infoHash == infoHash &&
      other.fileIdx == fileIdx &&
      other.videoHash == videoHash;

  @override
  int get hashCode => Object.hash(
    url,
    quality,
    label,
    container,
    const MapEquality<String, String>().hash(headers),
    kind,
    audioLang,
    Object.hashAll(subtitles),
    Object.hashAll(skips),
    debrid,
    cached,
    sizeBytes,
    Object.hash(const MapEquality<String, String>().hash(responseHeaders), filename, infoHash, fileIdx, videoHash),
  );

  @override
  String toString() => 'MediaStream(${label ?? ''}, ${quality ?? ''}, $url)';
}
