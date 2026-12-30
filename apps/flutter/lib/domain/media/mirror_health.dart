/// Dead mirrors, failover order and downloadable streams (port of `MediaCore/MirrorHealth.swift`).
library;

import 'media_models.dart';
import 'stream_ranker.dart';

/// Which stream hosts are failing right now. A host with `threshold` failures within `window` is a dead mirror
/// until one of its streams plays or the failures age out. Playback and downloads share one (`MirrorHealth.shared`),
/// kept in memory for the app's lifetime, the same rule as the other apps.
class MirrorHealth {
  MirrorHealth();

  static const window = Duration(minutes: 10);
  static const threshold = 2;

  /// The app-wide instance.
  static final MirrorHealth shared = MirrorHealth();

  final Map<String, List<DateTime>> _failures = {};

  /// The host a stream URL is served from (lowercased), null for URLs without one (`file:`).
  static String? host(String url) {
    final uri = Uri.tryParse(url);
    final host = uri?.host.toLowerCase();
    if (host == null || host.isEmpty) return null;
    return host;
  }

  void recordFailure(String url, {DateTime? at}) {
    final h = host(url);
    if (h == null) return;
    final date = at ?? DateTime.now();
    final recent = (_failures[h] ?? const []).where((d) => date.difference(d) < window).toList();
    _failures[h] = [...recent, date];
  }

  /// One of the host's streams played: it is healthy again.
  void recordSuccess(String url) {
    final h = host(url);
    if (h == null) return;
    _failures.remove(h);
  }

  bool isDead(String url, {DateTime? now}) {
    final h = host(url);
    final list = h == null ? null : _failures[h];
    if (list == null) return false;
    final at = now ?? DateTime.now();
    return list.where((d) => at.difference(d) < window).length >= threshold;
  }

  void reset() => _failures.clear();
}

/// The order the player tries streams in: the ranker's order with streams on dead mirrors moved to the end, still
/// tried, just last. Unsupported and uncached debrid streams stay where the ranker put them (after every playable one).
abstract final class FailoverOrder {
  static List<RankedStream> order(List<RankedStream> ranked, bool Function(MediaStream) isDead) {
    final playable = ranked.where((r) => r.autoplay).toList();
    final rest = ranked.where((r) => !r.autoplay);
    return [
      ...playable.where((r) => !isDead(r.stream)),
      ...playable.where((r) => isDead(r.stream)),
      ...rest,
    ];
  }

  /// New streams from a fallback lookup, after the ones already listed (by URL), ranked among themselves.
  static List<RankedStream> appending(
    List<MediaStream> extra,
    List<RankedStream> current,
    StreamPreferences preferences,
    bool Function(MediaStream) isDead,
  ) {
    final seen = {for (final r in current) r.stream.url};
    final fresh = extra.where((s) => seen.add(s.url)).toList();
    return [...current, ...order(StreamRanker.rank(fresh, preferences), isDead)];
  }
}

/// Which streams can be downloaded, best first: the same order Play uses, with the download quality instead of the
/// playback quality and dead mirrors last. Only HLS and single files over `http(s)` (or `file:`).
abstract final class DownloadStreamChoice {
  /// MKV is refused like on iOS: offline files must open in every engine the app ships.
  static bool isDownloadable(MediaStream stream) {
    final scheme = Uri.tryParse(stream.url)?.scheme.toLowerCase() ?? '';
    if (!const ['http', 'https', 'file'].contains(scheme)) return false;
    return stream.container != StreamContainer.mkv;
  }

  static List<MediaStream> candidates(
    List<MediaStream> streams,
    StreamPreferences preferences,
    bool Function(MediaStream) isDead,
  ) {
    final ranked = StreamRanker.rank(streams.where(isDownloadable).toList(), preferences);
    return [
      for (final r in FailoverOrder.order(ranked, isDead))
        if (r.supported) r.stream,
    ];
  }
}
