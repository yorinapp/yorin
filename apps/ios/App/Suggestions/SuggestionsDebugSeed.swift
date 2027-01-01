#if DEBUG
    import Foundation
    import MangaCore
    import MangaData
    import MediaCore
    import SwiftUI

    /// For screenshots of Suggestions (`-uitest-suggestions <scene>`, debug builds only): one invented series in the
    /// library, a source no extension has, and canned answers in place of the network. Scenes: `series`, `collapsed`,
    /// `sheet` (opens the first recommendation), `seeall`, `partial` (the MyAnimeList answer fails), `empty` (nothing
    /// on the source).
    enum SuggestionsDebugSeed {
        static let argument = "-uitest-suggestions"
        static let sourceID: Int64 = 7_770_012
        static let sourceName = "Example Source"
        static let seriesURL = "/lantern-atelier"

        static var scene: String? {
            let arguments = ProcessInfo.processInfo.arguments
            return arguments.firstIndex(of: argument)
                .flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }

        /// The first recommendation opens its sheet by itself (scene `sheet`).
        static var opensSheet: Bool {
            scene == "sheet"
        }

        /// The canned backend while a scene is on.
        @MainActor
        static func backend(for context: SuggestionsContext) -> SuggestionsBackend? {
            guard let scene, context.sourceID == sourceID else { return nil }
            let covers = coverMap()
            let partial = scene == "partial"
            let empty = scene == "empty"
            return SuggestionsBackend(
                search: { _, _, _ in
                    guard !empty else { return [] }
                    return similar
                        .map { SourceFound(url: $0.url, title: $0.title, cover: covers[$0.title] ?? nil) }
                        + [SourceFound(url: seriesURL, title: "Lantern Atelier", cover: nil)]
                },
                libraryURLs: { ["/moonlit-workshop"] },
                libraryTitles: { [Suggestions.normalise("Atlas of Wands")] },
                trackerIDs: { (nil, nil, nil) },
                fetch: { request in canned(request, covers: covers, jikanFails: partial) },
                cache: SuggestionsCache()
            )
        }

        private static let similar: [(url: String, title: String, hue: Double)] = [
            ("/ink-and-ember", "Ink & Ember", 0.62), ("/the-last-lantern", "The Last Lantern", 0.42),
            ("/moonlit-workshop", "Moonlit Workshop", 0.92), ("/glass-garden", "Glass Garden", 0.74),
            ("/paper-crowns", "Paper Crowns", 0.14), ("/salt-and-smoke", "Salt & Smoke", 0.3),
            ("/the-tin-orchard", "The Tin Orchard", 0.5), ("/harbor-of-wicks", "Harbor of Wicks", 0.84),
        ]

        /// id, title, hue, MAL id, providers it appears at: AniList, MangaUpdates, MyAnimeList.
        private static let recs: [(id: Int, title: String, hue: Double, mal: Int?, al: Bool, mu: Bool, jikan: Bool)] = [
            (201, "Brushfire Saga", 0.14, 8001, true, true, true),
            (202, "The Spell Weaver", 0.55, 8005, true, false, true),
            (203, "Copper Familiar", 0.02, nil, false, true, false),
            (204, "Atlas of Wands", 0.24, nil, true, false, false),
            (205, "Rune Bakery", 0.85, nil, true, true, false),
            (206, "Wayfarer's Ink", 0.68, 8010, false, false, true),
        ]

        @MainActor
        private static func cover(_ title: String, hue: Double) -> String? {
            (try? LibraryTrackingDebugSeed.coverFile(title, hue: CGFloat(hue), name: "sugg-\(title)"))?.absoluteString
        }

        @MainActor
        private static func coverMap() -> [String: String?] {
            var map: [String: String?] = [:]
            for item in similar {
                map[item.title] = cover(item.title, hue: item.hue)
            }
            for item in recs {
                map[item.title] = cover(item.title, hue: item.hue)
            }
            return map
        }

        private static func json(_ object: Any) -> Data {
            (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
        }

        private static func canned(_ request: URLRequest, covers: [String: String?], jikanFails: Bool) -> (Data, Int) {
            let host = request.url?.host ?? ""
            let body = String(data: request.httpBody ?? Data(), encoding: .utf8) ?? ""
            if host.contains("anilist") {
                if body.contains("Page(") {
                    return (json(["data": ["Page": ["media": [
                        ["id": 101, "idMal": 7001, "title": ["romaji": "Lantern Atelier"], "synonyms": [String]()],
                    ]]]]), 200)
                }
                let nodes = recs.filter(\.al).enumerated().map { index, rec in
                    ["rating": 100 - index * 10, "mediaRecommendation": [
                        "id": rec.id, "idMal": rec.mal as Any? ?? NSNull(), "title": ["romaji": rec.title],
                        "synonyms": [String](),
                        "coverImage": ["large": (covers[rec.title] ?? nil) as Any? ?? NSNull()],
                    ]] as [String: Any]
                }
                return (json(["data": ["Media": ["id": 101, "idMal": 7001, "recommendations": ["nodes": nodes]]]]), 200)
            }
            if host.contains("mangaupdates") {
                if request.url?.path.hasSuffix("search") == true {
                    return (
                        json(["results": [["record": ["series_id": 9_000_000_001, "title": "Lantern Atelier"]]]]),
                        200
                    )
                }
                let items = recs.filter(\.mu).map { rec in
                    [
                        "series_name": rec.title,
                        "series_id": 9_000_000_000 + rec.id,
                        "series_image": ["url": ["thumb": (covers[rec.title] ?? nil) as Any? ?? NSNull()]],
                    ] as [String: Any]
                }
                return (json(["recommendations": items, "category_recommendations": [Any]()]), 200)
            }
            if jikanFails {
                return (Data(), 503)
            }
            let items = recs.filter(\.jikan).map { rec in
                [
                    "entry": [
                        "mal_id": rec.mal ?? 0,
                        "title": rec.title,
                        "images": ["jpg": ["image_url": (covers[rec.title] ?? nil) as Any? ?? NSNull()]],
                    ],
                    "votes": 10,
                ] as [String: Any]
            }
            return (json(["data": items]), 200)
        }

        @MainActor
        static func runIfRequested(app: AppModel) async {
            guard let scene else { return }
            UserDefaults.standard.set(scene != "collapsed", forKey: SuggestionsSettings.expandedKey)
            UserDefaults.standard.set(true, forKey: SuggestionsSettings.enabledKey)
            do {
                let manga = SManga(
                    url: seriesURL,
                    title: "Lantern Atelier",
                    status: .ongoing,
                    thumbnailURL: cover("Lantern Atelier", hue: 0.08),
                    initialized: true
                )
                let stored = try await app.database.networkToLocalManga(manga, source: sourceID)
                guard let id = stored.id else { return }
                try await app.database.setFavorite(mangaID: id, true)
                MediaModeStore.shared.select(.manga)
                try? await Task.sleep(for: .milliseconds(900))
                if scene == "seeall" {
                    MediaTabSwitch.shared.requestedRoute = .suggestionsSeeAll(
                        SuggestionsContext(
                            mode: .manga, title: "Lantern Atelier", sourceID: sourceID, sourceName: sourceName,
                            url: seriesURL, libraryID: id
                        ),
                        .recommended
                    )
                } else {
                    MediaTabSwitch.shared.requestedRoute = .manga(id: id)
                }
            } catch {
                print("Suggestions seed failed: \(error)")
            }
        }
    }
#endif
