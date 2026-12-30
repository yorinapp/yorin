import MangaData
import MediaCore
import SwiftUI

/// Continue watching cards, Recents and Updates: Play as Settings → Watching → When I press Play says
/// (`PlayPress.decide`), the same as on a title page. Where to watch lives on the title page, so asking opens the
/// page with Where to watch on top (`PendingPlayAsk`).
@MainActor
enum CardPlay {
    /// `build` makes the player's session as the card always did (resume, or the update's episode).
    static func press(
        media: MediaRecord,
        episodeID: Int64?,
        target: MediaTarget,
        app: AppModel,
        navigate: NavigateAction,
        present: @escaping @MainActor (PresentedPlayback?) -> Void,
        build: () async throws -> PresentedPlayback
    ) async throws {
        let remembered = LastSourcePlay.remembered(
            app: app,
            mediaID: media.id,
            entryURL: media.url,
            isStremio: media.sourceID == MediaRecord.stremioSourceID
        )
        // The last source played from (never a metadata provider); without one, a title added from AniList opens
        // Where to watch, as its own source only describes it.
        let origin = app.media.sourceName(id: media.sourceID)
        switch ResumeSource.decide(origin: origin, played: remembered, picked: nil) {
        case .playBest:
            let presented = try await build()
            present(presented)
        case let .ask(note):
            ask(target: target, episodeID: episodeID, note: note, navigate: navigate)
        case let .playFrom(source):
            let presented = try await build()
            switch await LastSourcePlay.lock(presented.session, to: source) {
            case let .ask(note):
                ask(target: target, episodeID: episodeID, note: note, navigate: navigate)
            case var .play(session):
                session.callbacks.onSourceFailed = { failed, source in
                    present(nil)
                    Task {
                        try? await Task.sleep(for: .milliseconds(700))
                        ask(
                            target: target,
                            episodeID: failed.id,
                            note: "No source could play \(failed.numberLabel)",
                            navigate: navigate
                        )
                    }
                }
                // "Change" on the failover line: the title page opens "Watch E5 from" for the episode.
                session.callbacks.onChangeSource = { episode in
                    present(nil)
                    Task {
                        try? await Task.sleep(for: .milliseconds(700))
                        ask(target: target, episodeID: episode.id, note: nil, navigate: navigate, choosing: true)
                    }
                }
                present(PresentedPlayback(session: session))
            }
        }
    }

    /// A Continue watching card or history row: resumes the history's episode.
    static func resume(
        _ item: MediaHistoryItem,
        app: AppModel,
        incognito: Bool,
        navigate: NavigateAction,
        present: @escaping @MainActor (PresentedPlayback?) -> Void
    ) async throws {
        do {
            try await press(
                media: item.media,
                episodeID: item.episode.id,
                target: item.target,
                app: app,
                navigate: navigate,
                present: present
            ) {
                try await MediaPlaybackBuilder.resume(item, app: app, incognito: incognito)
            }
        } catch let MediaPlaybackError.sourceMissing(name) {
            // The title's source isn't installed here: Where to watch plays it from the providers this device has.
            ask(target: item.target, episodeID: item.episode.id, note: notInstalledNote(name), navigate: navigate)
        }
    }

    static func notInstalledNote(_ name: String) -> String {
        "\(name) isn’t installed here. Pick where to continue."
    }

    /// A new episode in Updates.
    static func play(
        _ item: MediaUpdateItem,
        app: AppModel,
        incognito: Bool,
        navigate: NavigateAction,
        present: @escaping @MainActor (PresentedPlayback?) -> Void
    ) async throws {
        do {
            try await press(
                media: item.media,
                episodeID: item.episode.id,
                target: item.target,
                app: app,
                navigate: navigate,
                present: present
            ) {
                try await MediaPlaybackBuilder.play(item, app: app, incognito: incognito)
            }
        } catch let MediaPlaybackError.sourceMissing(name) {
            ask(target: item.target, episodeID: item.episode.id, note: notInstalledNote(name), navigate: navigate)
        }
    }

    private static func ask(
        target: MediaTarget,
        episodeID: Int64?,
        note: String?,
        navigate: NavigateAction,
        choosing: Bool = false
    ) {
        PendingPlayAsk.shared.request = PendingPlayAsk.Request(
            sourceID: target.sourceID,
            url: target.url,
            episodeID: episodeID,
            note: note,
            choosing: choosing
        )
        navigate(.mediaDetail(target))
    }
}

/// Where to watch asked for from outside the title page (a Continue watching card): the page opens it once loaded.
@MainActor
final class PendingPlayAsk {
    static let shared = PendingPlayAsk()

    struct Request {
        let sourceID: Int64
        let url: String
        let episodeID: Int64?
        let note: String?
        /// Play this episode number from the source at once (the title page's "Watch E5 from" sheet moved the title
        /// to another source); `episodeID` and `note` are unused then.
        var playEpisodeNumber: Double?
        /// "E5", for the "<source> doesn't have E5" note when the new source lacks the episode.
        var playEpisodeLabel: String?
        /// Open the "Watch E5 from" sheet for `episodeID` (the failover line's Change), not Where to watch.
        var choosing = false
    }

    var request: Request?

    /// The request for this title, once.
    func take(sourceID: Int64, url: String) -> Request? {
        guard let request, request.sourceID == sourceID, request.url == url else { return nil }
        self.request = nil
        return request
    }
}
