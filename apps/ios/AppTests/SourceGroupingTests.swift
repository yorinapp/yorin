import Testing
@testable import Tachiyomi

struct SourceGroupingTests {
    private func rows(
        _ sources: [SourceItem], origins: [Int64: SourceOrigin] = [:], languages: [String],
        showEvery: Bool = false, remembered: (String) -> String? = { _ in nil }
    ) -> [SourceGroupRow] {
        SourceGroupRow.make(
            sources: sources, origins: origins, languages: languages, showEvery: showEvery, remembered: remembered
        )
    }

    @Test func oneRowPerSourceWhateverItsLanguages() {
        let sources = [
            SourceItem(id: 1, name: "Moonlit Scans", lang: "en", supportsLatest: true),
            SourceItem(id: 2, name: "Moonlit Scans", lang: "ja", supportsLatest: true),
            SourceItem(id: 3, name: "Moonlit Scans", lang: "es", supportsLatest: true),
        ]
        let origin = SourceOrigin(repository: "", package: "pkg.moonlit")
        let origins: [Int64: SourceOrigin] = [1: origin, 2: origin, 3: origin]
        let found = rows(sources, origins: origins, languages: ["ja", "en"])
        #expect(found.map(\.members.count) == [2])
        #expect(found[0].open.id == 2)
        #expect(found[0].otherLanguages == 1)
        #expect(found[0].keys == ["2", "1"])
        #expect(found[0].isPinned(["1"]))
        #expect(rows(sources, origins: origins, languages: ["ja", "en"]) { _ in "en" }[0].open.id == 1)
        #expect(rows(sources, origins: origins, languages: ["fr"]).isEmpty)
        #expect(rows(sources, origins: origins, languages: ["en"], showEvery: true)[0].members.count == 3)
    }

    /// Suwayomi sources are listed under their server, before the installed ones, and are searched, in your languages.
    @Test func suwayomiSourcesGroupUnderTheirServer() {
        let mac = SourceServer(id: 7, name: "Mac")
        let sources = [
            SourceItem(id: 1, name: "Weeb Central", lang: "en", supportsLatest: true, runtime: "JS"),
            SourceItem(id: 2, name: "Rawkuma", lang: "ja", supportsLatest: true, runtime: "Suwayomi", server: mac),
            SourceItem(id: 3, name: "Asura", lang: "en", supportsLatest: true, runtime: "Suwayomi", server: mac),
            SourceItem(id: 4, name: "Lector", lang: "es", supportsLatest: true, runtime: "JS"),
        ]
        let sections = SourceSections.make(
            rows: rows(sources, languages: ["en", "ja"]), pinned: ["3"], lastUsed: 0
        )
        #expect(sections.map(\.title) == ["Pinned", "Mac · Suwayomi", "Installed · 1"])
        #expect(sections[0].rows.map(\.open.id) == [3])
        #expect(sections[1].rows.map(\.open.id) == [2])
        let searched = GlobalSearchModel.searchableSources(
            sources, pinned: [], hidden: [], languages: ["en"], onlyPinned: false
        )
        #expect(searched.map(\.id) == [3, 1])
        #expect(SourceSections.servers(sources).map(\.server) == [mac])
    }
}
