import Foundation
import TranslationCore

/// What a translation run produced. `texts[i]` is the translation of input i, or `nil` when it wasn't reached
/// (a batch failed twice, or the run was cancelled). A run with `failure` is partial and must never be shown as
/// complete.
public struct TranslationOutcome: Sendable {
    public var texts: [String?]
    public var failure: TranslationError?
    /// The index of the first input without a translation (the banner's "up to"); `nil` when all are done.
    public var firstMissing: Int? {
        texts.firstIndex { $0 == nil }
    }

    public var isComplete: Bool {
        failure == nil && firstMissing == nil
    }
}

/// Turns texts into translations: skips what the cache has, batches the rest, runs a few batches at once, retries a
/// failed batch once and stops at the first batch that fails twice (later batches that were already running finish).
public final class Translator: Sendable {
    public let backend: any TranslationBackend
    private let cache: TranslationDiskCache?
    private let retryDelay: Duration

    public init(
        backend: any TranslationBackend,
        cache: TranslationDiskCache?,
        retryDelay: Duration = .milliseconds(800)
    ) {
        self.backend = backend
        self.cache = cache
        self.retryDelay = retryDelay
    }

    /// `texts` are protected segment texts. `onProgress` gets each finished batch's results (index → text), already
    /// cached; it runs on an arbitrary thread. `bypassCache` translates again (Retranslate) and stores the new result.
    public func translate(
        texts: [String], source: String, target: String, kind: TranslationContentKind,
        bypassCache: Bool = false,
        onProgress: (@Sendable ([Int: String]) -> Void)? = nil
    ) async -> TranslationOutcome {
        var results = [String?](repeating: nil, count: texts.count)
        var pending: [TranslationSegmentText] = []
        var firstChunk: [Int: String] = [:]
        for (i, text) in texts.enumerated() {
            if TranslationText.trim(text).isEmpty {
                results[i] = text
            } else if !bypassCache, let hit = cache?.get(key(text, source, target)) {
                results[i] = hit
                firstChunk[i] = hit
            } else {
                pending.append(TranslationSegmentText(id: i, text: text))
            }
        }
        if !firstChunk.isEmpty {
            onProgress?(firstChunk)
        }
        if pending.isEmpty {
            return TranslationOutcome(texts: results, failure: nil)
        }

        let batches = TranslationBatching.batch(pending, options: backend.batchOptions)
        let byID = Dictionary(uniqueKeysWithValues: pending.map { ($0.id, $0.text) })
        var failure: TranslationError?
        var next = 0
        let limit = max(1, backend.parallelism)
        await withTaskGroup(of: (Int, Result<[String], TranslationError>)?.self) { group in
            func launch() {
                guard failure == nil, next < batches.count, !Task.isCancelled else { return }
                let batch = batches[next]
                let at = next
                next += 1
                let job = TranslationJob(
                    texts: batch.ids.compactMap { byID[$0] },
                    context: batch.contextIds.compactMap { id in texts.indices.contains(id) ? texts[id] : nil },
                    source: source, target: target, kind: kind
                )
                group.addTask { [self] in
                    let r = await run(job)
                    return r.map { (at, $0) }
                }
            }
            for _ in 0 ..< limit {
                launch()
            }
            while let finished = await group.next() {
                guard let (at, result) = finished else { continue }
                switch result {
                case let .success(done):
                    var chunk: [Int: String] = [:]
                    for (id, text) in zip(batches[at].ids, done) {
                        results[id] = text
                        chunk[id] = text
                        let original = byID[id] ?? ""
                        if backend.shouldCache(input: original, output: text) {
                            cache?.set(key(original, source, target), text)
                        }
                    }
                    onProgress?(chunk)
                case let .failure(error):
                    failure = failure ?? error
                }
                launch()
            }
        }
        if Task.isCancelled, failure == nil, results.contains(where: { $0 == nil }) {
            return TranslationOutcome(texts: results, failure: .unavailable("Stopped."))
        }
        return TranslationOutcome(texts: results, failure: failure)
    }

    private func key(_ text: String, _ source: String, _ target: String) -> String {
        TranslationCache.key(text: text, source: source, target: target, engine: backend.engineID, model: backend.model)
    }

    /// One batch, retried once. `nil` only when cancelled.
    private func run(_ job: TranslationJob) async -> Result<[String], TranslationError>? {
        var last: TranslationError = .unavailable("Failed.")
        for attempt in 0 ..< 2 {
            if Task.isCancelled {
                return nil
            }
            do {
                let out = try await backend.translate(job)
                guard out.count == job.texts.count
                else { throw TranslationError.badReply("The answer had the wrong number of lines.") }
                return .success(out.map { TranslationLanguages.scriptOutput($0, target: job.target) })
            } catch is CancellationError {
                return nil
            } catch let e as TranslationError {
                last = e
                if case .needsKey = e {
                    return .failure(e)
                }
                if case .unsupported = e {
                    return .failure(e)
                }
            } catch let e as TranslationGoogleError {
                last = .badReply("Google's answer couldn't be read (\(e.rawValue)).")
            } catch {
                last = .network(error.localizedDescription)
            }
            if attempt == 0 {
                try? await Task.sleep(for: retryDelay)
            }
        }
        return .failure(last)
    }
}
