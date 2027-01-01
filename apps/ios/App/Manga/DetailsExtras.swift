import MangaData
import SwiftUI

/// Switches for the optional rows on a series page.
enum DetailsExtras {
    static let moreLikeThisKey = "details.showMoreLikeThis"
    /// Whether Suggestions is expanded; one choice for every series (the old "More like this" key, kept).
    static let moreLikeThisExpandedKey = "details.moreLikeThisExpanded"
    static let personalKey = "details.showPersonalRows"
}

// MARK: Extras

extension MangaDetailsView {
    private func sourceName(_ id: Int64) -> String {
        #if DEBUG
            if id == SuggestionsDebugSeed.sourceID {
                return SuggestionsDebugSeed.sourceName
            }
        #endif
        return app.catalog(id: id)?.name ?? "this source"
    }

    /// Suggestions (From <source> and Recommended), under the series header and above the chapters. Can be turned off
    /// in Settings › Library.
    @ViewBuilder
    func suggestionsSection(_ manga: MangaRecord) -> some View {
        if let context = suggestionsContext(manga) {
            SuggestionsSection(context: context)
        }
    }

    /// What Suggestions needs to know of the series; the ⋯ menu's two pages take it too.
    func suggestionsContext(_ manga: MangaRecord) -> SuggestionsContext? {
        manga.id.map { id in
            SuggestionsContext(
                mode: .manga,
                title: manga.title,
                sourceID: manga.source,
                sourceName: sourceName(manga.source),
                url: manga.url,
                libraryID: id,
                searchesSource: manga.source != LocalSource.sourceID
            )
        }
    }

    /// Your score and notes, under the chapters so the top stays the series and its chapters.
    /// Can be turned off in Settings › Library.
    @ViewBuilder
    func extrasSection(_ manga: MangaRecord) -> some View {
        if showPersonalRows {
            Section {
                PersonalDetailsRows(manga: manga, chapters: model.chapters)
            }
        }
    }
}
