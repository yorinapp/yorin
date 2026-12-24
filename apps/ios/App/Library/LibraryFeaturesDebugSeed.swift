#if DEBUG
    import MangaCore
    import MangaData
    import MediaCore
    import SourceRuntime
    import SwiftUI

    /// For screenshots of pin to top, Recently added and Update errors (`-uitest-features <scene>`, debug builds
    /// only): a demo manga library of generated covers (invented titles, a source no extension has), two pinned
    /// titles, a few added in the last days, and six update failures. Scenes: `library`, `banner` (the library with
    /// the update errors banner), `errors` (the screen), `errors-empty`, `recents`.
    @MainActor
    enum LibraryFeaturesDebugSeed {
        static let argument = "-uitest-features"
        static let sourceID: Int64 = 7_770_011

        private static let reading = [
            "Starfall Academy", "Velvet Tide", "Moonlit Harbor", "Ashen Crown", "The Quiet Forge", "Paper Lanterns",
            "Iron Bloom", "Hollow Spire", "Glass Orchard",
        ]
        /// Recently added: title and how many days ago.
        private static let added: [(String, Int)] = [
            ("Ember Atlas", 0), ("Cinder Waltz", 2), ("Saltwind Diaries", 5), ("Lumen Gate", 9),
        ]

        static var scene: String? {
            let arguments = ProcessInfo.processInfo.arguments
            return arguments.firstIndex(of: argument)
                .flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }

        static func runIfRequested(app: AppModel) async {
            guard let scene else { return }
            do {
                try await seed(app, scene: scene)
            } catch {
                print("Library features seed failed: \(error)")
            }
            if !scene.contains("-library") || scene == "library", !scene.hasPrefix("anime"),
               !scene.hasPrefix("movies") {
                MediaModeStore.shared.select(.manga)
            }
            switch scene {
            case "errors", "errors-empty": MediaTabSwitch.shared.requestedRoute = .updateErrors
            case "recents": MediaTabSwitch.shared.requested = .recents
            case "anime-library", "movies-library", "anime-categories", "movies-categories":
                await seedMedia(app, scene: scene)
            case "cs-repo": await seedEngine(app)
            default: break
            }
        }

        /// Anime and Movies & TV with one category list: Seasonal (Anime), Films (Movies & TV), Favourites (both).
        private static func seedMedia(_ app: AppModel, scene: String) async {
            let database = app.database
            let modes = MediaModeStore.shared
            modes.featureEnabled = true
            let anime = scene.hasPrefix("anime")
            modes.select(anime ? .anime : .moviesTV)
            do {
                let existing = try await database.mediaCategories()
                guard !existing.contains(where: { $0.name == "Seasonal" }) else { return }
                for status in MediaStatus.allCases where !existing.contains(where: { $0.name == status.rawValue }) {
                    _ = try await database.createMediaCategory(named: status.rawValue)
                }
                let seasonal = try await database.createMediaCategory(named: "Seasonal", section: .anime)
                let films = try await database.createMediaCategory(named: "Films", section: .movies)
                let favourites = try await database.createMediaCategory(named: "Favourites", section: nil)
                let titles: [(String, MediaKind, Int64?)] = [
                    ("Ember Atlas", .anime, seasonal.id), ("Cinder Waltz", .anime, favourites.id),
                    ("Saltwind Diaries", .anime, seasonal.id), ("Lumen Gate", .anime, nil),
                    ("Harbor Lights", .movie, films.id), ("Quiet Cinema", .tv, favourites.id),
                    ("Paper Reels", .movie, films.id), ("Northwind", .tv, nil),
                ]
                for (index, item) in titles.enumerated() {
                    let cover = try LibraryTrackingDebugSeed.coverFile(
                        item.0, hue: CGFloat((index * 5 + 2) % 12) / 12, name: "features-media-\(index)"
                    )
                    var record = MediaRecord(kind: item.1, sourceID: sourceID, url: "/features/\(index)", title: item.0)
                    record.thumbnailURL = cover.absoluteString
                    let stored = try await database.networkToLocalMedia(record)
                    guard let id = stored.id else { continue }
                    try await database.setMediaFavorite(mediaID: id, true, categories: item.2.map { [$0] } ?? [])
                }
                MediaModeStore.shared.libraryChanged()
            } catch {
                print("Media features seed failed: \(error)")
            }
            if scene.hasSuffix("categories") {
                try? await Task.sleep(for: .milliseconds(800))
                MediaTabSwitch.shared.requestedRoute = .debugMediaCategories(anime ? .anime : .moviesTV)
            }
        }

        /// A connected server's CloudStream repository with three installed extensions that report the setting.
        private static func seedEngine(_ app: AppModel) async {
            let base = YorinServerDebugSeed.base
            let serverID = YorinServerRules.serverID(base)
            app.yorinServer.debugSeed(YorinServerRecord(
                serverID: serverID, remoteID: "6f1c2d3e-0000-4000-8000-00000000a002", name: "Studio Mac", url: base,
                addedAt: 0, version: "1.0.0", state: "connected", engines: ["cloudstream"], cloudStreamExtensions: 3,
                engineText: ["cloudstream": "3 extensions"], addons: [:], suwayomiServerID: nil
            ))
            func ext(_ name: String, _ lang: String, installed: Bool, use: Bool? = nil) -> YorinServerExtension {
                YorinServerExtension(
                    internalName: name, name: name, version: "3", installedVersion: installed ? "3" : nil, error: nil,
                    language: lang, types: ["Movie"], useForOtherTitles: use
                )
            }
            let url = "https://example.org/streams/repo.json"
            app.yorinServer.debugSetRepos(serverID, [YorinServerRepo(url: url, name: "Example repository", extensions: [
                ext("Northwind Films", "en", installed: true, use: true),
                ext("Harbor Series", "en", installed: true, use: true),
                ext("Lantern Anime", "en", installed: true, use: false),
                ext("Quiet Cinema", "en", installed: false), ext("Paper Reels", "en", installed: false),
            ])])
            try? await Task.sleep(for: .milliseconds(800))
            MediaTabSwitch.request(.browse)
            try? await Task.sleep(for: .milliseconds(400))
            MediaTabSwitch.shared.requestedRoute = .cloudStreamRepo(serverID: serverID, url: url)
        }

        private static func seed(_ app: AppModel, scene: String) async throws {
            let database = app.database
            var ids: [String: Int64] = [:]
            let existing = try await database.library()
            if existing.isEmpty {
                let category = try await database.createCategory(named: "Reading")
                for (index, title) in (reading + added.map(\.0)).enumerated() {
                    let cover = try LibraryTrackingDebugSeed.coverFile(
                        title, hue: CGFloat((index * 5 + 2) % 12) / 12, name: "features-\(index)"
                    )
                    let manga = try await database.networkToLocalManga(
                        SManga(
                            url: "features-seed/\(index)",
                            title: title,
                            thumbnailURL: cover.absoluteString,
                            initialized: true
                        ),
                        source: sourceID
                    )
                    guard let id = manga.id else { continue }
                    ids[title] = id
                    if index < reading.count, index % 2 == 0 {
                        // Unread chapters for the count badge.
                        _ = try await database.syncChapters(
                            (1 ... (index + 2)).map { SChapter(
                                url: "features-seed/\(index)/\($0)",
                                name: "Chapter \($0)"
                            ) },
                            manga: manga
                        )
                    }
                    try await database.setFavorite(mangaID: id, true)
                    if let categoryID = category.id {
                        try await database.setCategories(mangaIDs: [id], categoryIDs: [categoryID])
                    }
                    let age = added.first { $0.0 == title }?.1 ?? 40 + index
                    let at = Millis.now - Millis(age) * 86_400_000 - Millis(index) * 1000
                    try await database.writer.write { db in
                        try db.execute(sql: "UPDATE mangas SET date_added = ? WHERE _id = ?", arguments: [at, id])
                    }
                }
                try await database.setPinned(
                    .manga,
                    ids: ids["Starfall Academy"].map { [$0] } ?? [],
                    pinned: true,
                    at: .now - 2000
                )
                try await database.setPinned(
                    .manga,
                    ids: ids["Velvet Tide"].map { [$0] } ?? [],
                    pinned: true,
                    at: .now - 5000
                )
            } else {
                for item in existing {
                    ids[item.manga.title] = item.id
                }
            }
            // The cover files live in Caches: point every row at this run's files.
            for title in reading + added.map(\.0) {
                guard let id = ids[title], let url = coverURL(title) else { continue }
                try await database.writer.write { db in
                    try db.execute(sql: "UPDATE mangas SET thumbnail_url = ? WHERE _id = ?", arguments: [url, id])
                }
            }
            let source = [
                "Starfall Academy": "Kumo Reader", "Velvet Tide": "Lantern Library", "Ashen Crown": "Kumo Reader",
                "The Quiet Forge": "North Shelf", "Paper Lanterns": "Lantern Library", "Iron Bloom": "North Shelf",
            ]
            let reasons: [(String, UpdateFailureReason)] = [
                ("Ashen Crown", .sourceNoResponse), ("The Quiet Forge", .notFound), (
                    "Starfall Academy",
                    .sourceNoResponse
                ),
                ("Paper Lanterns", .network), ("Iron Bloom", .network), ("Velvet Tide", .sourceMissing),
            ]
            let failures = reasons.compactMap { title, reason in
                ids[title].map {
                    UpdateFailure(
                        kind: .manga, titleID: $0, title: title,
                        coverURL: existing.first { $0.manga.title == title }?.manga.coverURL ?? coverURL(title),
                        sourceID: sourceID, sourceName: source[title] ?? "Kumo Reader", reason: reason
                    )
                }
            }
            let finished = Millis.now - 10 * 60000
            switch scene {
            case "errors-empty": app.updateErrors.finished([.manga, .novel, .media], failures: [], at: finished)
            case "library": app.updateErrors.finished([.manga, .novel, .media], failures: [], at: finished)
            default: app.updateErrors.finished([.manga, .novel, .media], failures: failures, at: finished)
            }
        }

        private static func coverURL(_ title: String) -> String? {
            guard let index = (reading + added.map(\.0)).firstIndex(of: title) else { return nil }
            return (try? LibraryTrackingDebugSeed.coverFile(
                title, hue: CGFloat((index * 5 + 2) % 12) / 12, name: "features-\(index)"
            ))?.absoluteString
        }
    }
#endif
