part of 'player_model.dart';

/// A listed torrent waiting for the one-time explanation, with where it was going to start.
class TorrentConsent {
  const TorrentConsent({required this.stream, required this.atMs});
  final MediaStream stream;
  final int atMs;
}

/// Torrents and TorBox offers in the player (iOS `PlayerModel+Torrent.swift` and `PlayerModel+P2P.swift`): the offer
/// path, which streams failover may start on its own, P2P from one episode to the next, retries, the failover notice
/// that stays readable, and the loading line while a torrent opens.
extension PlayerModelP2P on PlayerModel {
  /// How long a failover notice stays at least.
  static const noticeSeconds = 4.0;

  /// How often the opening torrent's status is read.
  static const torrentPollSeconds = 1.0;

  /// How long a torrent may stall.
  static const torrentStallSeconds = 60.0;

  PlayerOffers? get offers => deps.offers;

  bool isOfferUrl(String? url) => offers?.isOffer(url) ?? false;

  bool isTorrentOfferUrl(String? url) => offers?.isTorrentOffer(url) ?? false;

  /// Whether [stream] is a P2P torrent (listed, or started and open).
  bool isP2P(MediaStream? stream) {
    final url = stream?.url;
    if (url == null) return false;
    return isTorrentOfferUrl(url) || (offers?.isTorrent(url) ?? false);
  }

  /// The active stream is a torrent (P2P chip, longer timers).
  bool get isTorrentActive => offers?.isTorrent(activeStream?.url) ?? false;

  /// How long [stream] may take to start. A torrent first resolves its magnet and finds peers, also while it is still
  /// a listed offer being started.
  double startDeadline(MediaStream? stream) =>
      P2PStartRule.deadline(isP2P: isP2P(stream), webSeconds: watchdogSeconds);

  // MARK: Failover candidates

  /// The stream failover may move on to: supported, not tried, from the locked source while there is one, and for a
  /// P2P torrent, fitting in free space and only while P2P hasn't given up this episode.
  bool canFailOver(RankedStream ranked) {
    // An uncached debrid stream is listed but never started on its own.
    if (!ranked.autoplay || triedStreams.contains(ranked.stream.url)) return false;
    final locked = activeLock;
    if (locked != null && !StreamProvider.matches(ranked.stream.label, locked)) return false;
    if (!isTorrentOfferUrl(ranked.stream.url)) return true;
    return !p2pFailed && offers?.spaceProblem(ranked.stream.url) == null;
  }

  /// Whether [ranked] may be the first stream Play starts: supported, from the locked source when there is one, and
  /// for a P2P torrent, fitting in free space.
  bool canStartFirst(RankedStream ranked) {
    if (!ranked.autoplay) return false;
    final lock = activeLock;
    if (lock != null && !StreamProvider.matches(ranked.stream.label, lock)) return false;
    return !isTorrentOfferUrl(ranked.stream.url) || offers?.spaceProblem(ranked.stream.url) == null;
  }

  /// Listed torrents only after every web and debrid stream.
  List<RankedStream> torrentsLast(List<RankedStream> list) => [
    ...list.where((r) => !isTorrentOfferUrl(r.stream.url)),
    ...list.where((r) => isTorrentOfferUrl(r.stream.url)),
  ];

  // MARK: Same source next episode

  /// What [stream] is for [SameSourceRule]: its provider, P2P or not, height, and for a torrent its size and release
  /// group. Null without a label.
  StreamTrait? traitOf(MediaStream stream) {
    final c = candidateFor(stream);
    final provider = StreamProvider.name(c.label);
    if (provider == null) return null;
    return StreamTrait(
      provider: provider,
      isP2P: c.isP2P,
      resolution: c.resolution,
      sizeBytes: c.sizeBytes,
      releaseGroup: c.releaseGroup,
    );
  }

  SourceCandidate candidateFor(MediaStream stream) {
    final torrent = offers?.torrentFor(stream.url);
    final p2p = isP2P(stream);
    return SourceCandidate(
      label: stream.label,
      isP2P: p2p,
      resolution: StreamRanker.qualityHeight(stream.quality ?? torrent?.quality),
      sizeBytes: torrent == null ? null : TorrentSpace.sizeOf(torrent),
      releaseGroup: StreamProvider.releaseGroup(torrent?.filename ?? torrent?.name),
      fits: !p2p || !isTorrentOfferUrl(stream.url) || offers?.spaceProblem(stream.url) == null,
    );
  }

  /// Another episode starts: it prefers what this one played on (provider, P2P or not, quality), and this one's
  /// torrent closes now (with its data), so its space is free for the next one.
  void carryP2PToNextEpisode() {
    carriedTrait = lastPlayedTrait ?? carriedTrait;
    offers?.keepOnly(null);
  }

  /// [ordered] with the carried provider and kind first ([SameSourceRule]), unless a stream was picked for this
  /// episode.
  List<RankedStream> preferringCarriedSource(List<RankedStream> ordered) {
    final trait = carriedTrait;
    if (trait == null || picksStream(episode)) return ordered;
    return SameSourceRule.order(ordered, previous: trait, describe: (r) => candidateFor(r.stream));
  }

  // MARK: Offers

  /// A listed offer, started now: a P2P torrent (the one-time explanation first, then the engine) or a TorBox stream
  /// (its HTTPS link fetched from TorBox). Its stream then loads; a failure moves on to the next stream like any other.
  Future<void> loadOffer(MediaStream offer, {required int atMs, bool resumed = false}) async {
    loadToken += 1;
    final token = loadToken;
    watchdogTimer?.cancel();
    stallTimer?.cancel();
    triedStreams = {...triedStreams, offer.url};
    activeStream = offer;
    activeOfferUrl = offer.url;
    final provider = StreamProvider.name(offer.label);
    if (isTorrentOfferUrl(offer.url) && provider != null) p2pAttempts.didStart(offer.url, provider: provider);
    torrentStatusTimer?.cancel();
    torrentStatus = null;
    streamStarted = false;
    phase = PlayerPhase.loading;
    pendingStartMs = atMs;
    changed();
    final source = offers;
    if (source == null) {
      streamFailed(currentL10n().mediaNeedsTorrentEngine);
      return;
    }
    if (isTorrentOfferUrl(offer.url) && !source.acknowledged) {
      torrentConsent = TorrentConsent(stream: offer, atMs: atMs);
      changed();
      return;
    }
    // Starting has a deadline too (a TorBox link that never comes): never an endless spinner.
    startWatchdog(token);
    final MediaStream started;
    try {
      started = await source.start(offer.url);
    } on Object catch (error) {
      if (token == loadToken) streamFailed(_reason(error));
      return;
    }
    // A torrent no load took is closed by the torrent watchdog.
    if (token != loadToken) return;
    await load(started, atMs: atMs, resumed: resumed);
  }

  static String _reason(Object error) {
    final text = error.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  /// The explanation was accepted (the torrent starts) or cancelled (the next stream, if any).
  void answerTorrentConsent(bool accepted) {
    final consent = torrentConsent;
    if (consent == null) return;
    torrentConsent = null;
    changed();
    if (!accepted) {
      streamFailed(currentL10n().mediaTorrentNeedsOk);
      return;
    }
    unawaited(() async {
      await offers?.acknowledge();
      await loadOffer(consent.stream, atMs: consent.atMs);
    }());
  }

  /// The listed P2P torrent the active stream started from (or is), in this episode's list.
  RankedStream? get activeP2POffer {
    final url = isTorrentOfferUrl(activeOfferUrl) ? activeOfferUrl : activeStream?.url;
    if (url == null || !isTorrentOfferUrl(url)) return null;
    return streams.where((s) => s.stream.url == url).firstOrNull;
  }

  /// A P2P torrent failed with [message]: started again once, or the add-on's next torrent ([P2PRetryRule]), with the
  /// notice. False when the add-on is done and failover goes on to other sources as before.
  bool continueP2P(String message, int position) {
    final offer = activeP2POffer;
    final provider = StreamProvider.name(offer?.stream.label);
    if (offer == null || provider == null) return false;
    p2pAttempts.didStart(offer.stream.url, provider: provider);
    final candidates = [
      for (final s in streams)
        if (s.supported && isTorrentOfferUrl(s.stream.url))
          P2PCandidate(
            key: s.stream.url,
            label: s.stream.label,
            fits: offers?.spaceProblem(s.stream.url) == null,
            tried: triedStreams.contains(s.stream.url),
          ),
    ];
    final step = P2PRetryRule.step(
      failedKey: offer.stream.url,
      provider: provider,
      failure: P2PFailure.classify(message),
      attempts: p2pAttempts,
      candidates: candidates,
    );
    switch (step) {
      case P2PFallBack():
        return false;
      case P2PRetry(:final key):
        p2pAttempts.retried.add(key);
        announce(P2PRetryRule.notice(step, provider: provider) ?? '');
        // From scratch: the torrent closes (with its data) before it opens again.
        offers?.keepOnly(null);
        unawaited(loadOffer(offer.stream, atMs: position));
        return true;
      case P2PNext(:final key):
        final next = streams.where((s) => s.stream.url == key).firstOrNull;
        if (next == null) return false;
        announce(P2PRetryRule.notice(step, provider: provider) ?? '');
        unawaited(load(next.stream, atMs: position));
        return true;
    }
  }

  // MARK: Notices

  /// A failover notice ("P2P failed: Not enough free space… · trying X…"): it stays at least [noticeSeconds] and until
  /// the next stream starts, and plain flashes don't cover it meanwhile.
  void announce(String message) {
    heldNotice = null;
    flash(message);
    heldNotice = deps.now();
    toastTimer?.cancel();
    if (!autoTimers) return;
    toastTimer = Timer(Duration(milliseconds: (noticeSeconds * 1000).round()), releaseNoticeIfDue);
  }

  /// The notice goes once it has shown long enough and the next stream started (or the dead end says why).
  void releaseNoticeIfDue() {
    final shown = heldNotice;
    if (shown == null) return;
    if (deps.now().difference(shown).inMilliseconds < noticeSeconds * 1000) return;
    if (!streamStarted && !isDeadEnd) return;
    heldNotice = null;
    toast = null;
    changed();
  }

  /// The dead end shows the reason itself: the notice goes at once.
  void dropNotice() {
    if (heldNotice == null) return;
    heldNotice = null;
    toastTimer?.cancel();
    toast = null;
  }

  // MARK: Opening a torrent

  /// Reads the active torrent's status every second until it plays: the loading line shows it, and a torrent the
  /// engine gave up on fails at once with that reason instead of waiting for the player's timeout.
  void watchTorrentStatus() {
    torrentStatusTimer?.cancel();
    torrentStatus = null;
    final url = activeStream?.url;
    final source = offers;
    if (!isTorrentActive || url == null || source == null) return;
    final token = loadToken;
    Future<void> poll() async {
      final status = await source.status(url);
      if (closed || token != loadToken) return;
      torrentStatus = status;
      changed();
      if (status?.phase == TorrentPhase.failed && !streamStarted) {
        streamFailed(status?.error ?? currentL10n().mediaTorrentFailed);
        return;
      }
      if (streamStarted) return;
      if (!autoTimers) return;
      torrentStatusTimer = Timer(Duration(milliseconds: (torrentPollSeconds * 1000).round()), () => unawaited(poll()));
    }

    unawaited(poll());
  }

  /// Under the spinner while a torrent opens; null otherwise.
  String? get torrentLoadingLine {
    final active = activeStream;
    if (streamStarted || isDeadEnd || active == null) return null;
    if (phase != PlayerPhase.loading && phase != PlayerPhase.resolving) return null;
    if (isTorrentOfferUrl(active.url)) return TorrentLoadingLine.gettingInfo;
    if (!isTorrentActive) return null;
    return TorrentLoadingLine.of(torrentStatus);
  }
}
