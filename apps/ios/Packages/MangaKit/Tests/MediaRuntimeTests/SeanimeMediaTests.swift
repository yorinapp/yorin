import Foundation
import MediaCore
import Testing
@testable import MediaRuntime

struct SeanimeMediaTests {
    @Test func mediaCarriesTheEntry() {
        let identity = AnimeMatch.Identity(
            anilistID: 4242, malID: 77, romaji: "Example Show", year: 2023, format: "TV", episodes: 12
        )
        let media = identity.seanimeMedia(status: "FINISHED")
        #expect(media["id"]?.int == 4242)
        #expect(media["idMal"]?.int == 77)
        #expect(media["episodeCount"]?.int == 12)
        #expect(media["romajiTitle"]?.string == "Example Show")
        #expect(media["englishTitle"] == .null)
        #expect(media["status"]?.string == "FINISHED")
        #expect(media["startDate"]?["year"]?.int == 2023)
        #expect(MediaCallOptions(media: media).json["media"] == media)
        #expect(MediaCallOptions.none.json["media"] == nil)
    }

    @Test func aTypedSearchTakesTheEntryTheWordsNameElseTheFirst() {
        let found = [
            AnimeMatch.Identity(anilistID: 1, romaji: "Example Show Specials"),
            AnimeMatch.Identity(anilistID: 2, romaji: "Example Show"),
        ]
        #expect(AnimeMatch.Identity.searched("example show", among: found) == 1)
        #expect(AnimeMatch.Identity.searched("exam", among: found) == 0)
        #expect(AnimeMatch.Identity.searched("exam", among: []) == nil)
        #expect(found[1].isNamed(" EXAMPLE SHOW "))
        #expect(!found[1].isNamed("example"))
    }

    @Test func onlyALinkHasAPageWhenIdsAreTheProvidersOwn() {
        func page(_ item: String, _ base: String?, opaque: Bool) -> String? {
            MediaPageURL.url(item: item, baseURL: base, opaqueIDs: opaque)?.absoluteString
        }
        let site = "https://site.example.test/"
        #expect(page("ex-show", site, opaque: true) == nil)
        #expect(page("ani:4242", site, opaque: true) == nil)
        #expect(page("https://other.example.test/a", site, opaque: true) == "https://other.example.test/a")
        #expect(page("ex-show", site, opaque: false) == "https://site.example.test/ex-show")
        #expect(page("/a/b", site, opaque: false) == "https://site.example.test/a/b")
        #expect(page("ani:4242", nil, opaque: false) == nil)
        #expect(page("ex-show", "", opaque: false) == nil)
    }

    /// A Seanime source asks for the entry only when a search brings none.
    @Test func theHostLooksUpTheEntryOfATypedSearch() async throws {
        let script = """
        globalThis.__mediaExtension = {
          mediaApi: 1,
          getInfo: function () { return { name: "Demo", lang: "en", baseUrl: "", type: "anime", version: "1" }; },
          search: function (q, p, o) {
            var id = o && o.media ? String(o.media.id) : "none";
            return Promise.resolve([{ id: id, url: id, title: q }]);
          },
          getDetail: function () { return Promise.resolve({}); },
          getEpisodes: function () { return Promise.resolve([]); },
          getVideoSources: function () { return Promise.resolve([]); },
        };
        """
        let host = try MediaSourceHost(
            script: script, scriptID: "demo", opaqueIDs: true,
            searchMedia: { _ in .object(["id": .number(7)]) }
        )
        #expect(try await host.search(query: "a").map(\.url) == ["7"])
        let known = MediaCallOptions(media: .object(["id": .number(9)]))
        #expect(try await host.search(query: "a", options: known).map(\.url) == ["9"])
        #expect(try await host.search(query: "a", page: 2).map(\.url) == ["none"])
        let plain = try MediaSourceHost(script: script, scriptID: "demo")
        #expect(try await plain.search(query: "a").map(\.url) == ["none"])
    }
}
