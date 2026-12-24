import Foundation
import MangaCore
import MangaData
import Testing
@testable import Tachiyomi

/// The last library update's failures: recorded by the updater, kept on disk, retried one by one.
@MainActor
struct UpdateErrorsTests {
    private func failure(_ id: Int64, kind: UpdateFailureKind = .manga, source: Int64 = 1) -> UpdateFailure {
        UpdateFailure(
            kind: kind, titleID: id, title: "Title \(id)", sourceID: source, sourceName: "Source",
            reason: .network
        )
    }

    private func store() -> UpdateFailureStore {
        UpdateFailureStore(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).json"))
    }

    @Test func aRunReplacesItsLibrariesAndPersists() {
        let store = store()
        let errors = UpdateErrors(store: store)
        errors.finished([.manga, .novel], failures: [failure(1), failure(2, kind: .novel)], at: 100)
        errors.finished([.media], failures: [failure(3, kind: .media)], at: 200)
        #expect(errors.count == 3)
        #expect(errors.finishedAt == Date(timeIntervalSince1970: 0.2))
        // After a restart the failures are still there.
        #expect(UpdateErrors(store: store).failures.map(\.id) == ["manga-1", "novel-2", "media-3"])
        // The next run of the manga and novel libraries clears theirs as it starts.
        errors.starting([.manga, .novel])
        #expect(UpdateErrors(store: store).failures.map(\.id) == ["media-3"])
    }

    @Test func theBannerShowsOncePerRunUntilSeen() {
        let errors = UpdateErrors(store: store())
        #expect(!errors.showsBanner)
        errors.finished([.manga], failures: [failure(1)], at: .now + 5_000_000_000)
        #expect(errors.showsBanner)
        errors.markSeen()
        #expect(!errors.showsBanner)
        errors.finished([.manga], failures: [failure(1), failure(2)], at: .now + 9_000_000_000)
        #expect(errors.showsBanner)
    }

    @Test func theUpdaterRecordsATitleWhoseExtensionIsGone() async throws {
        let app = AppModel.preview()
        let preferences = try AppPreferences(defaults: #require(UserDefaults(suiteName: "tests.\(UUID().uuidString)")))
        preferences.libraryUpdateRestrictions = []
        let manga = try await app.database.networkToLocalManga(SManga(url: "/m/1", title: "Gone"), source: 424_242)
        let id = try #require(manga.id)
        try await app.database.setFavorite(mangaID: id, true)

        await app.updater.run(app: app, preferences: preferences)

        let recorded = try #require(app.updateErrors.failures.first)
        #expect(recorded.kind == .manga && recorded.titleID == id && recorded.title == "Gone")
        #expect(recorded.reason == .sourceMissing)
        #expect(app.updateErrors.finishedAt != nil)
        // A retry with the extension still gone keeps it listed with the same reason.
        await app.updateErrors.retry(recorded, app: app, preferences: preferences)
        #expect(app.updateErrors.failures.map(\.reason) == [.sourceMissing])
        // Removing the title from the library drops it from the list.
        try await app.database.setFavorite(mangaID: id, false)
        await app.updateErrors.prune(app: app)
        #expect(app.updateErrors.failures.isEmpty)
    }

    @Test func aRetryThatWorksLeavesTheList() async throws {
        let (app, preferences, manga) = try await LibraryUpdaterTests().makeApp()
        let id = try #require(manga.id)
        let sourceID = manga.source
        app.updateErrors.finished([.manga], failures: [
            UpdateFailure(
                kind: .manga, titleID: id, title: manga.title, sourceID: sourceID, sourceName: "Counter",
                reason: .sourceNoResponse
            ),
        ])
        let listed = try #require(app.updateErrors.failures.first)
        await app.updateErrors.retry(listed, app: app, preferences: preferences)
        #expect(app.updateErrors.failures.isEmpty)
        #expect(try await app.database.chapters(mangaID: id).count == 2)
    }

    @Test func aNewRunClearsTheLastOnes() async throws {
        let app = AppModel.preview()
        let preferences = try AppPreferences(defaults: #require(UserDefaults(suiteName: "tests.\(UUID().uuidString)")))
        app.updateErrors.finished([.manga], failures: [failure(1)])
        await app.updater.run(app: app, preferences: preferences)
        #expect(app.updateErrors.failures.isEmpty)
    }

    @Test func wording() {
        #expect(UpdateErrorsText.headline(count: 1) == "1 title couldn't update")
        #expect(UpdateErrorsText.headline(count: 6) == "6 titles couldn't update")
        #expect(UpdateErrorsText.banner(count: 6) == "6 couldn't update")
        var other = failure(1)
        other.reason = .other
        other.message = "Odd parse"
        #expect(UpdateErrorsText.reason(other) == "Odd parse")
        other.reason = .notFound
        #expect(UpdateErrorsText.reason(other) == "Title not found on source")
    }
}
