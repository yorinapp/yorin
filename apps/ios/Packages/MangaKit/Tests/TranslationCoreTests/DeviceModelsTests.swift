import Foundation
import Testing
@testable import TranslationCore

@Suite("On-device models")
struct DeviceModelsTests {
    @Test func catalogueEqualsFixture() throws {
        var url = URL(fileURLWithPath: #filePath)
        // DeviceModelsTests.swift, TranslationCoreTests, Tests, MangaKit, Packages, ios, apps.
        for _ in 0 ..< 7 {
            url.deleteLastPathComponent()
        }
        let data = try Data(contentsOf: url.appendingPathComponent("contracts/fixtures/translation/device-models.json"))
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let models = try #require(root["models"] as? [[String: Any]])
        #expect(models.count == DeviceModels.all.count)
        for (json, model) in zip(models, DeviceModels.all) {
            #expect(json["id"] as? String == model.id)
            #expect(json["name"] as? String == model.name)
            #expect(json["blurb"] as? String == model.blurb)
            #expect(json["url"] as? String == model.url)
            #expect((json["bytes"] as? NSNumber)?.int64Value == model.bytes)
            #expect(json["sha256"] as? String == model.sha256)
            #expect(json["licence"] as? String == model.licence)
            #expect((json["minMemoryGB"] as? NSNumber)?.intValue == model.minMemoryGB)
            #expect((json["context"] as? NSNumber)?.intValue == model.context)
            #expect((json["noThink"] as? NSNumber)?.boolValue == model.noThink)
        }
    }

    @Test func iosMemoryGate() throws {
        let big = try #require(DeviceModels.model("gemma-3-4b"))
        // A 6 GB iPhone (reports about 5.5 GB) can't run the 4B models; an 8 GB one (about 7.4 GB) can.
        #expect(!big.isSupportedOnIOS(physicalMemory: 5_900_000_000))
        #expect(big.isSupportedOnIOS(physicalMemory: 7_400_000_000))
        #expect(big.iosContext == 2048)
        let qwen = try #require(DeviceModels.model("qwen3-1.7b"))
        #expect(qwen.isSupportedOnIOS(physicalMemory: 5_900_000_000))
    }

    @Test func memoryGate() throws {
        let big = try #require(DeviceModels.model("gemma-3-4b"))
        #expect(big.minMemoryGB == 6)
        // A 6 GB iPhone reports about 5.5 GB.
        #expect(big.isSupported(physicalMemory: 5_900_000_000))
        #expect(big.isSupported(physicalMemory: 8 * 1_073_741_824))
        #expect(!big.isSupported(physicalMemory: 4 * 1_073_741_824))
        let small = try #require(DeviceModels.model("gemma-3-1b"))
        #expect(small.isSupported(physicalMemory: 3_700_000_000))
        #expect(!small.isSupported(physicalMemory: 2 * 1_073_741_824))
    }

    @Test func removedModelsAreGone() {
        #expect(DeviceModels.model("gemma-3-270m") == nil)
        #expect(DeviceModels.model("qwen3-0.6b") == nil)
        #expect(DeviceModels.all.map(\.id) == ["gemma-3-1b", "qwen3-1.7b", "gemma-3-4b", "qwen3-4b"])
    }

    @Test func qwenPromptDisablesThinking() throws {
        let qwen = try #require(DeviceModels.model("qwen3-1.7b"))
        let gemma = try #require(DeviceModels.model("gemma-3-1b"))
        let line = SmallModel.lineSystem(source: "ja", target: "sr-Latn")
        #expect(DeviceModels.systemPrompt(for: qwen, line) == line + " /no_think")
        #expect(DeviceModels.systemPrompt(for: gemma, line) == line)
    }

    @Test func thinkingIsStripped() {
        #expect(DeviceModels.stripThinking("<think>\n\n</think>\n\n{\"t\":[]}") == "{\"t\":[]}")
        #expect(DeviceModels.stripThinking("<think>hm {\"t\":1}</think>ok") == "ok")
        #expect(DeviceModels.stripThinking("<think>never closed") == "")
        #expect(DeviceModels.stripThinking("reasoning</think>answer") == "answer")
        #expect(DeviceModels.stripThinking("plain") == "plain")
    }
}
