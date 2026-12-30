import Foundation
@testable import MangaCore
import Testing

/// `contracts/fixtures/extension-host/repo-index-v2.json` and its `index-v2/` files: Mihon's protobuf store index
/// (`index.pb`) decodes to the same store and extensions Android's `ExtensionIndex` reads.
struct MihonStoreIndexTests {
    private static let folder: URL = {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 7 {
            url.deleteLastPathComponent()
        }
        return url.appendingPathComponent("contracts/fixtures/extension-host")
    }()

    private static func fixture() throws -> [String: Any] {
        let data = try Data(contentsOf: folder.appendingPathComponent("repo-index-v2.json"))
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private static func file(_ name: String) throws -> Data {
        try Data(contentsOf: folder.appendingPathComponent("index-v2").appendingPathComponent(name))
    }

    /// An extension as the fixture writes it.
    private static func json(_ ext: MihonStoreIndex.Extension) -> [String: Any] {
        [
            "name": ext.name, "pkg": ext.packageName, "apkUrl": ext.apkUrl, "iconUrl": ext.iconUrl,
            "libVersion": Double(ext.extensionLib) ?? -1, "versionCode": Int(ext.versionCode),
            "versionName": ext.versionName, "lang": ext.language, "contentWarning": ext.contentWarningName,
            "sources": ext.sources.map {
                ["id": String($0.id), "name": $0.name, "lang": $0.language, "baseUrl": $0.homeUrl] as [String: Any]
            },
        ]
    }

    private static func same(_ actual: [[String: Any]], _ expected: [[String: Any]]) -> Bool {
        NSArray(array: actual).isEqual(to: expected)
    }

    @Test func indexCases() throws {
        let cases = try #require(Self.fixture()["index"] as? [[String: Any]])
        #expect(cases.count >= 4)
        for item in cases {
            let name = item["name"] as? String ?? ""
            let file = try #require(item["file"] as? String)
            let expect = try #require(item["expect"] as? [String: Any])
            let data = try Self.file(file)
            if file.hasSuffix(".gz") {
                // A gzipped JSON store index reads as JSON, not as protobuf.
                #expect(throws: (any Error).self, "\(name)") { try MihonStoreIndex.decode(data) }
                continue
            }
            if expect["kind"] as? String == "error" {
                #expect(throws: (any Error).self, "\(name)") { try MihonStoreIndex.decode(data) }
                continue
            }
            let store = try MihonStoreIndex.decode(data)
            let want = try #require(expect["store"] as? [String: Any])
            #expect(store.name == want["name"] as? String, "\(name)")
            #expect(store.badgeLabel == want["badgeLabel"] as? String, "\(name)")
            #expect(store.signingKey == want["signingKey"] as? String, "\(name)")
            #expect(store.website == want["website"] as? String, "\(name)")
            #expect(store.discord == want["discord"] as? String, "\(name)")
            #expect(store.extensionListUrl == want["extensionListUrl"] as? String, "\(name)")
            if let extensions = expect["extensions"] as? [[String: Any]] {
                let got = try #require(store.extensions, "\(name)").map(Self.json)
                #expect(Self.same(got, extensions), "\(name): \(got)")
            } else {
                #expect(store.extensions == nil, "\(name)")
            }
        }
    }

    @Test func separateListCases() throws {
        let cases = try #require(Self.fixture()["extensions"] as? [[String: Any]])
        #expect(!cases.isEmpty)
        for item in cases {
            let data = try Self.file(try #require(item["file"] as? String))
            let expect = try #require(item["expect"] as? [[String: Any]])
            let got = try MihonStoreIndex.decodeList(data).map(Self.json)
            #expect(Self.same(got, expect), "\(item["name"] ?? ""): \(got)")
        }
    }

    @Test func probePrefix() throws {
        #expect(MihonStoreIndex.looksLikeStore(prefix: try Self.file("index.pb")))
        #expect(MihonStoreIndex.looksLikeStore(prefix: try Self.file("store-remote.pb")))
        #expect(!MihonStoreIndex.looksLikeStore(prefix: Data("[{}]".utf8)))
        #expect(!MihonStoreIndex.looksLikeStore(prefix: Data("<html>".utf8)))
    }
}
