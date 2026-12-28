import Foundation
import MediaCore
import Testing
@testable import Tachiyomi

/// `docs/streaming-reliability.md`: the player retries, switches engine and refreshes a link before it fails over.
extension PlayerModelTests {
    private static let one = MediaStream(url: "https://a.test/one.mp4", label: "A")
    private static let two = MediaStream(url: "https://a.test/two.mp4", label: "B")

    private func started(_ streams: [MediaStream]) async -> PlayerModel {
        let model = makeModel(streams: [1: streams])
        model.retryDelayMs = 0
        await model.start()
        return model
    }

    @Test func aTransientFailureReopensTheSameStreamAtTheSamePositionTwiceThenFailsOver() async {
        let model = await started([Self.one, Self.two])
        engine.emit(.ready(durationMs: 1_440_000))
        engine.positionMs = 90000
        engine.emit(.failed("The request timed out."))
        await settle { engine.loads.count == 2 }
        #expect(engine.loads.map(\.url) == [Self.one.url, Self.one.url])
        #expect(engine.loads.last?.startMs == 90000)
        #expect(engine.rebuilds == 0)
        engine.emit(.failed("The request timed out."))
        await settle { engine.loads.count == 3 }
        #expect(engine.loads.last?.url == Self.one.url)
        #expect(engine.rebuilds == 1, "the second retry rebuilds the engine")
        engine.emit(.failed("The request timed out."))
        await settle { engine.loads.count == 4 }
        #expect(engine.loads.last?.url == Self.two.url)
        _ = model
    }

    @Test func aPermanentFailureWhileStartingSwitchesEngineOnceThenFailsOver() async {
        engine.canSwitch = true
        let model = await started([Self.one, Self.two])
        engine.emit(.failed("Failed to recognize file format"))
        #expect(engine.switches.count == 1)
        #expect(engine.loads.count == 1)
        engine.emit(.failed("Failed to recognize file format"))
        await settle { engine.loads.count == 2 }
        #expect(engine.loads.last?.url == Self.two.url)
        _ = model
    }

    @Test func aMissingFileDoesNotSwitchEngine() async {
        engine.canSwitch = true
        let model = await started([Self.one, Self.two])
        engine.emit(.failed("HTTP error 404 Not Found"))
        await settle { engine.loads.count == 2 }
        #expect(engine.switches.isEmpty)
        #expect(engine.loads.last?.url == Self.two.url)
        _ = model
    }

    @Test func anUncachedDebridStreamIsNeverFailedOverTo() async {
        let uncached = MediaStream(url: "https://c.test/u.mp4", label: "C", debrid: "rd", cached: false)
        let model = await started([Self.one, uncached])
        engine.emit(.failed("HTTP error 404 Not Found"))
        await settle { model.isDeadEnd }
        #expect(model.isDeadEnd)
        #expect(engine.loads.count == 1)
    }

    @Test func failoverTriesTheFailedProvidersOtherStreamsFirst() async {
        let sameA = MediaStream(url: "https://a.test/other.mp4", label: "A")
        let model = await started([Self.one, Self.two, sameA])
        #expect(engine.loads.first?.url == Self.one.url)
        engine.emit(.failed("HTTP error 404 Not Found"))
        await settle { engine.loads.count == 2 }
        #expect(engine.loads.last?.url == sameA.url)
        _ = model
    }

    @Test func theStartWatchdogCountsBufferGrowthNotJustTime() async {
        let model = await started([Self.one])
        var clock = Date(timeIntervalSince1970: 1000)
        model.now = { clock }
        model.startedOpeningAt = clock
        model.lastGrowthAt = clock
        model.lastLoadedMs = 0
        clock += 19
        #expect(!model.startTimedOut(capMs: 60000))
        engine.loaded = 5000
        _ = model.startTimedOut(capMs: 60000)
        clock += 15
        #expect(!model.startTimedOut(capMs: 60000), "the buffer grew 15 s ago")
        clock += 6
        #expect(model.startTimedOut(capMs: 60000), "20 s without growth")
    }

    @Test func aStallSeeksThenRebuildsThenFailsOver() async {
        let model = await started([Self.one, Self.two])
        engine.emit(.ready(durationMs: 1_440_000))
        engine.emit(.playing(true))
        engine.positionMs = 10000
        engine.emit(.time(positionMs: 10000, bufferedMs: 12000))
        engine.emit(.buffering(true))
        model.handleStall()
        #expect(engine.seeks.last == 12500)
        model.handleStall()
        await settle { engine.loads.count == 2 }
        #expect(engine.rebuilds == 1)
        #expect(engine.loads.last?.url == Self.one.url)
    }

    @Test func aLocalFileTheFirstEngineCannotOpenSwitchesEngineOnceThenFailsOver() async {
        engine.canSwitch = true
        let local = MediaStream(url: "file:///tmp/episode-1.mp4", label: "Downloaded")
        let model = await started([local, Self.two])
        engine.emit(.failed("Failed to recognize file format"))
        #expect(engine.switches.count == 1)
        engine.emit(.failed("Failed to recognize file format"))
        await settle { engine.loads.count == 2 }
        #expect(engine.switches.count == 1)
        #expect(engine.loads.last?.url == Self.two.url)
        _ = model
    }
}
