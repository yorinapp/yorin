import Foundation
import Testing
@testable import MangaCore

struct UpdateFailuresTests {
    private struct Described: LocalizedError {
        let errorDescription: String?
    }

    private func failure(
        _ kind: UpdateFailureKind = .manga,
        _ id: Int64,
        reason: UpdateFailureReason = .network
    ) -> UpdateFailure {
        UpdateFailure(kind: kind, titleID: id, title: "T\(id)", sourceID: 1, sourceName: "S", reason: reason)
    }

    @Test func classifiesURLErrors() {
        #expect(UpdateFailureReason.classify(URLError(.timedOut)) == .sourceNoResponse)
        #expect(UpdateFailureReason.classify(URLError(.notConnectedToInternet)) == .network)
        #expect(UpdateFailureReason.classify(URLError(.cannotFindHost)) == .network)
        #expect(UpdateFailureReason.classify(URLError(.badServerResponse)) == .other)
        let bridged = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)
        #expect(UpdateFailureReason.classify(bridged) == .sourceNoResponse)
    }

    @Test func classifiesHTTPStatusesAndPhrases() {
        #expect(UpdateFailureReason.classify(message: "HTTP 404 from example.org") == .notFound)
        #expect(UpdateFailureReason.classify(message: "HTTP 410 from example.org") == .notFound)
        #expect(UpdateFailureReason.classify(message: "HTTP 503 from example.org") == .sourceNoResponse)
        #expect(UpdateFailureReason.classify(message: "HTTP 403 from example.org") == .other)
        #expect(UpdateFailureReason.classify(message: "The request timed out.") == .sourceNoResponse)
        #expect(UpdateFailureReason.classify(message: "Series not found") == .notFound)
        #expect(UpdateFailureReason.classify(message: "extension not installed") == .sourceMissing)
        #expect(UpdateFailureReason.classify(Described(errorDescription: "Something odd")) == .other)
    }

    @Test func onlyNotFoundOffersMigrate() {
        #expect(UpdateFailureReason.allCases.filter(\.offersMigrate) == [.notFound])
    }

    @Test func otherKeepsTheMessage() {
        let other = UpdateFailure(
            kind: .novel, titleID: 3, title: "T", sourceID: 1, sourceName: "S",
            error: Described(errorDescription: "Odd parse")
        )
        #expect(other.reason == .other && other.message == "Odd parse")
        let timeout = UpdateFailure(
            kind: .novel, titleID: 3, title: "T", sourceID: 1, sourceName: "S", error: URLError(.timedOut)
        )
        #expect(timeout.reason == .sourceNoResponse && timeout.message == nil)
    }

    @Test func aRunReplacesOnlyItsKinds() {
        let before = UpdateFailureLog(finishedAt: 10, failures: [failure(.manga, 1), failure(.media, 2)])
        let after = before.finished(kinds: [.manga, .novel], failures: [failure(.novel, 5), failure(.manga, 6)], at: 20)
        #expect(after.finishedAt == 20)
        #expect(after.failures.map(\.id) == ["media-2", "novel-5", "manga-6"])
        // The next run starting drops its libraries' old failures at once, and keeps the time.
        let starting = after.starting(kinds: [.media])
        #expect(starting.failures.map(\.id) == ["novel-5", "manga-6"])
        #expect(starting.finishedAt == 20)
    }

    @Test func aTitleListedTwiceKeepsItsLastFailure() {
        let log = UpdateFailureLog().finished(
            kinds: [.manga],
            failures: [failure(.manga, 1, reason: .network), failure(.manga, 1, reason: .notFound)],
            at: 5
        )
        #expect(log.failures.map(\.reason) == [.notFound])
    }

    @Test func retriesResolveOrSwap() {
        let log = UpdateFailureLog(finishedAt: 1, failures: [failure(.manga, 1), failure(.manga, 2)])
        #expect(log.resolving(["manga-1"]).failures.map(\.titleID) == [2])
        let swapped = log.replacing(failure(.manga, 2, reason: .notFound))
        #expect(swapped.failures.map(\.reason) == [.network, .notFound])
        #expect(log.failures(of: .media).isEmpty)
    }

    @Test func survivesRestarts() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = UpdateFailureStore(url: directory.appendingPathComponent("update-errors.json"))
        #expect(store.load() == UpdateFailureLog())
        let log = UpdateFailureLog(finishedAt: 99, failures: [failure(.media, 4, reason: .notFound)])
        store.save(log)
        #expect(UpdateFailureStore(url: store.url).load() == log)
    }
}
