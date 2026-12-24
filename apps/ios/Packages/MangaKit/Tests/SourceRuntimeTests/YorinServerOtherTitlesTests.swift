import Foundation
import Testing
@testable import SourceRuntime

struct YorinServerOtherTitlesTests {
    private func ext(_ name: String, installed: Bool = true, use: Bool?) -> YorinServerExtension {
        YorinServerExtension(
            internalName: name, name: name, version: "1", installedVersion: installed ? "1" : nil, error: nil,
            useForOtherTitles: use
        )
    }

    @Test func hiddenWithoutTheField() {
        #expect(!YorinServerOtherTitles.isAvailable([ext("A", use: nil), ext("B", installed: false, use: true)]))
        #expect(YorinServerOtherTitles.isAvailable([ext("A", use: nil), ext("B", use: false)]))
        #expect(!YorinServerOtherTitles.isAvailable([]))
    }

    @Test func mainSwitchFollowsEveryExtension() {
        let mixed = [ext("A", use: true), ext("B", use: false), ext("C", installed: false, use: nil)]
        #expect(!YorinServerOtherTitles.allOn(mixed))
        #expect(YorinServerOtherTitles.toChange(mixed, to: true).map(\.internalName) == ["B"])
        #expect(YorinServerOtherTitles.toChange(mixed, to: false).map(\.internalName) == ["A"])
        let on = [ext("A", use: true), ext("B", use: true)]
        #expect(YorinServerOtherTitles.allOn(on))
        #expect(YorinServerOtherTitles.toChange(on, to: true).isEmpty)
        #expect(!YorinServerOtherTitles.allOn([]))
    }

    @Test func readsTheEnginesAnswer() {
        let json: [String: Any] = ["internalName": "A", "useForOtherTitles": false, "useForOtherTitlesDefault": true]
        #expect(YorinServerOtherTitles.settings(json) == .init(
            internalName: "A", useForOtherTitles: false, useForOtherTitlesDefault: true
        ))
        #expect(YorinServerOtherTitles.settings(["internalName": "A"]) == nil)
    }

    @Test func extensionEntriesDecodeWithAndWithoutTheField() throws {
        let old = Data(#"{"internalName":"A","name":"A","version":"1","installedVersion":"1","error":null,"types":[]}"#
            .utf8)
        #expect(try JSONDecoder().decode(YorinServerExtension.self, from: old).useForOtherTitles == nil)
        var entry = ext("A", use: true)
        let data = try JSONEncoder().encode(entry)
        #expect(try JSONDecoder().decode(YorinServerExtension.self, from: data).useForOtherTitles == true)
        entry.useForOtherTitles = false
        #expect(entry.useForOtherTitles == false)
    }
}
