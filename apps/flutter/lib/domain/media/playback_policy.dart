/// What the player does when a stream fails, starts slowly or stalls (`docs/streaming-reliability.md`, "Playback
/// errors"; fixture `playback/error-policy.json`; iOS `PlaybackPolicy.swift`). Pure: the player feeds it facts and acts
/// on the answer.
library;

enum FailureKind { network, timeout, reset, http, decoder, unsupported }

enum PlaybackPhase { starting, playing }

enum RecoveryAction {
  /// Reopen the same stream at the same position.
  retry,

  /// Rebuild the engine, then reopen the same stream at the same position.
  rebuild,

  /// Open the same stream in the other engine.
  switchEngine,

  /// Ask the stream's add-on again for a fresh link, then reopen at the same position.
  refreshLink,

  /// Move on to the next stream.
  failover,
}

enum StallAction { seekPastBuffer, rebuild, failover }

class StreamFailure {
  const StreamFailure({
    required this.kind,
    this.status,
    required this.phase,
    this.retriesUsed = 0,
    this.engineSwitchAvailable = false,
    this.urlHasExpiringCredentials = false,
    this.linkRefreshed = false,
  });

  final FailureKind kind;
  final int? status;
  final PlaybackPhase phase;

  /// Transient retries already made for this stream.
  final int retriesUsed;
  final bool engineSwitchAvailable;
  final bool urlHasExpiringCredentials;

  /// The link was refreshed from the add-on once already.
  final bool linkRefreshed;
}

class RecoveryDecision {
  const RecoveryDecision(this.action, this.delayMs, {required this.recordMirrorFailure});

  final RecoveryAction action;
  final int delayMs;

  /// Only a failover counts against the stream's host in `MirrorHealth`.
  final bool recordMirrorFailure;
}

abstract final class PlaybackPolicy {
  static const maxRetries = 2;
  static const retryDelayMs = 1500;
  static const noGrowthLimitMs = 20000;
  static const startCapMs = 60000;
  static const longStartCapMs = 90000;
  static const largeFileBytes = 15 * 1073741824;
  static const stallSeekAheadMs = 500;

  /// Permanent: decoder and unsupported-format errors, HTTP 4xx but 408 and 429. Transient: network, timeout, reset,
  /// 5xx, 408, 429 and an HTTP error without a status.
  static bool isPermanent(FailureKind kind, int? status) => switch (kind) {
    FailureKind.decoder || FailureKind.unsupported => true,
    FailureKind.http => status != null && status >= 400 && status < 500 && status != 408 && status != 429,
    FailureKind.network || FailureKind.timeout || FailureKind.reset => false,
  };

  /// A signed, expiring link: a query parameter named token, sig, signature, expires, exp or X-Amz-* (any case).
  static bool hasExpiringCredentials(String url) {
    final beforeFragment = url.split('#').first;
    final mark = beforeFragment.indexOf('?');
    if (mark < 0) return false;
    return beforeFragment.substring(mark + 1).split('&').any((part) {
      final name = part.split('=').first.toLowerCase();
      return const {'token', 'sig', 'signature', 'expires', 'exp'}.contains(name) || name.startsWith('x-amz-');
    });
  }

  static RecoveryDecision decide(StreamFailure f) {
    if (!isPermanent(f.kind, f.status)) {
      if (f.retriesUsed < maxRetries) {
        return RecoveryDecision(
          f.retriesUsed == 0 ? RecoveryAction.retry : RecoveryAction.rebuild,
          retryDelayMs,
          recordMirrorFailure: false,
        );
      }
      return const RecoveryDecision(RecoveryAction.failover, 0, recordMirrorFailure: true);
    }
    final status = f.kind == FailureKind.http ? f.status : null;
    if ((status == 403 || status == 410) && f.urlHasExpiringCredentials && !f.linkRefreshed) {
      return const RecoveryDecision(RecoveryAction.refreshLink, 0, recordMirrorFailure: false);
    }
    // A 404 or 410 means the file is gone: another engine can't help.
    if (f.phase == PlaybackPhase.starting && f.engineSwitchAvailable && status != 404 && status != 410) {
      return const RecoveryDecision(RecoveryAction.switchEngine, 0, recordMirrorFailure: false);
    }
    return const RecoveryDecision(RecoveryAction.failover, 0, recordMirrorFailure: true);
  }

  /// MPEG-TS: the container says so or the URL path ends in `.ts`.
  static bool isMpegTs(String url, String? container) =>
      container == 'mpegts' || url.split('#').first.split('?').first.toLowerCase().endsWith('.ts');

  /// How long a start may take: 90 s for MPEG-TS, files of 15 GiB or more and 4K remuxes, else 60 s.
  static int startCap({required String url, String? container, int? sizeBytes, int? height, bool remux = false}) {
    final long = isMpegTs(url, container) || (sizeBytes ?? 0) >= largeFileBytes || ((height ?? 0) >= 2160 && remux);
    return long ? longStartCapMs : startCapMs;
  }

  /// The start watchdog: fail after 20 s without buffer growth or at the cap.
  static bool startTimedOut({required int elapsedMs, required int sinceBufferGrowthMs, required int capMs}) =>
      sinceBufferGrowthMs >= noGrowthLimitMs || elapsedMs >= capMs;

  /// A stall during playback: first seek just past the buffered edge, then rebuild once at the same position, then
  /// fail over. The position is null for failover.
  static (StallAction, int?) stall({required int stallsHandled, required int positionMs, required int bufferedEndMs}) =>
      switch (stallsHandled) {
        0 => (StallAction.seekPastBuffer, (positionMs > bufferedEndMs ? positionMs : bufferedEndMs) + stallSeekAheadMs),
        1 => (StallAction.rebuild, positionMs),
        _ => (StallAction.failover, null),
      };
}

/// What kind of provider a stream comes from, in the order failover tries other providers: extension sources
/// (CloudStream, Aniyomi, mediaApi extensions), then add-on streams (web and debrid), then torrents (P2P).
enum FailoverKind {
  extension,
  addon,
  torrent;

  /// The fixture's `kind`; anything else (or nothing) counts as an add-on.
  static FailoverKind parse(String? raw) => switch (raw) {
    'extension' => extension,
    'torrent' => torrent,
    _ => addon,
  };
}

/// A stream failover may try (`FailoverCandidates`).
class FailoverCandidate {
  const FailoverCandidate({
    required this.id,
    required this.provider,
    this.kind = FailoverKind.addon,
    this.infoHash,
    this.fileIdx,
    this.uncachedDebrid = false,
  });

  final String id;
  final String provider;
  final FailoverKind kind;
  final String? infoHash;
  final int? fileIdx;
  final bool uncachedDebrid;

  String? get _torrentKey {
    final hash = infoHash;
    if (hash == null || hash.isEmpty) return null;
    return '$provider\u0000${hash.toLowerCase()}\u0000${fileIdx ?? '-'}';
  }
}

/// The streams automatic failover tries next (`docs/streaming-reliability.md`, "Failover"; fixture
/// `playback/failover.json`): the failed stream's provider first, then the other providers by kind (extension sources,
/// then add-on streams, then torrents), each in rank order. Streams already tried, uncached debrid streams and another
/// copy of a torrent file already tried from the same provider are left out.
abstract final class FailoverCandidates {
  /// [candidates] in rank order; [failed] counts as tried.
  static List<FailoverCandidate> next({
    required FailoverCandidate failed,
    required List<FailoverCandidate> candidates,
    required List<FailoverCandidate> tried,
  }) {
    final all = [...tried, failed];
    final ids = {for (final c in all) c.id};
    final keys = {for (final c in all) ?c._torrentKey};
    final usable = [
      for (final c in candidates)
        if (!ids.contains(c.id) && !c.uncachedDebrid && !(c._torrentKey != null && keys.contains(c._torrentKey))) c,
    ];
    return [
      ...usable.where((c) => c.provider == failed.provider),
      for (final kind in FailoverKind.values) ...usable.where((c) => c.provider != failed.provider && c.kind == kind),
    ];
  }
}

/// An engine's error text as a [FailureKind] and HTTP status, for [PlaybackPolicy.decide]. The engines report errors
/// as text (mpv's "HTTP error 403 Forbidden", "Connection timed out", "Failed to recognize file format"; Media3's
/// "Response code: 404"). Text that names no status, network problem or decoder reads as [FailureKind.unsupported]
/// (permanent), so an unknown error fails over as it always did.
abstract final class PlaybackErrorText {
  static final _status = RegExp(r'\b(?:http|status|response code|code|error)\D{0,12}([1-5]\d\d)\b', caseSensitive: false);
  static final _reason = RegExp(
    r'\b([45]\d\d)\s+(?:forbidden|not found|gone|unauthorized|bad request|too many requests|request timeout|'
    r'internal server error|bad gateway|service unavailable|gateway timeout|upgrade required|precondition required)',
    caseSensitive: false,
  );
  static final _timeout = RegExp(r'timed out|timeout|-1001\b', caseSensitive: false);
  static final _reset = RegExp(
    r'reset|broken pipe|connection (?:was )?(?:closed|aborted|lost)|end of file|unexpected eof|-1005\b',
    caseSensitive: false,
  );
  static final _network = RegExp(
    r'network|offline|internet connection|unreachable|connection refused|unknownhost|unable to resolve|'
    r'failed to resolve|no route to host|connectexception|socketexception|nsurlerrordomain|-100[2-9]|-1200',
    caseSensitive: false,
  );
  static final _decoder = RegExp(r'decod|codec', caseSensitive: false);

  static (FailureKind, int?) classify(String message) {
    final status = int.tryParse(_reason.firstMatch(message)?.group(1) ?? _status.firstMatch(message)?.group(1) ?? '');
    if (status != null && status >= 400) return (FailureKind.http, status);
    if (_timeout.hasMatch(message)) return (FailureKind.timeout, null);
    if (_reset.hasMatch(message)) return (FailureKind.reset, null);
    if (_network.hasMatch(message)) return (FailureKind.network, null);
    if (_decoder.hasMatch(message)) return (FailureKind.decoder, null);
    return (FailureKind.unsupported, null);
  }
}
