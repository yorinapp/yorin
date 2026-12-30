import Foundation
import Testing
@testable import MangaCore

/// `contracts/fixtures/sources/format-links.json`: `pages`, `bodyNotices` and `messages`.
struct RepoPageResolverTests {
    private static func spec() throws -> [String: Any] {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 7 {
            url.deleteLastPathComponent()
        }
        let data = try Data(contentsOf: url.appendingPathComponent("contracts/fixtures/sources/format-links.json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func theWordingIsTheFixtures() throws {
        let messages = try #require(try Self.spec()["messages"] as? [String: String])
        #expect(SourceNotices.noIndex == messages["noIndex"])
        #expect(SourceNotices.kotatsuSites == messages["kotatsuSites"])
        #expect(SourceNotices.kotatsuCatalog == messages["kotatsuCatalog"])
        #expect(SourceNotices.kotatsuNoFile == messages["kotatsuNoFile"])
        #expect(SourceNotices.kotatsuTsuki == messages["kotatsuTsuki"])
        #expect(SourceNotices.addonList == messages["addonList"])
    }

    @Test func bodyNoticesMatchTheFixtures() throws {
        let spec = try Self.spec()
        let messages = try #require(spec["messages"] as? [String: String])
        for item in try #require(spec["bodyNotices"] as? [[String: Any]]) {
            let want = (item["notice"] as? String).flatMap { messages[$0] }
            #expect(SourceNotices.notice(forBody: item["body"] as? String) == want, "\(item["name"] ?? "")")
        }
    }

    @Test func pagesResolveAsTheFixturesSay() async throws {
        let spec = try Self.spec()
        let messages = try #require(spec["messages"] as? [String: String])
        let limit = try #require(spec["maxRequests"] as? Int)
        for item in try #require(spec["pages"] as? [[String: Any]]) {
            let name = item["name"] as? String ?? "?"
            let responses = item["responses"] as? [String: String] ?? [:]
            let counter = Counter()
            let hit = await RepoPageResolver.resolve(item["link"] as? String ?? "") { url in
                counter.add()
                return responses[url]
            }
            #expect(counter.count <= limit, "\(name): requests")
            guard let expect = item["expect"] as? [String: Any] else {
                #expect(hit == nil, "\(name)")
                continue
            }
            if let notice = expect["notice"] as? String {
                #expect(hit == .notice(messages[notice] ?? ""), "\(name)")
            } else if case let .index(format, url, _)? = hit {
                #expect(format == expect["format"] as? String, "\(name): format")
                #expect(url == expect["url"] as? String, "\(name): url")
            } else {
                Issue.record("\(name): no index")
            }
        }
    }

    @Test func aForgeThatAnswersNothingLeavesTheGuesses() async {
        let hit = await RepoPageResolver.resolve("https://github.com/example/demo-x") { url in
            url.hasSuffix("/HEAD/manifest.json") ? #"{"scrapers":[{"id":"a"}]}"# : nil
        }
        guard case let .index(format, _, _)? = hit else {
            Issue.record("no hit")
            return
        }
        #expect(format == "nuvio")
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    var count: Int {
        lock.withLock { value }
    }

    func add() {
        lock.withLock { value += 1 }
    }
}

struct RepoPageTemplateTests {
    @Test func aTemplateIndexIsNotTheRepository() {
        let template = #"{"sources":[{"id":"a","name":"A","url":"https://<your-username>.github.io/a.js"}]}"#
        #expect(RepoPageResolver.judge("https://example.test/index.json", template) == nil)
        let metadata = #"{"sources":[{"id":"a","name":"A","version":"1.0.0","websiteBaseURL":"https://example.test"}]}"#
        #expect(RepoPageResolver.judge("https://example.test/manifest.json", metadata) == nil)
    }
}
