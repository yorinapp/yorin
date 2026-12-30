import Foundation
import MediaCore
import Testing
@testable import Tachiyomi

/// The Suggestions section's row states, with the source and the three APIs faked (recorded-style JSON, no network).
@MainActor
struct SuggestionsModelTests {
    private struct Down: Error {}

    private let context = SuggestionsContext(
        mode: .manga, title: "Lantern Atelier", sourceID: 1, sourceName: "Example Source", url: "/self", libraryID: 9
    )

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func bump() {
            lock.withLock { value += 1 }
        }

        var count: Int {
            lock.withLock { value }
        }
    }

    private func backend(
        searches: Counter = Counter(),
        results: @escaping @Sendable (String) -> [SourceFound] = { _ in [] },
        failSearch: Bool = false,
        fetch: @escaping SuggestionsFetch = { _ in (Data(), 404) }
    ) -> SuggestionsBackend {
        SuggestionsBackend(
            search: { query, _ in
                searches.bump()
                if failSearch {
                    throw Down()
                }
                return results(query)
            },
            libraryURLs: { ["/b"] },
            libraryTitles: { [Suggestions.normalise("Brushfire Saga")] },
            trackerIDs: { (nil, nil, nil) },
            fetch: fetch,
            cache: SuggestionsCache()
        )
    }

    private let found: @Sendable (String) -> [SourceFound] = { _ in
        [
            SourceFound(url: "/a", title: "Paper Crowns", cover: nil),
            SourceFound(url: "/b", title: "Glass Garden", cover: nil),
        ]
    }

    private nonisolated static let anilistRecs = """
    {"data":{"Media":{"id":1,"idMal":2,"recommendations":{"nodes":[
     {"rating":4,"mediaRecommendation":{"id":10,"idMal":null,"title":{"romaji":"Brushfire Saga"},"synonyms":[],"coverImage":null}}]}}}}
    """

    @Test func startsIdleAndLoadsTheSourceRowOncePerSeries() async {
        let model = SuggestionsModel()
        let searches = Counter()
        let backend = backend(searches: searches, results: found)
        #expect(model.source == .idle && model.recommended == .idle)
        await model.loadSource(context, backend: backend)
        guard case let .loaded(cards) = model.source else {
            Issue.record("not loaded")
            return
        }
        #expect(cards.map(\.url) == ["/a", "/b"])
        #expect(model.isInLibrary(cards[1]) && !model.isInLibrary(cards[0]))
        let after = searches.count
        await model.loadSource(context, backend: backend)
        #expect(searches.count == after)
    }

    @Test func aSecondPageReadsTheCacheNotTheSource() async {
        let searches = Counter()
        let shared = backend(searches: searches, results: found)
        let first = SuggestionsModel()
        await first.loadSource(context, backend: shared)
        let after = searches.count
        let second = SuggestionsModel()
        await second.loadSource(context, backend: shared)
        #expect(searches.count == after)
        #expect(second.source == first.source)
    }

    @Test func nothingFoundIsEmptyAndABrokenSourceIsFailed() async {
        let empty = SuggestionsModel()
        await empty.loadSource(context, backend: backend())
        #expect(empty.source == .empty)
        let failed = SuggestionsModel()
        await failed.loadSource(context, backend: backend(failSearch: true))
        #expect(failed.source == .failed)
        // Retry loads again after a failure.
        await failed.loadSource(context, backend: backend(results: found), force: true)
        #expect(failed.source != .failed)
    }

    @Test func recommendedShowsWhatAnsweredAndNamesWhoDidNot() async {
        let model = SuggestionsModel()
        let fetch: SuggestionsFetch = { request in
            if request.url?.host == "graphql.anilist.co" {
                let body = String(data: request.httpBody ?? Data(), encoding: .utf8) ?? ""
                return body.contains("Page(") ? (
                    Data(
                        #"{"data":{"Page":{"media":[{"id":1,"idMal":2,"title":{"romaji":"Lantern Atelier"},"synonyms":[]}]}}}"#
                            .utf8
                    ),
                    200
                )
                    : (Data(Self.anilistRecs.utf8), 200)
            }
            return (Data(), 503)
        }
        await model.loadRecommended(context, backend: backend(fetch: fetch))
        guard case let .loaded(cards) = model.recommended else {
            Issue.record("not loaded")
            return
        }
        #expect(cards.first?.title == "Brushfire Saga")
        #expect(Set(model.failedProviders) == [.mangaupdates, .myanimelist])
        #expect(model.isInLibrary(cards[0]))
    }

    @Test func everyProviderDownIsFailedNotEmpty() async {
        let model = SuggestionsModel()
        await model.loadRecommended(context, backend: backend(fetch: { _ in (Data(), 503) }))
        #expect(model.recommended == .failed)
        // MyAnimeList needs AniList's id for an untracked series, so it is not asked when AniList is down.
        #expect(Set(model.failedProviders) == [.anilist, .mangaupdates])
    }

    @Test func theSectionShowsOnlyWithTheSwitchAndARowOn() {
        #expect(SuggestionsSettings.isVisible(enabled: true, fromSource: true, recommended: false))
        #expect(SuggestionsSettings.isVisible(enabled: true, fromSource: false, recommended: true))
        #expect(!SuggestionsSettings.isVisible(enabled: true, fromSource: false, recommended: false))
        #expect(!SuggestionsSettings.isVisible(enabled: false, fromSource: true, recommended: true))
    }

    @Test func aSingleStrongMatchOpensDirectly() {
        let one = [
            SourceFound(url: "/x", title: "Brushfire Saga", cover: nil),
            SourceFound(url: "/y", title: "Unrelated", cover: nil),
        ]
        #expect(SuggestionsActions.confidentMatch("Brushfire Saga", in: one)?.url == "/x")
        let two = one + [SourceFound(url: "/z", title: "Brushfire Saga", cover: nil)]
        #expect(SuggestionsActions.confidentMatch("Brushfire Saga", in: two) == nil)
    }
}
