import Foundation
import Testing
@testable import MediaCore

/// `contracts/fixtures/playback/resume-source.json`: the source a Continue plays from, never a metadata provider.
struct ResumeSourceFixtureTests {
    private let fixture: [String: Any]

    init() throws {
        fixture = try Fixtures.json("playback/resume-source.json")
    }

    @Test func providersMatchTheFixture() {
        let names = Set(JSONValue.array(fixture["metadataProviders"]).compactMap(JSONValue.string))
        #expect(names == ResumeSource.metadataProviders)
    }

    @Test func metadataOnlyNames() {
        for case let row as [String: Any] in JSONValue.array(fixture["isMetadataOnly"]) {
            let name = JSONValue.string(row["name"]) ?? ""
            #expect(ResumeSource.isMetadataOnly(name) == JSONValue.bool(row["metadataOnly"]), "\(name)")
        }
    }

    @Test func decide() {
        for case let row as [String: Any] in JSONValue.array(fixture["decide"]) {
            let got = ResumeSource.decide(
                origin: JSONValue.string(row["origin"]) ?? "",
                played: JSONValue.string(row["played"]),
                picked: JSONValue.string(row["picked"])
            )
            let want: PlayPressAction = switch JSONValue.string(row["action"]) {
            case "playFrom": .playFrom(JSONValue.string(row["source"]) ?? "")
            case "ask": .ask(note: nil)
            default: .playBest
            }
            #expect(got == want, "\(row["name"] ?? "")")
        }
    }
}
