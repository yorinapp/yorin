// "Master playlist" is the HLS spec term (RFC 8216) and the name every app shares.

/// Reads an HLS master (multivariant) playlist (port of `MediaCore/HLSMasterParser.swift`).
library;

import 'package:collection/collection.dart';

import 'media_text.dart';

class HlsVariant {
  const HlsVariant({
    required this.url,
    required this.bandwidth,
    this.averageBandwidth,
    this.width,
    this.height,
    this.codecs,
    this.frameRate,
    this.audioGroup,
    this.subtitleGroup,
  });

  final String url;
  final int bandwidth;
  final int? averageBandwidth;
  final int? width;
  final int? height;
  final String? codecs;
  final double? frameRate;
  final String? audioGroup;
  final String? subtitleGroup;

  /// "1080p" from the resolution, else the bandwidth in kbps ("800 kbps").
  String get qualityLabel => height != null ? '${height}p' : '${(bandwidth / 1000).round()} kbps';

  @override
  bool operator ==(Object other) =>
      other is HlsVariant &&
      other.url == url &&
      other.bandwidth == bandwidth &&
      other.averageBandwidth == averageBandwidth &&
      other.width == width &&
      other.height == height &&
      other.codecs == codecs &&
      other.frameRate == frameRate &&
      other.audioGroup == audioGroup &&
      other.subtitleGroup == subtitleGroup;

  @override
  int get hashCode =>
      Object.hash(url, bandwidth, averageBandwidth, width, height, codecs, frameRate, audioGroup, subtitleGroup);

  @override
  String toString() => 'HlsVariant($qualityLabel, $url)';
}

/// An `EXT-X-MEDIA` audio or subtitle rendition.
class HlsRendition {
  const HlsRendition({
    required this.groupId,
    required this.name,
    this.language,
    this.url,
    required this.isDefault,
    required this.autoselect,
    this.channels,
  });

  final String groupId;
  final String name;
  final String? language;
  final String? url;
  final bool isDefault;
  final bool autoselect;

  /// Leading channel count of `CHANNELS` ("6" or "16/JOC" → 6). Audio only.
  final int? channels;

  @override
  bool operator ==(Object other) =>
      other is HlsRendition &&
      other.groupId == groupId &&
      other.name == name &&
      other.language == language &&
      other.url == url &&
      other.isDefault == isDefault &&
      other.autoselect == autoselect &&
      other.channels == channels;

  @override
  int get hashCode => Object.hash(groupId, name, language, url, isDefault, autoselect, channels);

  @override
  String toString() => 'HlsRendition($groupId, $name, $language, $url)';
}

class HlsMaster {
  const HlsMaster({required this.isMaster, required this.variants, required this.audio, required this.subtitles});

  /// False for a media playlist (no `EXT-X-STREAM-INF`); everything else is then empty.
  final bool isMaster;
  final List<HlsVariant> variants;
  final List<HlsRendition> audio;
  final List<HlsRendition> subtitles;

  @override
  bool operator ==(Object other) =>
      other is HlsMaster &&
      other.isMaster == isMaster &&
      const ListEquality<HlsVariant>().equals(other.variants, variants) &&
      const ListEquality<HlsRendition>().equals(other.audio, audio) &&
      const ListEquality<HlsRendition>().equals(other.subtitles, subtitles);

  @override
  int get hashCode => Object.hash(isMaster, Object.hashAll(variants), Object.hashAll(audio), Object.hashAll(subtitles));
}

/// Variants with their bandwidth, resolution and codecs, and the audio and subtitle renditions. URIs are resolved
/// against the playlist URL. I-frame playlists and closed captions are ignored.
abstract final class HlsMasterParser {
  static HlsMaster parse(String text, {required String baseUrl}) {
    final variants = <HlsVariant>[];
    final audio = <HlsRendition>[];
    final subtitles = <HlsRendition>[];
    Map<String, String>? pending;
    for (final line in normalizedLines(text)) {
      if (line.startsWith('#EXT-X-STREAM-INF:')) {
        pending = attributes(line.substring('#EXT-X-STREAM-INF:'.length));
      } else if (line.startsWith('#EXT-X-MEDIA:')) {
        final attrs = attributes(line.substring('#EXT-X-MEDIA:'.length));
        switch (attrs['TYPE']?.toUpperCase()) {
          case 'AUDIO':
            audio.add(_rendition(attrs, isAudio: true, baseUrl: baseUrl));
          case 'SUBTITLES':
            subtitles.add(_rendition(attrs, isAudio: false, baseUrl: baseUrl));
        }
      } else if (!line.startsWith('#') && pending != null) {
        variants.add(_variant(pending, line, baseUrl));
        pending = null;
      }
    }
    final isMaster = variants.isNotEmpty;
    return HlsMaster(
      isMaster: isMaster,
      variants: variants,
      audio: isMaster ? audio : const [],
      subtitles: isMaster ? subtitles : const [],
    );
  }

  /// Lines with `\r\n`/`\r` read as `\n`, trimmed of spaces and tabs, empty ones dropped.
  static List<String> normalizedLines(String text) => text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n')
      .where((l) => l.isNotEmpty)
      .map(_trim)
      .where((l) => l.isNotEmpty)
      .toList();

  /// Swift's `.whitespaces` trim (spaces and tabs, not newlines).
  static String _trim(String s) => trimSpaces(s);

  static HlsRendition _rendition(Map<String, String> attrs, {required bool isAudio, required String baseUrl}) {
    final uri = attrs['URI'];
    final channels = attrs['CHANNELS'];
    return HlsRendition(
      groupId: attrs['GROUP-ID'] ?? '',
      name: attrs['NAME'] ?? '',
      language: attrs['LANGUAGE'],
      url: uri == null ? null : resolve(uri, baseUrl),
      isDefault: attrs['DEFAULT']?.toUpperCase() == 'YES',
      autoselect: attrs['AUTOSELECT']?.toUpperCase() == 'YES',
      channels: isAudio && channels != null ? _leadingInt(channels) : null,
    );
  }

  static HlsVariant _variant(Map<String, String> attrs, String uri, String baseUrl) {
    final resolution = (attrs['RESOLUTION']?.toLowerCase().split('x') ?? const <String>[])
        .map(_swiftInt)
        .whereType<int>()
        .toList();
    final hasResolution = resolution.length == 2;
    final frameRate = attrs['FRAME-RATE'];
    return HlsVariant(
      url: resolve(uri, baseUrl),
      bandwidth: _swiftInt(attrs['BANDWIDTH']) ?? 0,
      averageBandwidth: _swiftInt(attrs['AVERAGE-BANDWIDTH']),
      width: hasResolution ? resolution[0] : null,
      height: hasResolution ? resolution[1] : null,
      codecs: attrs['CODECS'],
      frameRate: frameRate == null || frameRate.trim() != frameRate ? null : double.tryParse(frameRate),
      audioGroup: attrs['AUDIO'],
      subtitleGroup: attrs['SUBTITLES'],
    );
  }

  static int? _swiftInt(String? text) {
    if (text == null || text.isEmpty) return null;
    if (!RegExp(r'^[+-]?[0-9]+$').hasMatch(text)) return null;
    return int.tryParse(text);
  }

  /// `KEY=value,KEY="quoted, value"` → map with quotes removed.
  static Map<String, String> attributes(String list) {
    final result = <String, String>{};
    final key = StringBuffer();
    final value = StringBuffer();
    var readingKey = true;
    var quoted = false;
    void commit() {
      final trimmedKey = _trim(key.toString());
      if (trimmedKey.isNotEmpty) result[trimmedKey] = value.toString();
      key.clear();
      value.clear();
      readingKey = true;
    }

    for (final char in list.split('')) {
      if (readingKey) {
        if (char == '=') {
          readingKey = false;
        } else if (char == ',') {
          commit();
        } else {
          key.write(char);
        }
      } else if (char == '"') {
        quoted = !quoted;
      } else if (char == ',' && !quoted) {
        commit();
      } else {
        value.write(char);
      }
    }
    commit();
    return result;
  }

  /// RFC 3986 reference resolution; the reference is returned unchanged when either side does not parse.
  static String resolve(String reference, String base) {
    try {
      return Uri.parse(base).resolve(reference).toString();
    } on FormatException {
      return reference;
    }
  }

  static int? _leadingInt(String text) {
    final match = RegExp('^[0-9]+').firstMatch(text);
    return match == null ? null : int.tryParse(match.group(0)!);
  }
}
