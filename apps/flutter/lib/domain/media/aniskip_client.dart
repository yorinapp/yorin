/// Opening/ending/recap times from AniSkip (port of `MediaCore/AniSkipClient.swift`), cached in memory for seven
/// days per (MAL id, episode). Any failure (network, bad JSON, other statuses) gives an empty list.
library;

import 'dart:convert';

import 'media_http.dart';
import 'media_models.dart';
import 'skip_logic.dart';

class AniSkipClient {
  AniSkipClient({required this.http, int Function()? now})
    : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  static const cacheTtlMs = 7 * 24 * 60 * 60 * 1000;

  final MediaHttp http;
  final int Function() _now;
  final Map<String, ({int savedAtMs, List<SkipSegment> segments})> _cache = {};
  final Map<String, Future<List<SkipSegment>>> _inFlight = {};

  /// `episode` is relative to the MAL entry (see `EpisodeMapping.trackerEpisode`).
  static String url({required int malId, required int episode, required int durationMs}) =>
      'https://api.aniskip.com/v2/skip-times/$malId/$episode'
      '?types=op&types=ed&types=mixed-op&types=mixed-ed&types=recap'
      '&episodeLength=${(durationMs < 0 ? 0 : durationMs) ~/ 1000}';

  static String cacheKey({required int malId, required int episode}) => 'aniskip:$malId:$episode';

  /// Segments from an AniSkip body: nothing unless `found` is true; unknown types and broken intervals dropped;
  /// seconds rounded to milliseconds; then `SkipLogic.sanitize`.
  static List<SkipSegment> parse(String body, {required int durationMs}) {
    Object? root;
    try {
      root = jsonDecode(body);
    } on FormatException {
      return const [];
    }
    if (root is! Map || root['found'] != true) return const [];
    final results = root['results'];
    if (results is! List) return const [];
    final segments = <SkipSegment>[];
    for (final result in results) {
      if (result is! Map) continue;
      final rawType = result['skipType'];
      final type = rawType is String ? SkipLogic.classify(rawType) : null;
      final interval = result['interval'];
      if (type == null || interval is! Map) continue;
      final start = interval['startTime'];
      final end = interval['endTime'];
      if (start is! num || end is! num) continue;
      segments.add(SkipSegment(type: type, startMs: (start * 1000).round(), endMs: (end * 1000).round()));
    }
    return SkipLogic.sanitize(segments, durationMs);
  }

  Future<List<SkipSegment>> skipTimes({required int malId, required int episode, required int durationMs}) {
    final key = cacheKey(malId: malId, episode: episode);
    final hit = _cache[key];
    if (hit != null && _now() - hit.savedAtMs < cacheTtlMs) return Future.value(hit.segments);
    return _inFlight[key] ??= _fetch(key, malId, episode, durationMs).whenComplete(() {
      // A block body: `=> _inFlight.remove(key)` would hand whenComplete this very future to wait for, and it
      // would never complete.
      _inFlight.remove(key);
    });
  }

  Future<List<SkipSegment>> _fetch(String key, int malId, int episode, int durationMs) async {
    final MediaHttpResponse response;
    try {
      response = await http.get(
        url(malId: malId, episode: episode, durationMs: durationMs),
        headers: const {'Accept': 'application/json'},
      );
    } catch (_) {
      return const [];
    }
    // AniSkip answers 404 with `found: false` for episodes it does not know; that is a real (empty) answer.
    if (response.status != 200 && response.status != 404) return const [];
    final segments = parse(response.text, durationMs: durationMs);
    _cache[key] = (savedAtMs: _now(), segments: segments);
    return segments;
  }
}
