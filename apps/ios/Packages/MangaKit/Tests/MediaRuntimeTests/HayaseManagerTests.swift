import Foundation
import MediaCore
import Testing
@testable import MediaRuntime

/// The installed-extension layer over the shim: install from a fixture manifest, ask for offers, subtitles, Usenet refusal.
struct HayaseManagerTests {
    private func manager() throws -> (HayaseManager, RouteTransport, URL) {
        let spec = try ShimFixtures.json("hayase/cases.json")
        let transport = RouteTransport(spec: spec, directory: "hayase")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hayase-\(UUID().uuidString)")
        let settings = MediaSettingsStore(
            defaults: UserDefaults(suiteName: "hayase-\(UUID().uuidString)") ?? .standard, secrets: InMemorySecretStore()
        )
        return (HayaseManager(directory: folder, settings: settings, transport: transport), transport, folder)
    }

    private func manifest(_ transport: RouteTransport) async throws -> HayaseManifest {
        let url = try #require(URL(string: "https://hayase.example.test/repo/manifest.json"))
        return try await HayaseManifestReader.parse(ShimFixtures.text("hayase/manifest.json"), url: url, transport: transport)
    }

    @Test func installedExtensionsAnswerOffersAndSubtitles() async throws {
        let (manager, transport, folder) = try manager()
        defer { try? FileManager.default.removeItem(at: folder) }
        let parsed = try await manifest(transport)
        for id in ["example-torrents", "example-subtitles", "example-webseeds"] {
            let entry = try #require(parsed.entries.first { $0.id == id })
            let code = try ShimFixtures.text("hayase/\(id).js")
            _ = try await manager.install(entry, code: code, from: parsed.url)
        }
        #expect(await manager.installed().count == 3)

        let query = HayaseQuery(anilistID: 1001, titles: ["Example Show"], episode: 3, resolution: "1080p")
        let (offers, problems) = await manager.offers(for: query, methods: ["single"])
        #expect(problems.isEmpty)
        #expect(offers.torrents.contains { $0.infoHash == "abcdefabcdefabcdefabcdefabcdefabcdefabcd" })
        #expect(offers.torrents.allSatisfy { $0.infoHash.count == 40 && $0.addonName.hasPrefix("Example") })
        #expect(offers.torrents.contains { $0.sources.first?.hasPrefix("tracker:") == true })
        #expect(offers.direct.contains { $0.url == "https://seed.example.test/direct/example-show-3.mp4" })

        let tracks = await manager.subtitles(for: query)
        #expect(tracks.map(\.lang) == ["en", "es"])

        // A restart reads them back.
        let again = HayaseManager(directory: folder, transport: transport)
        await again.loadInstalled()
        #expect(await again.installed().count == 3)
    }

    @Test func usenetIsRefusedInWords() async throws {
        let (manager, transport, folder) = try manager()
        defer { try? FileManager.default.removeItem(at: folder) }
        let parsed = try await manifest(transport)
        let usenet = try #require(parsed.entries.first { $0.kind == .nzb })
        #expect(!usenet.supported)
        await #expect(throws: MediaRuntimeError.self) {
            try await manager.install(usenet, code: "", from: parsed.url)
        }
        #expect(usenet.reason == "Usenet (NZB) sources are not supported in Yorin")
        #expect(await manager.installed().isEmpty)
    }

    @Test func soraModulesBecomeMediaEntries() throws {
        let json = try ShimFixtures.text("sora/normal/module.json")
        let address = try #require(URL(string: "https://sora.example.test/module.json"))
        let module = try SoraModule(json: Data(json.utf8), address: address)
        #expect(module.entry.scriptID == "sora.example-sora")
        #expect(module.entry.lang == "en")
        #expect(module.entry.types == ["anime"])
        #expect(module.entry.format == .sora)
        #expect(!module.entry.isVerified)
        #expect(module.scriptURL.absoluteString == "https://sora.example.test/module.js")
        #expect(throws: MediaRuntimeError.self) { try SoraModule(json: Data("[]".utf8), address: address) }
        #expect(throws: MediaRuntimeError.self) { try SoraModule(json: Data("{\"sourceName\":\"X\"}".utf8), address: address) }
    }
}
