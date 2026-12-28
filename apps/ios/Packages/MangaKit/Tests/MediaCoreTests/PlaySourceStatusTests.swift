import Foundation
import Testing
@testable import MediaCore

struct PlaySourceStatusTests {
    private func stream(_ quality: String?, _ label: String?) -> MediaStream {
        MediaStream(url: "https://example.invalid/\(quality ?? "x")/\(label ?? "y")", quality: quality, label: label)
    }

    @Test func summarisesBestQualityAndServers() {
        let status = PlaySourceStatus.from([stream("720p", "A"), stream("1080p", "A"), stream("480p", "B")])
        #expect(status == .available(bestQuality: "1080p", servers: 2))
        #expect(status.caption(episode: "E5") == "1080p · 2 servers")
        #expect(!status.isDimmed)
    }

    @Test func oneUnlabelledAutoStreamIsOneServer() {
        let status = PlaySourceStatus.from([stream("Auto", nil)])
        #expect(status.caption(episode: "E5") == "1 server")
    }

    @Test func noStreamsMeansTheSourceDoesntHaveIt() {
        #expect(PlaySourceStatus.from([]) == .missing)
        #expect(PlaySourceStatus.from(nil).caption(episode: "E5") == "Doesn't have E5")
        #expect(PlaySourceStatus.missing.isDimmed)
        #expect(PlaySourceStatus.checking.caption(episode: "E5") == "Checking…")
        #expect(PlaySourceStatus.unknown.caption(episode: "E5") == nil)
    }
}
