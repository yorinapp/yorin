// "Master playlist" is the HLS spec term (RFC 8216) and the name every app shares.

/// How an HLS stream is saved for offline use (port of `MediaCore/HLSDownloadPlan.swift`).
library;

import 'hls_master_parser.dart';
import 'media_models.dart';
import 'media_text.dart';
import '../../l10n/l10n.dart';

/// Why an HLS stream can't be saved for offline use.
enum HlsDownloadError implements Exception {
  /// SAMPLE-AES, FairPlay or another key system: never downloaded.
  protected,

  /// No `#EXT-X-ENDLIST`: a live stream has no end to save.
  live,

  /// No segments at all.
  empty;

  /// What to tell the user, in the device's language.
  String get message => switch (this) {
        protected => currentL10n().coreHlsProtected,
        live => currentL10n().coreHlsLive,
        empty => currentL10n().coreHlsEmpty,
      };
}

/// One file of a download: where it comes from and where it goes, relative to the episode's folder.
class DownloadResource {
  const DownloadResource({required this.url, required this.path});

  final String url;
  final String path;

  Map<String, Object?> toJson() => {'url': url, 'path': path};

  static DownloadResource fromJson(Map<String, Object?> json) =>
      DownloadResource(url: json['url'] as String? ?? '', path: json['path'] as String? ?? '');

  @override
  bool operator ==(Object other) => other is DownloadResource && other.url == url && other.path == path;

  @override
  int get hashCode => Object.hash(url, path);

  @override
  String toString() => 'DownloadResource($path ← $url)';
}

/// A media playlist rewritten to local files, with the files it needs.
class LocalizedPlaylist {
  const LocalizedPlaylist({required this.text, required this.resources});

  final String text;
  final List<DownloadResource> resources;
}

typedef PlannedRendition = ({HlsRendition rendition, String folder});

/// One video variant (the one closest to the download quality), every audio and subtitle rendition that variant
/// uses, and each media playlist rewritten to relative local file names. Keys (`AES-128`, a clear key the player
/// already fetches) and init segments are saved too; anything that needs a key system is refused.
abstract final class HlsDownloadPlan {
  /// The variant closest to `quality` (the taller on a tie); null ("Best available") takes the tallest. Variants
  /// without a resolution come after those with one; among those, the highest bandwidth wins.
  static HlsVariant? variant(HlsMaster master, {int? quality}) {
    HlsVariant? best;
    List<int>? bestKey;
    for (final v in master.variants) {
      final k = _key(v, quality);
      if (bestKey == null || compareIntLists(k, bestKey) < 0) {
        best = v;
        bestKey = k;
      }
    }
    return best;
  }

  static List<int> _key(HlsVariant variant, int? quality) {
    final height = variant.height;
    if (height == null) return [1, 0, 0, -variant.bandwidth];
    final distance = quality == null ? 0 : (height - quality).abs();
    return [0, distance, -height, -variant.bandwidth];
  }

  /// The renditions `variant` refers to, audio first, each with the folder its files go in.
  static List<PlannedRendition> renditions(HlsMaster master, HlsVariant variant) {
    final audio = master.audio.where((r) => r.groupId == variant.audioGroup && r.url != null).toList();
    final subtitles = master.subtitles.where((r) => r.groupId == variant.subtitleGroup && r.url != null).toList();
    return [
      for (var i = 0; i < audio.length; i++) (rendition: audio[i], folder: 'a$i'),
      for (var i = 0; i < subtitles.length; i++) (rendition: subtitles[i], folder: 's$i'),
    ];
  }

  /// The local master playlist: the kept variant pointing at `v/index.m3u8` and its renditions at
  /// `<folder>/index.m3u8`. Session keys other than `AES-128` mean a protected stream (throws [HlsDownloadError]).
  static String localMaster(
    String text, {
    required String baseUrl,
    required HlsVariant variant,
    required List<PlannedRendition> renditions,
  }) {
    final lines = HlsMasterParser.normalizedLines(text);
    for (final line in lines) {
      if (line.startsWith('#EXT-X-SESSION-KEY:')) {
        checkKey(HlsMasterParser.attributes(line.substring('#EXT-X-SESSION-KEY:'.length)));
      }
    }
    final out = <String>['#EXTM3U'];
    for (final line in lines) {
      if (line.startsWith('#EXT-X-VERSION:') || line == '#EXT-X-INDEPENDENT-SEGMENTS') out.add(line);
    }
    for (final (:rendition, :folder) in renditions) {
      for (final line in lines) {
        if (!line.startsWith('#EXT-X-MEDIA:')) continue;
        final attrs = HlsMasterParser.attributes(line.substring('#EXT-X-MEDIA:'.length));
        if (attrs['GROUP-ID'] == rendition.groupId && attrs['NAME'] == rendition.name) {
          out.add(replacingUri(line, '$folder/index.m3u8'));
          break;
        }
      }
    }
    String? pending;
    for (final line in lines) {
      if (line.startsWith('#EXT-X-STREAM-INF:')) {
        pending = line;
      } else if (!line.startsWith('#') && pending != null) {
        final info = pending;
        pending = null;
        if (HlsMasterParser.resolve(line, baseUrl) == variant.url) {
          out.add(info);
          out.add('v/index.m3u8');
          break;
        }
      }
    }
    if (!out.contains('v/index.m3u8')) {
      out.add('#EXT-X-STREAM-INF:BANDWIDTH=${variant.bandwidth > 1 ? variant.bandwidth : 1}');
      out.add('v/index.m3u8');
    }
    return '${out.join('\n')}\n';
  }

  /// Rewrites a media playlist so every segment, key and init segment points at a file in `folder`
  /// (`<folder>/<n>.<ext>`). A URL that repeats (byte ranges of one file) is saved once. Throws [HlsDownloadError].
  static LocalizedPlaylist localize(String text, {required String baseUrl, required String folder}) {
    final lines = HlsMasterParser.normalizedLines(text);
    if (!lines.contains('#EXT-X-ENDLIST')) throw HlsDownloadError.live;
    final resources = <DownloadResource>[];
    final byUrl = <String, String>{};
    var segments = 0;
    String local(String reference) {
      final absolute = HlsMasterParser.resolve(reference, baseUrl);
      final existing = byUrl[absolute];
      if (existing != null) return existing;
      final name = '${resources.length}.${fileExtension(absolute)}';
      final path = folder.isEmpty ? name : '$folder/$name';
      byUrl[absolute] = name;
      resources.add(DownloadResource(url: absolute, path: path));
      return name;
    }

    final out = <String>[];
    for (final line in lines) {
      if (line.startsWith('#EXT-X-KEY:')) {
        final attrs = HlsMasterParser.attributes(line.substring('#EXT-X-KEY:'.length));
        checkKey(attrs);
        final uri = attrs['URI'];
        if (uri != null && attrs['METHOD']?.toUpperCase() != 'NONE') {
          out.add(replacingUri(line, local(uri)));
        } else {
          out.add(line);
        }
      } else if (line.startsWith('#EXT-X-MAP:')) {
        final attrs = HlsMasterParser.attributes(line.substring('#EXT-X-MAP:'.length));
        final uri = attrs['URI'];
        out.add(uri == null ? line : replacingUri(line, local(uri)));
      } else if (line.startsWith('#')) {
        out.add(line);
      } else {
        segments++;
        out.add(local(line));
      }
    }
    if (segments == 0) throw HlsDownloadError.empty;
    return LocalizedPlaylist(text: '${out.join('\n')}\n', resources: resources);
  }

  /// Clear keys only: `NONE` and `AES-128` with the identity key format. Throws [HlsDownloadError.protected].
  static void checkKey(Map<String, String> attrs) {
    final method = attrs['METHOD']?.toUpperCase() ?? 'NONE';
    if (method != 'NONE' && method != 'AES-128') throw HlsDownloadError.protected;
    final format = attrs['KEYFORMAT'];
    if (format != null && format.toLowerCase() != 'identity') throw HlsDownloadError.protected;
    final uri = attrs['URI']?.toLowerCase();
    if (uri != null && uri.startsWith('skd:')) throw HlsDownloadError.protected;
  }

  static String replacingUri(String line, String uri) {
    final start = line.indexOf('URI="');
    if (start < 0) return line;
    final valueStart = start + 5;
    final end = line.indexOf('"', valueStart);
    if (end < 0) return line;
    return line.substring(0, valueStart) + uri + line.substring(end);
  }

  /// The URL path's extension (`ts`, `m4s`, `key` …), `bin` when it has none or an odd one.
  static String fileExtension(String url) {
    final path = StreamContainer.urlPath(url);
    final parts = path.split('/').where((p) => p.isNotEmpty);
    final last = parts.isEmpty ? '' : parts.last;
    final dot = last.lastIndexOf('.');
    if (dot < 0) return 'bin';
    final ext = last.substring(dot + 1).toLowerCase();
    final valid = ext.isNotEmpty && ext.length <= 5 && RegExp(r'^[a-z0-9]+$').hasMatch(ext);
    return valid ? ext : 'bin';
  }
}
