import MangaCore
import MangaData
import Observation
import SwiftUI

/// The failures of the last library update (manga, media and novels), kept on disk so they survive a restart. A
/// run clears its libraries' old failures when it starts and writes the new ones when it ends; the "Update errors"
/// screen lists them and retries them.
@MainActor
@Observable
final class UpdateErrors {
    private(set) var log: UpdateFailureLog
    /// Failures being retried now, by `UpdateFailure.id`.
    private(set) var retrying: Set<String> = []
    @ObservationIgnored private let store: UpdateFailureStore
    /// Failures were seen on the screen up to this run (its `finishedAt`): the banner hides until the next run.
    @ObservationIgnored @AppStorage("update_errors_seen_at") private var seenAt = 0.0

    nonisolated static var standardURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("update-errors.json")
    }

    init(store: UpdateFailureStore = UpdateFailureStore(url: UpdateErrors.standardURL)) {
        self.store = store
        log = store.load()
    }

    var failures: [UpdateFailure] {
        log.failures
    }

    var count: Int {
        log.count
    }

    var finishedAt: Date? {
        log.finishedAt > 0 ? Date(timeIntervalSince1970: Double(log.finishedAt) / 1000) : nil
    }

    /// The library banner: failures from a run the screen has not shown yet.
    var showsBanner: Bool {
        !log.failures.isEmpty && Double(log.finishedAt) > seenAt
    }

    func markSeen() {
        seenAt = Double(log.finishedAt)
    }

    /// A run of these libraries starts: their old failures leave.
    func starting(_ kinds: Set<UpdateFailureKind>) {
        update(log.starting(kinds: kinds))
    }

    /// A run of these libraries ends with these failures.
    func finished(_ kinds: Set<UpdateFailureKind>, failures: [UpdateFailure], at time: Millis = .now) {
        update(log.finished(kinds: kinds, failures: failures, at: time))
    }

    /// A partial run (one category) adds its failures to the log without clearing the others.
    func add(_ failures: [UpdateFailure]) {
        guard !failures.isEmpty else { return }
        var merged = failures.reduce(log) { $0.replacing($1) }
        merged.finishedAt = max(merged.finishedAt, .now)
        update(merged)
    }

    private func update(_ new: UpdateFailureLog) {
        guard new != log else { return }
        log = new
        store.save(new)
    }

    // MARK: Retry

    /// Updates one title again. A title that works leaves the list; one that fails again shows its new reason.
    func retry(_ failure: UpdateFailure, app: AppModel, preferences: AppPreferences) async {
        guard retrying.insert(failure.id).inserted else { return }
        defer { retrying.remove(failure.id) }
        do {
            try await UpdateRetry.run(failure, app: app, preferences: preferences)
            update(log.resolving([failure.id]))
            if failure.kind != .manga {
                MediaModeStore.shared.libraryChanged()
            }
        } catch {
            let again = UpdateFailure(
                kind: failure.kind,
                titleID: failure.titleID,
                title: failure.title,
                coverURL: failure.coverURL,
                sourceID: failure.sourceID,
                sourceName: failure.sourceName,
                error: error
            )
            update(log.replacing(again))
        }
    }

    /// Drops the failures of titles that left the library since (removed, or moved to another source with Migrate).
    func prune(app: AppModel) async {
        var gone: Set<String> = []
        for failure in failures {
            let inLibrary: Bool = switch failure.kind {
            case .manga: await (try? app.database.manga(id: failure.titleID))?.favorite ?? false
            case .media: await (try? app.database.media(id: failure.titleID))?.favorite ?? false
            case .novel: await (try? app.database.novel(id: failure.titleID))?.favorite ?? false
            }
            if !inLibrary {
                gone.insert(failure.id)
            }
        }
        if !gone.isEmpty {
            update(log.resolving(gone))
        }
    }

    /// Retries every listed title, one after the other.
    func retryAll(app: AppModel, preferences: AppPreferences) async {
        for failure in failures {
            guard !Task.isCancelled else { return }
            await retry(failure, app: app, preferences: preferences)
        }
        Haptics.play(failures.isEmpty ? .success : .failure)
    }
}

/// Refreshes one title the way the library update does, throwing what went wrong.
@MainActor
enum UpdateRetry {
    struct Missing: LocalizedError {
        let what: String
        var errorDescription: String? {
            what
        }
    }

    static func run(_ failure: UpdateFailure, app: AppModel, preferences: AppPreferences) async throws {
        switch failure.kind {
        case .manga: try await manga(failure, app: app, preferences: preferences)
        case .media: try await media(failure, app: app, preferences: preferences)
        case .novel: try await novel(failure, app: app)
        }
    }

    private static func manga(_ failure: UpdateFailure, app: AppModel, preferences: AppPreferences) async throws {
        guard let manga = try await app.database.manga(id: failure.titleID) else {
            throw Missing(what: "Title not found in the library")
        }
        guard let source = app.catalog(id: manga.source) else {
            throw Missing(what: "extension not installed")
        }
        let stored = try await app.database.chapters(mangaID: failure.titleID)
        let update = try await app.health.recording(manga.source, .libraryUpdate) {
            try await source.mangaUpdate(
                manga.sManga,
                chapters: stored.map(\.sChapter),
                fetchDetails: preferences.libraryUpdateRefreshDetails,
                fetchChapters: true
            )
        }
        var current = manga
        if preferences.libraryUpdateRefreshDetails,
           let updated = try await app.database.updateDetails(mangaID: failure.titleID, from: update.manga) {
            current = updated
        }
        if !update.chapters.isEmpty {
            _ = try await app.database.syncChapters(update.chapters, manga: current)
        }
        UpdateCheckTimes.shared.record(failure.titleID)
    }

    private static func media(_ failure: UpdateFailure, app: AppModel, preferences: AppPreferences) async throws {
        guard let record = try await app.database.media(id: failure.titleID) else {
            throw Missing(what: "Title not found in the library")
        }
        try await MediaUpdateService.shared.refreshOne(record, app: app)
    }

    private static func novel(_ failure: UpdateFailure, app: AppModel) async throws {
        guard let novel = try await app.database.novel(id: failure.titleID) else {
            throw Missing(what: "Title not found in the library")
        }
        try await NovelRefresher.refresh(novel, app: app)
    }
}

/// How the screen words a failure.
enum UpdateErrorsText {
    static func reason(_ failure: UpdateFailure) -> String {
        switch failure.reason {
        case .sourceNoResponse: String(localized: "Source didn't respond")
        case .network: String(localized: "Network error")
        case .notFound: String(localized: "Title not found on source")
        case .sourceMissing: String(localized: "Source not installed")
        case .other: failure.message.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Couldn't update")
        }
    }

    static func systemImage(_ reason: UpdateFailureReason) -> String {
        switch reason {
        case .sourceNoResponse: "timer"
        case .network: "wifi.slash"
        case .notFound: "magnifyingglass.circle"
        case .sourceMissing: "puzzlepiece.extension"
        case .other: "exclamationmark.circle"
        }
    }

    /// "6 titles couldn't update", "1 title couldn't update".
    static func headline(count: Int) -> String {
        count == 1 ? String(localized: "1 title couldn't update") : String(localized: "\(count) titles couldn't update")
    }

    /// "Last update 10 min ago".
    static func lastUpdate(_ date: Date?) -> String? {
        date.map {
            let relative = $0.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))
            return String(localized: "Last update \(relative)")
        }
    }

    /// "6 couldn't update" on the library banner.
    static func banner(count: Int) -> String {
        String(localized: "\(count) couldn't update")
    }
}
