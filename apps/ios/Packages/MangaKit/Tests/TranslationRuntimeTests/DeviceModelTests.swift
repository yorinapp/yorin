import CryptoKit
import Foundation
import Testing
import TranslationCore
@testable import TranslationRuntime

private func sha(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

private func tempStore() -> DeviceModelStore {
    DeviceModelStore(directory: FileManager.default.temporaryDirectory
        .appendingPathComponent("models-\(UUID().uuidString)", isDirectory: true))
}

private func model(for data: Data, noThink: Bool = false) -> DeviceModel {
    DeviceModel(
        id: "tiny", name: "Tiny", blurb: "", url: "https://example.invalid/tiny.gguf", bytes: Int64(data.count),
        sha256: sha(data), licence: "", minMemoryGB: 1, context: 512, noThink: noThink
    )
}

/// Serves `data` in 10-byte chunks; honours the range unless `ignoreRange`; can fail after `failAfter` bytes.
private struct FakeTransport: ModelTransport {
    let data: Data
    var ignoreRange = false
    var failAfter: Int?
    var corrupt = false

    func open(url: URL, offset: Int64) async throws -> (startOffset: Int64, chunks: AsyncThrowingStream<Data, Error>) {
        let start = ignoreRange ? 0 : Int(offset)
        var body = data.subdata(in: start ..< data.count)
        if corrupt {
            body[body.startIndex] ^= 0xFF
        }
        let limit = failAfter
        let chunks = AsyncThrowingStream<Data, Error> { c in
            var sent = 0
            var i = 0
            while i < body.count {
                if let limit, sent >= limit {
                    c.finish(throwing: URLError(.networkConnectionLost))
                    return
                }
                let end = min(i + 10, body.count)
                c.yield(body.subdata(in: body.startIndex + i ..< body.startIndex + end))
                sent += end - i
                i = end
            }
            c.finish()
        }
        return (Int64(start), chunks)
    }
}

/// Answers 416 to any range request.
private struct RangeRefusingTransport: ModelTransport {
    let data: Data

    func open(url: URL, offset: Int64) async throws -> (startOffset: Int64, chunks: AsyncThrowingStream<Data, Error>) {
        if offset > 0 {
            throw ModelDownloadError.http(416)
        }
        return (0, AsyncThrowingStream { c in c.yield(data); c.finish() })
    }
}

private final class Progress: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Int64] = []
    func add(_ v: Int64) {
        lock.lock(); values.append(v); lock.unlock()
    }

    var all: [Int64] {
        lock.lock(); defer { lock.unlock() }; return values
    }
}

@Suite("On-device model download")
struct DeviceModelDownloadTests {
    let data = Data((0 ..< 95).map { UInt8($0) })

    @Test func downloadsAndVerifies() async throws {
        let store = tempStore()
        let m = model(for: data)
        let progress = Progress()
        try await DeviceModelDownloader(store: store, transport: FakeTransport(data: data))
            .download(m) { progress.add($0) }
        #expect(store.isDownloaded(m))
        #expect(!FileManager.default.fileExists(atPath: store.partURL(m).path))
        #expect(try Data(contentsOf: store.fileURL(m)) == data)
        #expect(progress.all.last == Int64(data.count))
        #expect(progress.all == progress.all.sorted())
    }

    @Test func resumesAPartialFile() async throws {
        let store = tempStore()
        let m = model(for: data)
        try store.ensureDirectory()
        try data.prefix(40).write(to: store.partURL(m))
        let progress = Progress()
        try await DeviceModelDownloader(store: store, transport: FakeTransport(data: data))
            .download(m) { progress.add($0) }
        #expect(progress.all.first == 40)
        #expect(store.isDownloaded(m))
    }

    @Test func serverIgnoringTheRangeRestarts() async throws {
        let store = tempStore()
        let m = model(for: data)
        try store.ensureDirectory()
        try data.prefix(40).write(to: store.partURL(m))
        try await DeviceModelDownloader(store: store, transport: FakeTransport(data: data, ignoreRange: true))
            .download(m) { _ in }
        #expect(try Data(contentsOf: store.fileURL(m)) == data)
    }

    @Test func networkFailureKeepsPartialThenRetryResumes() async throws {
        let store = tempStore()
        let m = model(for: data)
        await #expect(throws: ModelDownloadError.self) {
            try await DeviceModelDownloader(store: store, transport: FakeTransport(data: data, failAfter: 30))
                .download(m) { _ in }
        }
        #expect(!store.isDownloaded(m))
        #expect(store.partialBytes(m) == 30)
        try await DeviceModelDownloader(store: store, transport: FakeTransport(data: data)).download(m) { _ in }
        #expect(store.isDownloaded(m))
    }

    @Test func wrongChecksumRemovesTheFile() async throws {
        let store = tempStore()
        let m = model(for: data)
        await #expect(throws: ModelDownloadError.wrongChecksum) {
            try await DeviceModelDownloader(store: store, transport: FakeTransport(data: data, corrupt: true))
                .download(m) { _ in }
        }
        #expect(!store.isDownloaded(m))
        #expect(store.partialBytes(m) == 0)
    }

    @Test func earlyCloseKeepsThePartForResume() async throws {
        let store = tempStore()
        let m = model(for: data + Data([1, 2, 3]))
        await #expect(throws: ModelDownloadError.self) {
            try await DeviceModelDownloader(store: store, transport: FakeTransport(data: data)).download(m) { _ in }
        }
        #expect(store.partialBytes(m) == Int64(data.count))
        #expect(!store.isDownloaded(m))
    }

    @Test func fullPartVerifiesWithoutARequest() async throws {
        let store = tempStore()
        let m = model(for: data)
        try store.ensureDirectory()
        try data.write(to: store.partURL(m))
        try await DeviceModelDownloader(store: store, transport: RangeRefusingTransport(data: data))
            .download(m) { _ in }
        #expect(store.isDownloaded(m))
    }

    @Test func rangeNotSatisfiableRestartsFromZero() async throws {
        let store = tempStore()
        let m = model(for: data)
        try store.ensureDirectory()
        try data.prefix(40).write(to: store.partURL(m))
        try await DeviceModelDownloader(store: store, transport: RangeRefusingTransport(data: data))
            .download(m) { _ in }
        #expect(store.isDownloaded(m))
    }

    @Test func cancelRemovesThePartialFile() async {
        let store = tempStore()
        let m = model(for: data)
        let task = Task {
            try await DeviceModelDownloader(store: store, transport: FakeTransport(data: data)).download(m) { _ in
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        _ = try? await task.value
        #expect(!store.isDownloaded(m))
        #expect(store.partialBytes(m) == 0)
    }

    @Test func deleteRemovesTheModel() async throws {
        let store = tempStore()
        let m = model(for: data)
        try await DeviceModelDownloader(store: store, transport: FakeTransport(data: data)).download(m) { _ in }
        #expect(store.totalBytes([m]) == Int64(data.count))
        store.delete(m)
        #expect(!store.isDownloaded(m))
        #expect(store.totalBytes([m]) == 0)
    }
}

/// Answers in order (the last repeats) and records every chat.
private final class FakeLLM: LocalLLM, @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [String]
    private(set) var seen: [[SmallModel.Turn]] = []
    var failWith: Error?
    init(_ replies: [String]) {
        self.replies = replies
    }

    func chat(turns: [SmallModel.Turn], maxTokens _: Int) async throws -> String {
        if let failWith {
            throw failWith
        }
        return lock.withLock {
            seen.append(turns)
            return replies.count > 1 ? replies.removeFirst() : replies[0]
        }
    }
}

private struct ChatFailed: Error {}

private func gemma() -> DeviceModel {
    DeviceModel(
        id: "gemma-3-1b", name: "Gemma", blurb: "", url: "", bytes: 1, sha256: "", licence: "", minMemoryGB: 1,
        context: 512, noThink: false
    )
}

private func job(_ texts: [String], target: String = "sr-Latn") -> TranslationJob {
    TranslationJob(texts: texts, context: ["ignored"], source: "en", target: target, kind: .manga)
}

@Suite("On-device model backend")
struct DeviceModelBackendTests {
    @Test func everyLineIsItsOwnPlainRequest() async throws {
        let llm = FakeLLM(["Dobro jutro.", "Kako si?"])
        let out = try await DeviceModelBackend(model: gemma(), llm: llm).translate(job([
            "Good morning.",
            "How are you?",
        ]))
        #expect(out == ["Dobro jutro.", "Kako si?"])
        #expect(llm.seen.count == 2)
        #expect(llm.seen[0] == [
            SmallModel.Turn(
                .system,
                "You translate comic dialogue from English to Serbian (Latin script). Reply with the translation only."
            ),
            SmallModel.Turn(.user, "Good morning."),
        ])
        #expect(llm.seen[1][1].text == "How are you?")
    }

    @Test func qwenGetsNoThinkAndItsThinkingIsDropped() async throws {
        var m = gemma()
        m = DeviceModel(
            id: "qwen3-1.7b", name: "Q", blurb: "", url: "", bytes: 1, sha256: "", licence: "", minMemoryGB: 1,
            context: 512, noThink: true
        )
        let llm = FakeLLM(["<think>\n\n</think>\n\nČekaj!"])
        let out = try await DeviceModelBackend(model: m, llm: llm).translate(job(["Wait!"]))
        #expect(out == ["Čekaj!"])
        #expect(llm.seen[0][0].text.hasSuffix("Reply with the translation only. /no_think"))
    }

    @Test func linesWithoutLettersAreNotSent() async throws {
        let llm = FakeLLM(["Čekaj!"])
        let out = try await DeviceModelBackend(model: gemma(), llm: llm).translate(job(["...", "Wait!", "?!"]))
        #expect(out == ["...", "Čekaj!", "?!"])
        #expect(llm.seen.count == 1)
    }

    @Test func aFailedLineIsAskedAgainWithExamples() async throws {
        let llm = FakeLLM(["Where are you going now?", "Kuda sada ideš?"])
        let out = try await DeviceModelBackend(model: gemma(), llm: llm).translate(job(["Where are you going now?"]))
        #expect(out == ["Kuda sada ideš?"])
        #expect(llm.seen.count == 2)
        #expect(llm.seen[0].count == 2)
        #expect(llm.seen[1].count == 8)
        #expect(llm.seen[1][0].text.hasSuffix("Write in the Latin alphabet only, never in Cyrillic."))
        #expect(llm.seen[1][1] == SmallModel.Turn(.user, "Where are you going?"))
    }

    @Test func aLineThatFailsTwiceStaysAndTheBatchGoesOn() async throws {
        let llm = FakeLLM(["Sure! Here you go.", "", "Čekaj!"])
        let backend = DeviceModelBackend(model: gemma(), llm: llm)
        let out = try await backend.translate(job(["How could you?!", "Wait!"]))
        #expect(out == ["How could you?!", "Čekaj!"])
        #expect(!backend.shouldCache(input: "How could you?!", output: "How could you?!"))
        #expect(backend.shouldCache(input: "Wait!", output: "Čekaj!"))
    }

    @Test func aCyrillicAnswerIsTheLastResortInLatin() async throws {
        let llm = FakeLLM(["Чекај!"])
        let out = try await DeviceModelBackend(model: gemma(), llm: llm).translate(job(["Wait!"]))
        #expect(out == ["Čekaj!"])
        #expect(llm.seen.count == 2)
    }

    @Test func aChatErrorFailsTheJob() async {
        let llm = FakeLLM([""])
        llm.failWith = ChatFailed()
        await #expect(throws: ChatFailed.self) {
            try await DeviceModelBackend(model: gemma(), llm: llm).translate(job(["Hello there"]))
        }
    }

    @Test func theModelIdIsPartOfTheCacheKey() {
        let backend = DeviceModelBackend(model: gemma(), llm: FakeLLM([""]))
        #expect(backend.model == "gemma-3-1b")
        #expect(backend.engineID == "device")
    }
}
