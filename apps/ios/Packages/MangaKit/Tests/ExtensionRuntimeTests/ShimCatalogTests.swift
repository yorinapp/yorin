import Foundation
import SourceRuntime
import SourceShims
import Testing
import TestSupport
@testable import ExtensionRuntime

/// Shim repositories as a list, and updates of installed shim sources in place.
@Suite(.serialized)
struct ShimCatalogTests {
    private static func body() throws -> String {
        try SourceFixtures.text("paperback/v09/versioning.json")
    }

    private static func manager() -> (ExtensionManager, InMemoryShimSecrets, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("shim-catalog-\(UUID().uuidString)")
        let secrets = InMemoryShimSecrets()
        let environment = SourceEnvironment(
            defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!,
            secrets: secrets
        )
        return (ExtensionManager(directory: directory, environment: environment), secrets, directory)
    }

    @Test func storeAddsRemovesAndKeepsFormatsApart() throws {
        let defaults = try #require(UserDefaults(suiteName: "tests.\(UUID().uuidString)"))
        let store = ShimRepositoryStore(defaults: defaults)
        #expect(store.add(.mana, url: "https://example.test/sources.json"))
        #expect(!store.add(.mana, url: "https://example.test/sources.json"))
        store.add(.suwatte, url: "https://example.test/runners.json")
        store.remove(.mana, url: "https://example.test/sources.json")
        #expect(store.items.map(\.format) == [.suwatte])
    }

    @Test func fetchReadsRepositoriesAndReportsFailures() async throws {
        let text = try Self.body()
        let items = [
            ShimRepositoryStore.Item(format: .paperback, url: "https://example.test/paperback/0.9/stable"),
            ShimRepositoryStore.Item(format: .mana, url: "https://example.test/gone.json"),
        ]
        let snapshot = await ShimCatalog.fetch(items) { url in
            if url.absoluteString.hasSuffix("versioning.json") {
                return text
            }
            throw HTTPError.status(404, url: url)
        }
        #expect(snapshot.repositories.count == 1)
        #expect(snapshot.repositories[0].entries.map(\.sourceID) == ["ExampleExtension"])
        #expect(snapshot.failures.keys.sorted() == ["https://example.test/gone.json"])
    }

    @Test func aNewerVersionIsAnUpdateAndInstallsInPlaceKeepingState() async throws {
        let (manager, secrets, directory) = Self.manager()
        defer { try? FileManager.default.removeItem(at: directory) }
        let text = try Self.body()
        let url = try #require(URL(string: "https://example.test/paperback/0.9/stable/versioning.json"))
        let old = try ShimRepositoryReader.parse(.paperback, body: text, url: url)
        let code = try SourceFixtures.text("paperback/v09/index.js")
        let installed = try await manager.installShim(#require(old.entries.first), code: code)
        let source = try #require(installed.sources.first)
        source.preferences.set("kept", for: "shim.custom")
        secrets.setValue("\"token\"", source: source.id, key: "shim.pbsecure.token")
        let current = await manager.installedExtensions()
            .reduce(into: [String: Int]()) { $0[$1.info.pkg] = $1.info.versionCode }
        #expect(ShimCatalog.updates(in: .init(repositories: [old]), installed: current).isEmpty)

        let newer = try ShimRepositoryReader.parse(
            .paperback, body: text.replacingOccurrences(of: "\"version\": \"1.2.0\"", with: "\"version\": \"1.3.0\""),
            url: url
        )
        let pending = ShimCatalog.updates(in: .init(repositories: [newer]), installed: current)
        #expect(pending.map(\.pkg) == ["paperback.ExampleExtension"])

        let updated = try await manager.installShim(#require(pending.first), code: code)
        #expect(updated.info.versionName == "1.3.0")
        #expect(await manager.installedExtensions().count == 1)
        let again = try #require(updated.sources.first)
        #expect(again.id == source.id)
        #expect(again.preferences.string("shim.custom", default: "") == "kept")
        #expect(secrets.value(source: source.id, key: "shim.pbsecure.token") == "\"token\"")
    }

    @Test func theCodeFileFollowsThePaperbackToolchain() throws {
        let url = try #require(URL(string: "https://example.test/paperback/0.8"))
        for (version, file) in [("0.8.7", "source.js"), ("1.0.0-alpha.95", "index.js")] {
            let body = #"{"builtWith":{"types":"\#(version)"},"sources":[{"id":"Example"}]}"#
            let entry = try #require(ShimRepositoryReader.parse(.paperback, body: body, url: url).entries.first)
            #expect(entry.codeURL?.absoluteString == "https://example.test/paperback/0.8/Example/\(file)")
        }
    }

    @Test func aMarketplaceSplitsIntoMangaAndAnimeEntries() throws {
        let url = try #require(URL(string: "https://example.test/marketplace.json"))
        let rows = [
            ("demo-manga", "manga-provider"),
            ("demo-stream", "onlinestream-provider"),
            ("demo-torrent", "anime-torrent-provider"),
            ("demo-plugin", "plugin"),
        ]
        .map { id, type in
            #"{"id":"\#(id)","type":"\#(type)","lang":"it","version":"1.2.0","manifestURI":"demo/\#(id).json"}"#
        }
        let repository = try ShimRepositoryReader.parse(.seanime, body: "[\(rows.joined(separator: ","))]", url: url)
        let anime = ShimCatalog.animeEntries(repository)
        #expect(anime.map(\.sourceID) == ["demo-stream", "demo-torrent"])
        #expect(anime.map(\.lang) == ["it", "it"])
        #expect(!ShimCatalog.mangaEntries(repository).contains { $0.isAnimeProvider })
        let manifest = try #require(anime.first?.seanimeManifest)
        #expect(manifest.address.absoluteString == "https://example.test/demo/demo-stream.json")
        #expect(manifest.manifest.contains("demo-stream"))
        let older = [
            "seanime.demo-stream": ShimVersion.code("1.1.0"),
            "seanime.demo-torrent": ShimVersion.code("1.2.0"),
        ]
        #expect(ShimCatalog.updates(of: anime, installed: older).map(\.sourceID) == ["demo-stream"])
    }

    @Test func aMixedRatingIsNotNSFW() throws {
        let url = try #require(URL(string: "https://example.test/mana/sources.json"))
        let body = #"{"sources":[{"id":"safe","rating":0},{"id":"mixed","rating":1},{"id":"adult","rating":2}]}"#
        let entries = try ShimRepositoryReader.parse(.mana, body: body, url: url).entries
        #expect(entries.map(\.nsfw) == [false, false, true])
    }
}

/// Seanime marketplaces list summaries; installing needs each extension's own manifest.
@Suite(.serialized)
struct SeanimeMarketplaceTests {
    @Test func aListWithOneUnaddressedEntryIsStillAList() throws {
        let body = #"[{"id":"a","type":"manga-provider","manifestURI":"a.json"},{"id":"b","type":"plugin"}]"#
        let url = try #require(URL(string: "https://example.test/marketplace.json"))
        let repository = try ShimRepositoryReader.parse(.seanime, body: body, url: url)
        #expect(repository.entries.map(\.sourceID) == ["a"])
    }

    @Test func aSummaryEntryInstallsFromItsOwnManifest() async throws {
        let manifest = #"{"id":"a","name":"A","type":"manga-provider","payload":"class Provider {}"}"#
        StubURLProtocol.register(host: "market.example.test") { _ in .init(body: Data(manifest.utf8)) }
        let (text, address) = try await SeanimeManifest.complete(
            manifest: #"{"id":"a","type":"manga-provider","manifestURI":"a.json"}"#,
            address: #require(URL(string: "https://market.example.test/marketplace.json")),
            session: StubURLProtocol.session()
        )
        #expect(text == manifest)
        #expect(address.absoluteString == "https://market.example.test/a.json")
    }
}
