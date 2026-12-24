import Foundation
import MediaCore
import Observation
import TranslationCore
import TranslationRuntime

/// A subtitle translation in progress or finished, for the banner and the Translate panel.
@MainActor
@Observable
final class SubtitleTranslationRun {
    enum Phase: Equatable {
        case running
        case done
        /// Stopped before the end: `upTo` is the playback time reached ("12:40"), or nil when nothing was done.
        case partial(upTo: String?, message: String)
    }

    var phase: Phase = .running
    var done = 0
    var total = 0
    var sourceLabel = ""
    var ref: SubtitleRef?
    @ObservationIgnored var task: Task<Void, Never>?
    @ObservationIgnored var sourceRef: SubtitleRef?

    var isRunning: Bool {
        phase == .running
    }
}

/// Subtitles → Translate…: the source track's text goes through the translator cue by cue, from the current
/// position, and the result is a new track "<Language> (translated)" in the track's own format.
extension PlayerModel {
    /// Tracks whose text can be translated: files and streams we can fetch (not embedded renditions the system draws).
    var translatableSubtitles: [SubtitleRef] {
        allSubtitleTracks.filter { SubtitleSelection.embeddedIndex($0) == nil && !isTranslatedTrack($0) }
    }

    func isTranslatedTrack(_ ref: SubtitleRef) -> Bool {
        ref.label.hasSuffix("(translated)")
    }

    /// The folder translated tracks are kept in: with saved files when "Keep translated subtitles with downloads" is
    /// on, else the cache folder (the system may clear it).
    private func translatedFolder() throws -> URL {
        let base = TranslationPreferences.shared.subtitlesSaveWithDownloads
            ? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            : FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("TranslatedSubtitles", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private var translatedHash: String {
        String(TranslationCache
            .key(text: "\(memoryKey)|\(episode.id)", source: "", target: "", engine: "sub", model: "").prefix(24))
    }

    private func translatedFileStem(language: String) -> String {
        "\(translatedHash).\(language)"
    }

    /// Adds the translated files kept for this episode to the track list (called when an episode opens).
    func restoreTranslatedSubtitles() {
        let hash = translatedHash
        for base in [
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0],
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0],
        ] {
            let folder = base.appendingPathComponent("TranslatedSubtitles", isDirectory: true)
            guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            else { continue }
            for file in files {
                let parts = file.lastPathComponent.split(separator: ".").map(String.init)
                guard parts.count == 3, parts[0] == hash else { continue }
                let ref = SubtitleRef(
                    url: file.absoluteString,
                    label: Self.translatedLabel(parts[1]),
                    lang: parts[1],
                    format: parts[2]
                )
                if !customSubtitles.contains(ref) {
                    customSubtitles.append(ref)
                }
            }
        }
    }

    static func translatedLabel(_ code: String) -> String {
        "\(TranslationLanguageNames.name(code)) (translated)"
    }

    func cancelSubtitleTranslation() {
        subtitleTranslation?.task?.cancel()
        subtitleTranslation = nil
    }

    /// Starts translating `source`. `fromPosition` starts at the cue being shown and wraps round to the beginning.
    func startSubtitleTranslation(source: SubtitleRef, fromPosition: Bool = true) {
        subtitleTranslation?.task?.cancel()
        let prefs = TranslationPreferences.shared
        let run = SubtitleTranslationRun()
        run.sourceLabel = source.label
        run.sourceRef = source
        subtitleTranslation = run
        let translator: Translator
        switch TranslationService.shared.translator(prefs) {
        case let .success(t): translator = t
        case let .failure(error):
            run.phase = .partial(upTo: nil, message: TranslationService.sentence(error))
            return
        }
        let from = prefs.source
        let to = prefs.target
        let position = engine.positionMs
        let headers = isOwnSubtitle(source) ? [:] : activeStream?.headers ?? [:]
        let fetch = fetch
        run.task = Task { [weak self] in
            await self?.runSubtitleTranslation(
                run: run, translator: translator, source: source, from: from, to: to,
                position: fromPosition ? position : 0, headers: headers, fetch: fetch
            )
        }
    }

    // One pass through a track: read, parse, translate in chunks, write; split across steps it loses the shared state.
    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private func runSubtitleTranslation(
        run: SubtitleTranslationRun, translator: Translator, source: SubtitleRef, from: String, to: String,
        position: Int64, headers: [String: String], fetch: @Sendable (URL, [String: String]) async throws -> Data
    ) async {
        let data: Data
        do {
            guard let url = URL(string: source.url)
            else { throw TranslationError.unsupported("This track has no address.") }
            data = url.isFileURL ? try Data(contentsOf: url) : try await fetch(url, headers)
        } catch {
            run.phase = .partial(upTo: nil, message: "Couldn't read \(source.label).")
            return
        }
        let text = SubtitleEncoding.decode(data)
        let document = SubtitleParser.parse(text: text)
        let format: TranslationFormat = switch document.format {
        case .srt: .srt
        case .vtt: .vtt
        case .ass: .ass
        }
        var job = SubtitleTranslationJob(text: text, format: format)
        guard job.cueCount > 0 else {
            run.phase = .partial(upTo: nil, message: "\(source.label) has no lines.")
            return
        }
        // The parser sorts by start time and drops empty cues; when it kept every cue, its times match the file's
        // order.
        var start = 0
        if document.cues.count == job.cueCount, position > 0 {
            start = document.cues.firstIndex { $0.endMs >= position } ?? 0
        }
        let order = job.order(from: start)
        let texts = order.map { job.segments[$0].text }
        let timeAt: (Int) -> Int64? = { cue in document.cues.count == job.cueCount ? document.cues[cue].startMs : nil }
        run.total = job.cueCount

        let ext = format == .ass ? "ass" : (format == .vtt ? "vtt" : "srt")
        let file: URL
        do {
            file = try translatedFolder().appendingPathComponent("\(translatedFileStem(language: to)).\(ext)")
        } catch {
            run.phase = .partial(upTo: nil, message: "Couldn't save the translated subtitles.")
            return
        }
        let ref = SubtitleRef(url: file.absoluteString, label: Self.translatedLabel(to), lang: to, format: ext)
        run.ref = ref
        let wantReady = min(60, job.cueCount)
        var selected = false
        var lastWrite = Date.distantPast
        let box = ProgressBox()
        let stream = AsyncStream<[Int: String]> { continuation in
            box.continuation = continuation
        }
        let consumer = Task { @MainActor [weak self] in
            for await chunk in stream {
                var mapped: [Int: String] = [:]
                for (k, t) in chunk where order.indices.contains(k) {
                    mapped[order[k]] = t
                }
                job.record(mapped)
                run.done = job.done.count
                guard let self else { continue }
                let ready = order.prefix(wantReady).allSatisfy { job.done[$0] != nil || job.segments[$0].text.isEmpty }
                if ready, !selected || Date().timeIntervalSince(lastWrite) > 1.5 {
                    lastWrite = Date()
                    try? Data(job.output().utf8).write(to: file, options: .atomic)
                    if !selected {
                        selected = true
                        if !customSubtitles.contains(ref) {
                            customSubtitles.append(ref)
                        }
                        if TranslationPreferences.shared.subtitlesSelectWhenReady {
                            chooseSubtitle(ref)
                        }
                    } else {
                        refreshTranslatedCues(ref, text: job.output())
                    }
                }
            }
        }
        let outcome = await translator.translate(texts: texts, source: from, target: to, kind: .subtitles) { chunk in
            box.continuation?.yield(chunk)
        }
        box.continuation?.finish()
        await consumer.value
        // Whatever the outcome, what is done goes into the file; a partial track stays and says so.
        let final = job.output()
        try? Data(final.utf8).write(to: file, options: .atomic)
        if job.done.isEmpty {
            run.phase = .partial(
                upTo: nil,
                message: outcome.failure.map(TranslationService.sentence) ?? "Nothing was translated."
            )
            return
        }
        if !customSubtitles.contains(ref) {
            customSubtitles.append(ref)
        }
        if !selected, TranslationPreferences.shared.subtitlesSelectWhenReady, !Task.isCancelled {
            chooseSubtitle(ref)
        } else if selectedSubtitle == ref {
            refreshTranslatedCues(ref, text: final, force: true)
        }
        if outcome.isComplete {
            run.phase = .done
            flash("Subtitles translated")
        } else {
            var reached = -1
            for k in 0 ..< order.count {
                if outcome.texts[k] != nil {
                    reached = k
                } else {
                    break
                }
            }
            let upTo = reached >= 0 ? timeAt(order[reached]).map(Self.clock) : nil
            run.phase = .partial(upTo: upTo, message: outcome.failure.map(TranslationService.sentence) ?? "Stopped.")
        }
    }

    /// The selected translated track gets its newly translated lines without being re-selected (which would blank it).
    private func refreshTranslatedCues(_ ref: SubtitleRef, text: String, force: Bool = false) {
        guard selectedSubtitle == ref else { return }
        if subtitleOnEngine {
            // The engine draws styled files itself; it reloads the file once the translation ends.
            if force {
                selectSubtitle(ref, user: false)
            }
            return
        }
        cues = CueIndex(cues: SubtitleParser.parse(text: text).cues)
    }

    static func clock(_ ms: Int64) -> String {
        let s = Int(ms / 1000)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(
            format: "%d:%02d",
            s / 60,
            s % 60
        )
    }

    /// "Retry" on the banner: the same track from where the viewer is now (finished batches come from the cache).
    func retrySubtitleTranslation() {
        guard let source = subtitleTranslation?.sourceRef else { return }
        startSubtitleTranslation(source: source)
    }
}

/// Hands batch results from the translator (any thread) to the main-actor consumer, in order.
private final class ProgressBox: @unchecked Sendable {
    var continuation: AsyncStream<[Int: String]>.Continuation?
}
