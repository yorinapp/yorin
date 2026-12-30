import Foundation
import SourceRuntime
import SourceShims
import Testing
@testable import ExtensionRuntime

/// `contracts/fixtures/sources/repo-read-cases.json`. The Shosetsu rows run in the shared Kotlin host.
struct RepoReadFixtureTests {
    private static func rows(_ key: String) throws -> [[String: Any]] {
        try #require(try SourceFixtures.object("repo-read-cases.json")[key] as? [[String: Any]])
    }

    private static func parse(_ format: ShimFormat, _ row: [String: Any]) throws -> ShimRepository {
        let body = try JSONSerialization.data(withJSONObject: #require(row["body"]))
        let url = try #require(URL(string: row["url"] as? String ?? ""))
        return try ShimRepositoryReader.parse(format, body: String(decoding: body, as: UTF8.self), url: url)
    }

    @Test func paperbackRows() throws {
        for row in try Self.rows("paperback") {
            let entries = try Self.parse(.paperback, row).entries
            let expect = try #require(row["expect"] as? [[String: Any]])
            #expect(entries.map(\.sourceID) == expect.map { $0["id"] as? String ?? "" })
            #expect(entries.map { $0.codeURL?.absoluteString ?? "" } == expect.map { $0["code"] as? String ?? "" })
            #expect(entries.map(\.supported) == expect.map { $0["supported"] as? Bool ?? false })
        }
    }

    @Test func ratingsAndSeanimeLists() throws {
        for row in try Self.rows("ratings") {
            let format: ShimFormat = row["format"] as? String == "mana" ? .mana : .suwatte
            #expect(try Self.parse(format, row).entries.map(\.nsfw) == row["expect"] as? [Bool])
        }
        for row in try Self.rows("seanimeLists") {
            #expect(try Self.parse(.seanime, row).entries.map(\.sourceID) == row["expect"] as? [String])
        }
    }

    @Test func summaryRowsNameTheirManifest() throws {
        for row in try Self.rows("seanimeManifests") {
            let address = try #require(URL(string: row["address"] as? String ?? ""))
            let own = SeanimeManifest.ownManifest(row["item"] as? [String: Any] ?? [:], address: address)
            #expect(own?.absoluteString == row["expect"] as? String)
        }
    }

    @Test func escapesStay() throws {
        for row in try Self.rows("urls") {
            #expect(URL.fromSource(row["in"] as? String ?? "")?.absoluteString == row["out"] as? String)
        }
    }
}
