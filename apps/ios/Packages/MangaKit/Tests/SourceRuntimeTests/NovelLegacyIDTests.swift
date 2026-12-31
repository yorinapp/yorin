import Foundation
import Testing
@testable import SourceRuntime

struct NovelLegacyIDTests {
    private func source(_ id: String, legacy: [String] = []) throws -> LocalSourceInfo {
        let json: [String: Any] = [
            "id": id, "name": "N", "lang": "en", "supportsLatest": false, "novel": true, "legacyIds": legacy,
        ]
        return try JSONDecoder().decode(LocalSourceInfo.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func aLegacyIDMovesUnlessALoadedSourceHasIt() throws {
        let moved = try source("9", legacy: ["5", "x"])
        #expect(LegacySourceIDs.moves([moved], owned: []) == [5: 9])
        #expect(LegacySourceIDs.moves([moved], owned: [5]).isEmpty)
        #expect(try LegacySourceIDs.moves([moved, source("5")], owned: []).isEmpty)
    }
}
