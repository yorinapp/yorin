import Foundation
import TranslationCore

/// The part of a local LLM the backend needs: a chat in, the reply text out. The app implements it with llama.cpp
/// (its chat template, greedy sampling with `SmallModel.repeatPenalty`); tests use a fake.
public protocol LocalLLM: Sendable {
    /// `maxTokens` bounds the reply. Throws `CancellationError` when the task is cancelled.
    func chat(turns: [SmallModel.Turn], maxTokens: Int) async throws -> String
}

/// A downloaded model: one plain request per line (`SmallModel`), a failed line asked once more with examples, and a
/// line that still fails stays as it was. A load or chat error fails the job.
public struct DeviceModelBackend: TranslationBackend {
    public let deviceModel: DeviceModel
    private let llm: any LocalLLM

    public var engineID: String {
        "device"
    }

    /// Lines are sent one at a time; the batch only groups them into progress steps.
    public var batchOptions: TranslationBatchOptions {
        TranslationBatchOptions(maxChars: 1800, maxSegments: 12, contextLines: 0, separatorCost: 0)
    }

    public let parallelism = 1

    /// The model id is part of the cache key, so another model never reuses these translations.
    public var model: String {
        deviceModel.id
    }

    public init(model: DeviceModel, llm: any LocalLLM) {
        deviceModel = model
        self.llm = llm
    }

    /// A line that came back unchanged may be one that failed twice: it is not cached, so the next run asks again.
    public func shouldCache(input: String, output: String) -> Bool {
        input != output
    }

    public func translate(_ job: TranslationJob) async throws -> [String] {
        var out: [String] = []
        for text in job.texts {
            try Task.checkCancellation()
            try await out.append(line(text, source: job.source, target: job.target))
        }
        return out
    }

    private func line(_ text: String, source: String, target: String) async throws -> String {
        guard SmallModel.needsModel(text) else { return text }
        var transliterated: String?
        for attempt in 1 ... 2 {
            try Task.checkCancellation()
            let turns = SmallModel.turns(attempt: attempt, source: source, target: target, input: text)
                .map { turn in
                    turn.role == .system
                        ? SmallModel.Turn(.system, DeviceModels.systemPrompt(for: deviceModel, turn.text)) : turn
                }
            let reply = try await DeviceModels.stripThinking(
                llm.chat(turns: turns, maxTokens: SmallModel.maxTokens(for: text))
            )
            switch SmallModel.validate(input: text, output: reply, source: source, target: target) {
            case let .success(done): return done
            case let .failure(reason):
                // A Cyrillic Serbian answer is still a translation: kept as the last resort.
                if reason == .wrongScript, transliterated == nil {
                    let t = TranslationLanguages.scriptOutput(SmallModel.cleanLine(reply), target: target)
                    if case .success = SmallModel.validate(input: text, output: t, source: source, target: target) {
                        transliterated = t
                    }
                }
            }
        }
        return transliterated ?? text
    }
}
