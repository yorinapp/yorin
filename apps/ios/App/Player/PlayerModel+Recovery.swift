import Foundation
import MediaCore

/// Recovering a stream before giving it up (`docs/streaming-reliability.md`, "Playback errors"): the policy decides,
/// this carries it out. A failure goes to the next stream only when the decision is failover.
extension PlayerModel {
    /// The engine, the watchdog or a stall reported `failure` for the active stream.
    func recover(from failure: EngineFailureClass, message: String) {
        guard let stream = activeStream, !StreamOffers.isOffer(stream.url) else {
            streamFailed(message)
            return
        }
        // A downloaded copy or a torrent's loopback file: no retries or link refresh, but a file AVPlayer can't open
        // still gets the other engine once before the next stream.
        if MediaDownloadCenter.isLocal(stream) || TorrentStreaming.shared.isTorrent(stream.url) {
            guard !streamStarted, engine.canSwitchEngine, localEngineSwitched.insert(stream.url).inserted else {
                streamFailed(message)
                return
            }
            flash("Trying again…")
            let position = currentResumePoint
            prepareReopen(atMs: position)
            guard engine.switchEngine(startMs: position) else {
                streamFailed(message)
                return
            }
            startWatchdog(token: loadToken)
            return
        }
        // 403 or 428 on the browser User-Agent we added: once more with the platform's own, and the host remembered.
        if let status = failure.status, StreamUserAgent.retriesWithPlainAgent(status: status),
           !stream.headers.keys.contains(where: { $0.lowercased() == "user-agent" }),
           let host = URL(string: stream.url)?.host(), !PlainAgentHosts.shared.contains(host: host),
           plainAgentRetried.insert(stream.url).inserted {
            PlainAgentHosts.shared.remember(host: host)
            let position = currentResumePoint
            let token = loadToken
            Task { [weak self] in
                guard let self, token == loadToken else { return }
                await reopen(stream, atMs: position, rebuild: false)
            }
            return
        }
        let phase: PlaybackPolicy.Phase = streamStarted ? .playing : .starting
        let decision = recovery.decide(
            failure,
            phase: phase,
            engineSwitchPossible: engine.canSwitchEngine,
            url: stream.url
        )
        playerLog.info(
            "Recover: \(decision.action.rawValue, privacy: .public) after \(failure.kind.rawValue, privacy: .public) \(failure.status ?? 0)"
        )
        let position = currentResumePoint
        switch decision.action {
        case .failover:
            streamFailed(message, recordMirror: decision.recordMirrorFailure)
        case .retry, .rebuild:
            watchdogTask?.cancel()
            stallTask?.cancel()
            flash("Reconnecting…")
            let rebuild = decision.action == .rebuild
            let token = loadToken
            recoveryTask?.cancel()
            recoveryTask = Task { [weak self] in
                guard let self else { return }
                let delay = autoTimers ? decision.delayMs : retryDelayMs
                if delay > 0 {
                    try? await Task.sleep(for: .milliseconds(delay))
                }
                guard !Task.isCancelled, token == loadToken else { return }
                await reopen(stream, atMs: position, rebuild: rebuild)
            }
        case .switchEngine:
            flash("Trying again…")
            prepareReopen(atMs: position)
            guard engine.switchEngine(startMs: position) else {
                streamFailed(message, recordMirror: true)
                return
            }
            startWatchdog(token: loadToken)
        case .refreshLink:
            watchdogTask?.cancel()
            stallTask?.cancel()
            flash("Trying again…")
            let token = loadToken
            recoveryTask?.cancel()
            recoveryTask = Task { [weak self] in
                await self?.refreshLink(of: stream, atMs: position, token: token, message: message)
            }
        }
    }

    /// Opens the same stream again at `atMs`; `rebuild` drops what the engine held first.
    func reopen(_ stream: MediaStream, atMs: Int64, rebuild: Bool) async {
        loadToken += 1
        let token = loadToken
        prepareReopen(atMs: atMs)
        guard let item = await makeItem(stream), token == loadToken else { return }
        if rebuild {
            engine.rebuild()
        }
        engine.load(item, startMs: atMs)
        startWatchdog(token: token)
    }

    /// The state a reopened stream starts from; the viewer's audio and subtitle choices stay.
    func prepareReopen(atMs: Int64) {
        streamStarted = false
        phase = .loading
        isBuffering = false
        audioApplied = false
        pendingStartMs = atMs
        resumeVerified = atMs <= 0
        announceResume = false
        reselectSubtitle = selectedSubtitle
        stallTask?.cancel()
    }

    /// An expired link (403 or 410 on a signed URL): ask the stream's add-on again, find the same stream in the answer
    /// and open it at the same position. Not found or failed: the next stream.
    func refreshLink(of stream: MediaStream, atMs position: Int64, token: Int, message: String) async {
        // A TorBox link: forget it so the next start resolves a fresh one.
        if let offer = activeOfferURL, TorBoxStreams.isPlaceholder(offer) {
            await TorBoxService.shared.forgetLink(forStarted: stream.url)
            guard token == loadToken else { return }
            await loadOffer(streams.first { $0.stream.url == offer }?.stream ?? stream, atMs: position, resumed: false)
            return
        }
        let fresh = try? await withTimeout(resolveSeconds) { try await self.resolveStreams(self.episode, notify: false) }
        guard token == loadToken else { return }
        guard let fresh, let match = StreamRefresh.match(stream, in: fresh) else {
            streamFailed(message, recordMirror: true)
            return
        }
        if let index = streams.firstIndex(where: { $0.stream.url == stream.url }) {
            streams[index] = RankedStream(stream: match, supported: streams[index].supported)
        }
        activeStream = match
        triedStreams.insert(match.url)
        await reopen(match, atMs: position, rebuild: false)
    }

    // MARK: Start watchdog

    /// Polls the engine's buffer while a web stream opens: fails after 20 s without growth, or at the cap (60 s, 90 s for
    /// MPEG-TS and very large files).
    func pollStart(token: Int, stream: MediaStream?) {
        startedOpeningAt = now()
        lastGrowthAt = startedOpeningAt
        lastLoadedMs = 0
        let cap = PlaybackPolicy.startCapMs(
            url: stream?.url ?? "",
            container: stream?.container.rawValue,
            sizeBytes: stream?.sizeBytes,
            height: stream?.quality.flatMap { Int($0.filter(\.isNumber)) },
            remux: stream?.quality?.lowercased().contains("remux") ?? false
        )
        guard autoTimers else { return }
        watchdogTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled, token == loadToken, !streamStarted else { return }
                if startTimedOut(capMs: cap) {
                    watchdogTimedOut()
                    return
                }
            }
        }
    }

    /// Whether the start has gone too long; samples the engine's buffer.
    func startTimedOut(capMs: Int) -> Bool {
        let current = now()
        let loaded = engine.loadedMs
        if loaded > lastLoadedMs {
            lastLoadedMs = loaded
            lastGrowthAt = current
        }
        return PlaybackPolicy.startTimedOut(
            elapsedMs: Int(current.timeIntervalSince(startedOpeningAt) * 1000),
            sinceBufferGrowthMs: Int(current.timeIntervalSince(lastGrowthAt) * 1000),
            capMs: capMs
        )
    }

    /// The start watchdog fired: a timeout, handled like any transient failure (retry, then the next stream).
    func watchdogTimedOut() {
        guard !streamStarted else { return }
        recover(from: EngineFailureClass(kind: .timeout), message: "The stream took too long to start")
    }

    // MARK: Stalls

    /// Starts the stall timer for a buffering stream.
    func armStall() {
        stallTask?.cancel()
        guard isBuffering, streamStarted, autoTimers else { return }
        let token = loadToken
        let seconds = isTorrentActive ? max(stallSeconds, Self.torrentStallSeconds) : stallSeconds
        stallTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled, token == loadToken else { return }
            stallExpired()
        }
    }

    /// Still buffering after `stallSeconds`: first seek just past the buffered edge, then rebuild once at the same
    /// position, then the next stream.
    func handleStall() {
        guard isBuffering, streamStarted, let stream = activeStream else { return }
        guard !isP2P(stream), !MediaDownloadCenter.isLocal(stream) else {
            streamFailed("The stream stalled")
            return
        }
        let step = recovery.stall(positionMs: engine.positionMs, bufferedEndMs: clock.bufferedMs)
        switch step.action {
        case .seekPastBuffer:
            flash("Reconnecting…")
            engine.seek(toMs: step.seekToMs ?? engine.positionMs)
            armStall()
        case .rebuild:
            flash("Reconnecting…")
            let position = step.seekToMs ?? engine.positionMs
            Task { await reopen(stream, atMs: position, rebuild: true) }
        case .failover:
            streamFailed("The stream stalled", recordMirror: true)
        }
    }
}
