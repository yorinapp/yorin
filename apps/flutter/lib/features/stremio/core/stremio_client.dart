/// Talks to add-ons over [MediaHttp] (port of `MediaCore/Stremio/StremioClient.swift`). Catalogs are cached on disk
/// for 6 h and metas for 24 h; a failed request falls back to a stale cached answer; a 404 means "nothing here".
/// Streams and subtitles are always fetched fresh (their URLs expire) under a timeout. Cache file names are SHA-256
/// hashes of the URL, so configured URLs never appear in them.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../domain/media/media_http.dart';
import '../../../domain/media/media_models.dart';
import 'stremio_addons.dart';
import 'stremio_manifest.dart';
import 'stremio_models.dart';
import 'stremio_routes.dart';
import 'stremio_streams.dart';
import '../../../l10n/l10n.dart';

/// Why an add-on request failed.
sealed class StremioError implements Exception {
  const StremioError();

  /// One line for source health: the Stremio description, else the error's own text.
  static String text(Object error) => error is StremioError ? error.description : '$error';

  String get description;

  @override
  String toString() => description;
}

/// A non-2xx answer other than 404.
class StremioHttpError extends StremioError {
  const StremioHttpError(this.status);
  final int status;

  @override
  String get description => 'HTTP $status';
}

class StremioTimedOut extends StremioError {
  const StremioTimedOut();

  @override
  String get description => currentL10n().browseTimedOut;
}

/// The manifest URL did not return a manifest.
class StremioNotAnAddon extends StremioError {
  const StremioNotAnAddon();

  @override
  String get description => currentL10n().browseNotStremioAddonShort;
}

/// One add-on's part in a request asked of several: its value, or the error that made it add nothing.
class StremioAddonOutcome<T> {
  const StremioAddonOutcome({required this.addon, this.value, this.errorText});
  final StremioAddonRef addon;

  /// Null when the add-on failed or timed out.
  final T? value;
  final String? errorText;

  bool get succeeded => errorText == null;
  String get manifestId => addon.manifest.id;
}

class StremioClient {
  /// [cacheDirectory] null disables the disk cache (no stale fallback either).
  StremioClient({
    required this.http,
    this.cacheDirectory,
    int Function()? now,
    this.streamTimeout = const Duration(seconds: 25),
    this.subtitleTimeout = const Duration(seconds: 12),
    this.userAgent,
  }) : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  /// How long an engine add-on's stream lane waits (native `ENGINE_LANE_TIMEOUT_MS`).
  static const engineStreamTimeout = Duration(seconds: 60);
  static const catalogTtlMs = 6 * 60 * 60 * 1000;
  static const metaTtlMs = 24 * 60 * 60 * 1000;

  final MediaHttp http;
  final Directory? cacheDirectory;
  final int Function() _now;
  final Duration streamTimeout;
  final Duration subtitleTimeout;

  /// `Yorin/<version>` on every add-on call; null sends the HTTP client's own.
  final String? userAgent;

  // Single add-on requests.

  /// Fetches and parses a manifest (never cached). Throws [StremioNotAnAddon] for anything else.
  Future<StremioManifest> manifest(String url) async {
    final manifest = StremioManifest.parse(await _get(url));
    if (manifest == null) throw const StremioNotAnAddon();
    return manifest;
  }

  Future<List<StremioMetaPreview>> catalog(
    String manifestUrl,
    StremioCatalog catalog, {
    List<StremioExtraValue> extras = const [],
  }) async {
    final url = StremioRoutes.catalog(manifestUrl, catalog, extras: extras);
    final body = await _cached(url, catalogTtlMs);
    return body == null ? const [] : StremioParser.catalog(body);
  }

  /// Null when the add-on has no meta for this id.
  Future<StremioMeta?> meta(String manifestUrl, {required String type, required String id}) async {
    final body = await _cached(StremioRoutes.meta(manifestUrl, type: type, id: id), metaTtlMs);
    return body == null ? null : StremioParser.meta(body);
  }

  Future<List<StremioStream>> streams(
    String manifestUrl, {
    required String type,
    required String videoId,
    bool engine = false,
  }) async {
    final url = StremioRoutes.stream(manifestUrl, type: type, videoId: videoId);
    // An engine add-on's lane may collect for a minute (native `StremioProvider.laneTimeout`).
    final timeout = engine && streamTimeout < engineStreamTimeout ? engineStreamTimeout : streamTimeout;
    final body = await withTimeout(timeout, () => _getOrNullOn404(url));
    return body == null ? const [] : StremioParser.streams(body);
  }

  Future<List<StremioSubtitle>> subtitles(
    String manifestUrl, {
    required String type,
    required String videoId,
    StremioFileHints? hints,
  }) async {
    final url = StremioRoutes.subtitles(manifestUrl, type: type, videoId: videoId, hints: hints);
    final body = await withTimeout(subtitleTimeout, () => _getOrNullOn404(url));
    return body == null ? const [] : StremioParser.subtitles(body);
  }

  // Several add-ons.

  /// Asks every add-on in parallel; outcomes come back in the order given. A failing add-on gives an outcome with its
  /// error text and no value. [timeout] null = no extra timeout beyond what [fetch] does.
  static Future<List<StremioAddonOutcome<T>>> ask<T>(
    List<StremioAddonRef> addons,
    Future<T> Function(StremioAddonRef addon) fetch, {
    Duration? timeout,
  }) => Future.wait([
    for (final addon in addons)
      () async {
        try {
          final value = timeout == null ? await fetch(addon) : await withTimeout(timeout, () => fetch(addon));
          return StremioAddonOutcome<T>(addon: addon, value: value);
        } catch (error) {
          return StremioAddonOutcome<T>(addon: addon, errorText: StremioError.text(error));
        }
      }(),
  ]);

  /// Streams from every enabled add-on that answers `stream/<type>/<videoId>`, each under the stream timeout, merged
  /// in position order (duplicate URLs dropped). The outcomes are for source health.
  Future<({StremioStreamResult result, List<StremioAddonOutcome<StremioStreamResult>> outcomes})> streamsFrom(
    List<StremioAddonRef> addons, {
    required String type,
    required String videoId,
  }) async {
    final answering = StremioSelection.answering(addons, resource: 'stream', type: type, id: videoId);
    final outcomes = await ask<StremioStreamResult>(answering, (addon) async {
      final streams = await this.streams(addon.manifestUrl, type: type, videoId: videoId, engine: addon.engine);
      return StremioStreams.map(streams, addonName: addon.name);
    });
    return (result: StremioStreams.merge([for (final o in outcomes) ?o.value]), outcomes: outcomes);
  }

  /// Subtitles from every enabled add-on that answers `subtitles/<type>/<videoId>`, merged in position order and
  /// numbered per language ("English 2").
  Future<({List<SubtitleRef> subtitles, List<StremioAddonOutcome<List<StremioSubtitle>>> outcomes})> subtitlesFrom(
    List<StremioAddonRef> addons, {
    required String type,
    required String videoId,
    StremioFileHints? hints,
  }) async {
    final answering = StremioSelection.answering(addons, resource: 'subtitles', type: type, id: videoId);
    final outcomes = await ask<List<StremioSubtitle>>(
      answering,
      (addon) => subtitles(addon.manifestUrl, type: type, videoId: videoId, hints: hints),
    );
    return (subtitles: StremioStreams.subtitleRefs([for (final o in outcomes) ...?o.value]), outcomes: outcomes);
  }

  // Cache.

  /// The cache file name for a URL: SHA-256 hex.
  static String cacheKey(String url) => sha256.convert(utf8.encode(url)).toString();

  /// Null for a 404. A fresh cache hit skips the network; a failure falls back to a stale hit, else throws.
  Future<Uint8List?> _cached(String url, int ttl) async {
    final dir = cacheDirectory;
    final file = dir == null ? null : File('${dir.path}/${cacheKey(url)}');
    final hit = file == null ? null : _read(file);
    if (hit != null && _now() - hit.savedAtMs < ttl) return hit.body;
    try {
      final body = await _getOrNullOn404(url);
      if (body != null && file != null) _write(file, _now(), body);
      return body;
    } catch (error) {
      if (hit == null) rethrow;
      return hit.body;
    }
  }

  /// File layout: the save time in ms, a newline, then the body.
  static ({int savedAtMs, Uint8List body})? _read(File file) {
    try {
      if (!file.existsSync()) return null;
      final data = file.readAsBytesSync();
      final newline = data.indexOf(0x0A);
      if (newline < 0) return null;
      final stamp = int.tryParse(ascii.decode(data.sublist(0, newline)));
      if (stamp == null) return null;
      return (savedAtMs: stamp, body: Uint8List.fromList(data.sublist(newline + 1)));
    } catch (_) {
      return null;
    }
  }

  static void _write(File file, int savedAtMs, Uint8List body) {
    try {
      file.parent.createSync(recursive: true);
      final out = BytesBuilder()
        ..add(ascii.encode('$savedAtMs\n'))
        ..add(body);
      file.writeAsBytesSync(out.takeBytes(), flush: true);
    } catch (_) {
      // The cache is best effort.
    }
  }

  // HTTP.

  Future<Uint8List> _get(String url) async {
    final body = await _getOrNullOn404(url);
    if (body == null) throw const StremioHttpError(404);
    return body;
  }

  Future<Uint8List?> _getOrNullOn404(String url) async {
    final response = await http.get(url, headers: requestHeaders);
    if (response.status == 404) return null;
    if (response.status < 200 || response.status >= 300) throw StremioHttpError(response.status);
    return response.body;
  }

  /// What every add-on call sends.
  Map<String, String> get requestHeaders => {
    'Accept': 'application/json',
    'User-Agent': ?userAgent,
  };

  /// Runs [operation], giving up with [StremioTimedOut] after [timeout] even if it ignores cancellation.
  static Future<T> withTimeout<T>(Duration timeout, Future<T> Function() operation) =>
      operation().timeout(timeout, onTimeout: () => throw const StremioTimedOut());
}
