import Foundation
import MangaCore
import Testing

/// `contracts/fixtures/sources/format-links.json`: `detectFormat` and this device's column of the status table.
struct SourceFormatsFixtureTests {
    private static func spec() throws -> [String: Any] {
        var url = URL(fileURLWithPath: #filePath)
        // SourceFormatsFixtureTests.swift, MangaCoreTests, Tests, MangaKit, Packages, ios, apps.
        for _ in 0 ..< 7 {
            url.deleteLastPathComponent()
        }
        let data = try Data(contentsOf: url.appendingPathComponent("contracts/fixtures/sources/format-links.json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func detectFormatMatchesTheFixtures() throws {
        let cases = try #require(try Self.spec()["cases"] as? [[String: Any]])
        #expect(cases.count >= 28)
        for item in cases {
            let name = item["name"] as? String ?? "?"
            let expect = try #require(item["expect"] as? [String: Any], "\(name)")
            let got = SourceFormats.detectFormat(item["url"] as? String ?? "", fetched: item["fetched"] as? String)
            #expect(got.format == expect["format"] as? String, "\(name): format")
            #expect(got.repoURL == expect["repoUrl"] as? String, "\(name): repoUrl")
            #expect(got.viaDetectLink == (expect["via"] as? String == "detectLink"), "\(name): via")
        }
    }

    @Test func theStatusTableIsTheFixturesIOSColumn() throws {
        let formats = try #require(try Self.spec()["formats"] as? [String: [String: Any]])
        #expect(Set(SourceFormats.formats.map(\.id)) == Set(formats.keys))
        for format in SourceFormats.formats {
            let want = (formats[format.id]?["status"] as? [String: String])?["ios"]
            #expect(format.status.rawValue == want, "\(format.id)")
            if format.status != .works {
                #expect(format.message == formats[format.id]?["message"] as? String, "\(format.id): message")
            }
        }
    }
}
