// "Master playlist" is the HLS spec term (RFC 8216) and the name every app shares.

/// Turns a resolved stream into a download plan (port of `App/MediaDownloads/MediaDownloadPreparer.swift`): checks
/// the stream answers (an HLS stream must return its playlist, a single file a one-byte range request), picks the
/// variant, writes the local playlists into the item's folder and lists every file to fetch, subtitles included. A
/// candidate that fails is marked in mirror health and the next one is tried, the same order Play would use.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../domain/media/hls_download_plan.dart';
import '../../domain/media/hls_master_parser.dart';
import '../../domain/media/media_models.dart';
import '../../domain/media/mirror_health.dart';
import '../../domain/resilience/rate_pause.dart' show RequestKind;
import '../../domain/resilience/resilient_call.dart';
import 'download_settings.dart';
import 'media_download_models.dart';
import '../../l10n/l10n.dart';

/// What a fetch answered: the body, the final URL, and the headers the preparer reads.
class FetchResult {
  const FetchResult({required this.data, this.statusCode, this.url, this.contentRange, this.contentLength});

  final Uint8List data;
  final int? statusCode;
  final Uri? url;
  final String? contentRange;
  final int? contentLength;
}

/// Fetches [url] with [headers] (and a `Range` when given); throws on a status outside 200-299.
typedef MediaFetch = Future<FetchResult> Function(Uri url, Map<String, String> headers, String? range);

/// The live fetch: `file:` URLs read from disk, the rest through [dio] with a 20 second timeout.
MediaFetch dioMediaFetch(Dio dio, {ResilientCaller? resilient}) => (url, headers, range) async {
  if (url.scheme == 'file') return FetchResult(data: await File.fromUri(url).readAsBytes());
  final response = await (resilient ?? const UnguardedCaller()).call<Response<List<int>>>(
    url,
    RequestKind.download,
    (browserUserAgent) => dio.getUri<List<int>>(
      url,
      options: Options(
        responseType: ResponseType.bytes,
        headers: {
          for (final e in headers.entries)
            if (browserUserAgent == null || e.key.toLowerCase() != 'user-agent') e.key: e.value,
          'User-Agent': ?browserUserAgent,
          'Range': ?range,
        },
        receiveTimeout: const Duration(seconds: 20),
        sendTimeout: const Duration(seconds: 20),
        validateStatus: (_) => true,
      ),
    ),
    (r) => ResponseView(
      status: r.statusCode ?? 0,
      headers: {for (final e in r.headers.map.entries) e.key: e.value.join(', ')},
      body: r.data ?? const [],
    ),
    userAgent: headers['User-Agent'] ?? '',
  );
  final status = response.statusCode ?? 0;
  if (status < 200 || status >= 300) {
    throw DioException.badResponse(statusCode: status, requestOptions: response.requestOptions, response: response);
  }
  final data = response.data ?? const <int>[];
  return FetchResult(
    data: data is Uint8List ? data : Uint8List.fromList(data),
    statusCode: response.statusCode,
    url: response.realUri,
    contentRange: response.headers.value('content-range'),
    contentLength: int.tryParse(response.headers.value('content-length') ?? ''),
  );
};

/// A download's plan: the stream, its entry file, every file to fetch and the playlists to write.
class MediaDownloadPlan {
  MediaDownloadPlan({
    required this.stream,
    required this.entryPath,
    required this.resources,
    required this.subtitles,
    this.expectedBytes,
    required this.playlists,
  });

  final MediaStream stream;
  final String entryPath;
  final List<DownloadResource> resources;
  final List<SavedSubtitle> subtitles;
  final int? expectedBytes;

  /// Local playlists to write, by path.
  final Map<String, String> playlists;
}

/// Why nothing could be planned.
class MediaDownloadFailure implements Exception {
  const MediaDownloadFailure(this.message);

  factory MediaDownloadFailure.noStream(String? reason) =>
      MediaDownloadFailure(
        reason == null ? currentL10n().coreDownloadNoDownloadable : currentL10n().coreDownloadNoDownloadableReason(reason),
      );

  final String message;

  @override
  String toString() => message;
}

class MediaDownloadPreparer {
  MediaDownloadPreparer({required this.fetch, MirrorHealth? health}) : health = health ?? MirrorHealth.shared;

  final MediaFetch fetch;
  final MirrorHealth health;

  /// The first candidate that checks out. [resolve] turns a placeholder (a debrid offer) into its real link first.
  Future<MediaDownloadPlan> planFirst(
    List<MediaStream> candidates, {
    required int? quality,
    required bool subtitles,
    Future<MediaStream> Function(MediaStream stream)? resolve,
  }) async {
    String? lastReason;
    for (final candidate in candidates) {
      try {
        final stream = resolve == null ? candidate : await resolve(candidate);
        final plan = await planStream(stream, quality: quality);
        if (subtitles) _addSubtitles(stream.subtitles, plan);
        return plan;
      } on HlsDownloadError catch (error) {
        lastReason = error.message;
        if (error != HlsDownloadError.protected && error != HlsDownloadError.live) health.recordFailure(candidate.url);
      } on Object catch (error) {
        lastReason = error is MediaDownloadFailure ? error.message : '$error';
        health.recordFailure(candidate.url);
      }
    }
    throw MediaDownloadFailure.noStream(lastReason);
  }

  Future<MediaDownloadPlan> planStream(MediaStream stream, {required int? quality}) async {
    final url = Uri.tryParse(stream.url);
    if (url == null) throw MediaDownloadFailure(currentL10n().coreDownloadBadAddress);
    if (stream.container == StreamContainer.hls) {
      final result = await fetch(url, stream.headers, null);
      return _hlsPlan(stream, url, result.data, quality);
    }
    if (url.scheme == 'file') {
      if (!await File.fromUri(url).exists()) throw MediaDownloadFailure(currentL10n().coreDownloadFileGone);
      return _single(stream, null);
    }
    final range = stream.container == StreamContainer.unknown ? 'bytes=0-1023' : 'bytes=0-0';
    final head = await fetch(url, stream.headers, range);
    final status = head.statusCode;
    if (status != null && (status < 200 || status >= 300)) throw MediaDownloadFailure(currentL10n().coreDownloadStreamRefused);
    if (stream.container == StreamContainer.unknown && isPlaylist(head.data)) {
      final result = await fetch(url, stream.headers, null);
      return _hlsPlan(stream, head.url ?? url, result.data, quality);
    }
    return _single(stream, totalLength(head));
  }

  MediaDownloadPlan _single(MediaStream stream, int? expected) {
    final ext = stream.container == StreamContainer.mp4 ? 'mp4' : _singleExtension(stream.url);
    final path = 'video.$ext';
    return MediaDownloadPlan(
      stream: stream,
      entryPath: path,
      resources: [DownloadResource(url: stream.url, path: path)],
      subtitles: <SavedSubtitle>[],
      expectedBytes: expected,
      playlists: const {},
    );
  }

  static String _singleExtension(String url) {
    final ext = HlsDownloadPlan.fileExtension(url);
    return const ['mp4', 'm4v', 'mov'].contains(ext) ? ext : 'mp4';
  }

  Future<MediaDownloadPlan> _hlsPlan(MediaStream stream, Uri url, Uint8List playlist, int? quality) async {
    if (!isPlaylist(playlist)) throw MediaDownloadFailure(currentL10n().coreDownloadNoPlaylist);
    final text = playlistString(playlist);
    final base = url.toString();
    final master = HlsMasterParser.parse(text, baseUrl: base);
    if (!master.isMaster) {
      final local = HlsDownloadPlan.localize(text, baseUrl: base, folder: '');
      return MediaDownloadPlan(
        stream: stream,
        entryPath: 'index.m3u8',
        resources: [...local.resources],
        subtitles: <SavedSubtitle>[],
        playlists: {'index.m3u8': local.text},
      );
    }
    final variant = HlsDownloadPlan.variant(master, quality: quality);
    final variantUrl = variant == null ? null : Uri.tryParse(variant.url);
    if (variant == null || variantUrl == null) throw HlsDownloadError.empty;
    final renditions = HlsDownloadPlan.renditions(master, variant);
    final playlists = <String, String>{
      'index.m3u8': HlsDownloadPlan.localMaster(text, baseUrl: base, variant: variant, renditions: renditions),
    };
    final resources = <DownloadResource>[];
    await _addMediaPlaylist(variantUrl, 'v', stream.headers, playlists, resources);
    for (final (:rendition, :folder) in renditions) {
      final link = rendition.url;
      final renditionUrl = link == null ? null : Uri.tryParse(link);
      if (renditionUrl == null) continue;
      try {
        await _addMediaPlaylist(renditionUrl, folder, stream.headers, playlists, resources);
      } on HlsDownloadError catch (error) {
        if (error == HlsDownloadError.protected) rethrow;
        playlists['index.m3u8'] = dropping(folder, playlists['index.m3u8']!);
      } on Object {
        // A rendition that won't load is left out of the local master.
        playlists['index.m3u8'] = dropping(folder, playlists['index.m3u8']!);
      }
    }
    return MediaDownloadPlan(
      stream: stream,
      entryPath: 'index.m3u8',
      resources: resources,
      subtitles: <SavedSubtitle>[],
      playlists: playlists,
    );
  }

  /// Fetches a media playlist and adds it, rewritten to `<folder>/index.m3u8`, with its files.
  Future<void> _addMediaPlaylist(
    Uri url,
    String folder,
    Map<String, String> headers,
    Map<String, String> playlists,
    List<DownloadResource> resources,
  ) async {
    final body = await fetch(url, headers, null);
    final local = HlsDownloadPlan.localize(playlistString(body.data), baseUrl: (body.url ?? url).toString(), folder: folder);
    playlists['$folder/index.m3u8'] = local.text;
    resources.addAll(local.resources);
  }

  void _addSubtitles(List<SubtitleRef> refs, MediaDownloadPlan plan) {
    for (final (index, ref) in refs.take(DownloadKeys.mediaSubtitleLimit).indexed) {
      final format = ref.format?.toLowerCase() ?? subtitleFormat(ref.url);
      final path = 'subs/$index.$format';
      plan.resources.add(DownloadResource(url: ref.url, path: path));
      plan.subtitles.add(SavedSubtitle(path: path, label: ref.label, lang: ref.lang, format: format));
    }
  }

  /// The full size from `Content-Range: bytes 0-0/12345`, else the length of a whole-file answer.
  static int? totalLength(FetchResult response) {
    final range = response.contentRange;
    if (range != null) {
      final total = int.tryParse(range.split('/').last.trim());
      if (total != null) return total;
    }
    final length = response.contentLength;
    return response.statusCode == 200 && length != null && length > 1 ? length : null;
  }

  static bool isPlaylist(List<int> data) {
    var i = 0;
    while (i < data.length && i < 32 && const [0xEF, 0xBB, 0xBF, 0x20, 0x0A, 0x0D].contains(data[i])) {
      i++;
    }
    const magic = [0x23, 0x45, 0x58, 0x54, 0x4D, 0x33, 0x55];
    if (data.length < i + magic.length) return false;
    for (var k = 0; k < magic.length; k++) {
      if (data[i + k] != magic[k]) return false;
    }
    return true;
  }

  static String playlistString(List<int> data) {
    try {
      return utf8.decode(data);
    } on FormatException {
      return latin1.decode(data);
    }
  }

  /// The local master without the rendition saved in [folder].
  static String dropping(String folder, String master) =>
      master.split('\n').where((line) => !line.contains('URI="$folder/index.m3u8"')).join('\n');

  /// `vtt`, `srt`, `ass` or `ssa` from the URL, `vtt` when unclear.
  static String subtitleFormat(String url) {
    final ext = HlsDownloadPlan.fileExtension(url);
    return const ['vtt', 'srt', 'ass', 'ssa'].contains(ext) ? ext : 'vtt';
  }
}
