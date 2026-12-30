/// Reads providers' stream objects leniently and drops what can't play (port of `MediaCore/Nuvio/NuvioStreams.swift`,
/// `docs/NUVIO_PLUGINS.md` "Streams").
library;

import 'dart:convert';
import 'dart:math' as math;

import 'stremio_streams.dart';
import 'torrent_models.dart';
import '../../../l10n/l10n.dart';

/// A provider's stream, normalised. `url` is `http(s)://` or `magnet:`; a bare `infoHash` becomes a magnet.
class NuvioStream {
  const NuvioStream({
    required this.url,
    this.name,
    this.title,
    this.quality,
    this.size,
    this.headers = const {},
    this.infoHash,
    this.fileIdx,
    this.sources = const [],
    this.filename,
    this.language,
    this.seeders,
    this.subtitles = const [],
  });

  final String url;

  /// The provider's label (`name`), e.g. "Provider A 1080p".
  final String? name;

  /// The description line(s) (`title`, else `description`).
  final String? title;

  /// As given: "1080p", "4K", "720", "Auto"…
  final String? quality;

  /// As given: "1.4 GB", or a byte count as text.
  final String? size;

  /// Request headers playback needs, without `Range` and blank values.
  final Map<String, String> headers;

  /// Set for torrents: the lower-case info hash.
  final String? infoHash;
  final int? fileIdx;

  /// `tracker:<url>` sources (a magnet's `tr=` and `sources`).
  final List<String> sources;
  final String? filename;
  final String? language;
  final int? seeders;
  final List<StremioSubtitle> subtitles;

  bool get isTorrent => infoHash != null;
}

class NuvioStreamsError implements Exception {
  const NuvioStreamsError();

  @override
  String toString() => currentL10n().mediaProviderUnexpectedPlain;
}

abstract final class NuvioStreams {
  /// The first streams kept per provider.
  static const maxStreams = 100;

  /// What `getStreams` resolved to (JSON text of an array) → the streams that can play, at most [maxStreams].
  static List<NuvioStream> normalizeJson(String json) {
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      throw const NuvioStreamsError();
    }
    if (decoded is! List) throw const NuvioStreamsError();
    return [for (final item in decoded) ?normalize(item)].take(maxStreams).toList();
  }

  /// One stream object, or null when it has nothing playable.
  static NuvioStream? normalize(Object? value) {
    if (value is! Map) return null;
    final v = value.cast<String, Object?>();
    final urlField = v['url'];
    final rawUrl = _text(v, 'url') ?? (urlField is Map ? _text(urlField.cast<String, Object?>(), 'url') : null) ?? _text(v, 'link');
    final hintsValue = v['behaviorHints'];
    final hints = hintsValue is Map ? hintsValue.cast<String, Object?>() : null;
    var headers = stringMap(v['headers']);
    if (headers.isEmpty) {
      final proxy = hints?['proxyHeaders'];
      headers = stringMap(proxy is Map ? proxy['request'] : null);
    }
    if (headers.isEmpty) headers = stringMap(hints?['headers']);
    final sources = [
      for (final s in (v['sources'] is List ? v['sources'] as List : const []))
        if (s is String) s,
    ];
    final idx = _int(v['fileIdx']);
    final fileIdx = idx != null && idx >= 0 ? idx : null;
    final hashText = _text(v, 'infoHash');
    final hash =
        (hashText == null ? null : TorrentMagnet.normalizeInfoHash(hashText)) ??
        (rawUrl != null && rawUrl.toLowerCase().startsWith('magnet:') ? TorrentMagnet.infoHashOfMagnet(rawUrl) : null);
    final String url;
    if (hash != null) {
      if (rawUrl != null && rawUrl.toLowerCase().startsWith('magnet:')) {
        sources.addAll(TorrentMagnet.trackers(rawUrl).map((t) => 'tracker:$t'));
      }
      url = fileIdx != null ? 'magnet:?xt=urn:btih:$hash&so=$fileIdx' : 'magnet:?xt=urn:btih:$hash';
    } else if (rawUrl != null && isHttp(rawUrl)) {
      url = rawUrl;
    } else {
      return null;
    }
    final subtitles = <StremioSubtitle>[];
    for (final item in (v['subtitles'] is List ? v['subtitles'] as List : const [])) {
      if (item is! Map) continue;
      final s = item.cast<String, Object?>();
      final subUrl = _text(s, 'url');
      if (subUrl == null || !isHttp(subUrl)) continue;
      subtitles.add(
        StremioSubtitle(
          url: subUrl,
          lang: _text(s, 'lang') ?? _text(s, 'language'),
          label: _text(s, 'label') ?? _text(s, 'name'),
        ),
      );
    }
    final seeders = _int(v['seeders']);
    return NuvioStream(
      url: url,
      name: _text(v, 'name'),
      title: _text(v, 'title') ?? _text(v, 'description'),
      quality: _text(v, 'quality') ?? _text(v, 'resolution'),
      size: _text(v, 'size'),
      headers: headers,
      infoHash: hash,
      fileIdx: fileIdx,
      sources: sources,
      filename: _text(v, 'filename') ?? (hints == null ? null : _text(hints, 'filename')),
      language: _text(v, 'language'),
      seeders: seeders != null && seeders >= 0 ? seeders : null,
      subtitles: subtitles,
    );
  }

  /// "1080p", "4K", "720", "2160p HDR" → the height label the ranker uses ("1080p"); null for "Auto" or unknown.
  static String? qualityLabel(String quality) {
    final lower = quality.toLowerCase();
    if (lower.contains('4k') || lower.contains('uhd')) return '2160p';
    for (final run in RegExp(r'[0-9]+').allMatches(lower)) {
      final digits = run.group(0)!;
      if (digits.length >= 3 && digits.length <= 4) {
        final height = int.parse(digits);
        return height >= 144 && height <= 4320 ? '${height}p' : null;
      }
    }
    return null;
  }

  /// "1.4 GB", "700MB", "1,2 GiB", or a plain byte count → bytes.
  static int? sizeBytes(String size) => TorrentSpace.sizeBytes(size);

  static final _sizeInText = RegExp(r'\d[\d.,]*\s?(GB|MB|GiB|MiB|TB)', caseSensitive: false);

  /// A plugin stream as an add-on stream, so it gets the add-on treatment ([StremioStreams.map]): quality and size
  /// from its text, request headers, torrents kept apart (and gated) like add-on torrents.
  static StremioStream stremioStream(NuvioStream s) {
    final quality = s.quality == null ? null : qualityLabel(s.quality!);
    final size = s.size == null ? null : sizeBytes(s.size!);
    var title = s.title != null && s.title != s.name ? s.title : null;
    // The size as a line of its own when the text doesn't say it, so it is shown with the stream.
    if (size != null && s.size != null) {
      final text = s.size!.trim();
      final shown = [s.name, title].whereType<String>().any(
        (line) => line.split(RegExp(r'[\r\n]+')).any((l) => sizeBytes(l) != null) || _sizeInText.hasMatch(line),
      );
      if (!shown) {
        final line = int.tryParse(text) != null ? '${(size / math.pow(1024, 3)).toStringAsFixed(2)} GB' : text;
        title = title == null ? line : '$title\n$line';
      }
    }
    final extra = <String>[?quality, if (s.seeders != null) '👤 ${s.seeders}'];
    return StremioStream(
      url: s.url,
      infoHash: s.infoHash,
      fileIdx: s.fileIdx,
      sources: s.sources,
      name: s.name,
      title: title,
      // Read for the quality and seeders; the picker shows the title.
      description: extra.isEmpty ? null : extra.join(' '),
      headers: s.headers,
      filename: s.filename,
      videoSize: size,
      subtitles: s.subtitles,
    );
  }

  /// One provider's streams in the stream list: grouped under the provider's name like an add-on's.
  static StremioStreamResult result(List<NuvioStream> streams, {required String providerName}) =>
      StremioStreams.map([for (final s in streams) stremioStream(s)], addonName: providerName);

  // MARK: Reading

  /// Text; "[object …" strings are a provider bug and read as missing.
  static String? _text(Map<String, Object?> obj, String key) {
    final value = obj[key];
    if (value is String) {
      final trimmed = value.trim();
      return trimmed.isEmpty || trimmed.contains('[object') ? null : trimmed;
    }
    if (value is num) return value is int || value == value.truncate() ? '${value.truncate()}' : '$value';
    return null;
  }

  static int? _int(Object? value) => value is num && value is! bool ? value.toInt() : null;

  static Map<String, String> stringMap(Object? value) {
    if (value is! Map) return const {};
    final out = <String, String>{};
    value.forEach((rawKey, raw) {
      final String text;
      if (raw is String) {
        text = raw;
      } else if (raw is bool) {
        text = raw ? 'true' : 'false';
      } else if (raw is num) {
        text = raw == raw.truncate() ? '${raw.truncate()}' : '$raw';
      } else {
        return;
      }
      final name = '$rawKey'.trim();
      if (name.isEmpty || name.toLowerCase() == 'range' || text.trim().isEmpty || text.contains(RegExp(r'[\r\n]'))) {
        return;
      }
      out[name] = text;
    });
    return out;
  }

  static bool isHttp(String url) {
    final lower = url.trim().toLowerCase();
    return lower.startsWith('https://') || lower.startsWith('http://');
  }
}
