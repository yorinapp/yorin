import Foundation
import Testing
@testable import MediaCore

/// `discover/see-all-cases.json`: the See all page's rules, the same cases every app runs.
struct SeeAllTests {
    private static var cases: [String: Any] {
        (try? Fixtures.json("discover/see-all-cases.json")) ?? [:]
    }

    private func items(_ key: String) -> [[String: Any]] {
        JSONValue.array(Self.cases[key]).compactMap(JSONValue.object)
    }

    private func object(_ item: [String: Any], _ key: String) -> [String: Any] {
        JSONValue.object(item[key]) ?? [:]
    }

    @Test func genresMatch() {
        let expected = items("genres")
        #expect(expected.count == SeeAll.genres.count)
        for (item, genre) in zip(expected, SeeAll.genres) {
            #expect(genre.id == JSONValue.string(item["id"]))
            #expect(genre.label == JSONValue.string(item["label"]))
            #expect(genre.trakt == JSONValue.string(item["trakt"]))
            #expect(genre.tmdbMovie == JSONValue.int(item["tmdbMovie"]), "\(genre.id)")
            #expect(genre.tmdbTv == JSONValue.int(item["tmdbTv"]), "\(genre.id)")
            #expect(genre.cinemeta == JSONValue.string(item["cinemeta"]), "\(genre.id)")
        }
        #expect(!SeeAll.genres(for: .cinemeta).contains { $0.id == "music" })
    }

    @Test func yearMenuMatches() {
        #expect(!items("yearMenu").isEmpty)
        for item in items("yearMenu") {
            let out = object(item, "out")
            let menu = SeeAll.yearMenu(currentYear: JSONValue.int(item["currentYear"]) ?? 0)
            #expect(menu.decades == JSONValue.array(out["decades"]).compactMap(JSONValue.int))
            #expect(menu.years.first == JSONValue.int(out["firstYear"]))
            #expect(menu.years.last == JSONValue.int(out["lastYear"]))
            #expect(menu.years == menu.years.sorted(by: >))
        }
    }

    @Test func capabilitiesMatch() {
        #expect(!items("capabilities").isEmpty)
        for item in items("capabilities") {
            let row = object(item, "row")
            let out = object(item, "out")
            let expected = SeeAll.Capabilities(
                sorts: JSONValue.array(out["sorts"]).compactMap(JSONValue.string),
                kinds: JSONValue.array(out["kinds"]).compactMap(JSONValue.string),
                year: JSONValue.bool(out["year"]),
                decade: JSONValue.bool(out["decade"]),
                genre: JSONValue.string(out["genre"]).flatMap(SeeAll.GenreField.init(rawValue:)),
                exclusive: JSONValue.bool(out["exclusive"]),
                pageSize: JSONValue.int(out["pageSize"]) ?? -1
            )
            let got = SeeAll.capabilities(
                source: JSONValue.string(row["source"]) ?? "",
                list: JSONValue.string(row["list"])
            )
            #expect(got == expected, "\(JSONValue.string(item["name"]) ?? "")")
        }
    }

    @Test func requestsMatch() {
        #expect(!items("requests").isEmpty)
        for item in items("requests") {
            let input = object(item, "in")
            let sort = JSONValue.string(input["sort"]) ?? ""
            let kind = JSONValue.string(input["kind"]) ?? ""
            let year = JSONValue.int(input["year"])
            let genre = JSONValue.string(input["genre"])
            let page = JSONValue.int(input["page"]) ?? 1
            let got: String? = switch JSONValue.string(input["source"]) {
            case "trakt":
                SeeAll.traktURL(
                    sort: sort, kind: kind, year: year, decade: JSONValue.int(input["decade"]), genre: genre,
                    page: page
                )
            case "tmdb":
                SeeAll.tmdbUpcomingURL(today: JSONValue.string(input["today"]) ?? "", genre: genre, page: page)
            case "cinemeta":
                SeeAll.cinemetaURL(
                    sort: sort, kind: kind, year: year, genre: genre, loaded: JSONValue.int(input["loaded"]) ?? 0
                )
            default:
                "unknown source"
            }
            #expect(got == JSONValue.string(item["out"]), "\(JSONValue.string(item["name"]) ?? "")")
        }
    }

    @Test func aniListDecadesMatch() {
        #expect(!items("anilistDecade").isEmpty)
        for item in items("anilistDecade") {
            let range = SeeAll.aniListDecadeRange(JSONValue.int(object(item, "in")["decade"]) ?? 0)
            #expect(range.greater == JSONValue.int(object(item, "out")["startDate_greater"]))
            #expect(range.lesser == JSONValue.int(object(item, "out")["startDate_lesser"]))
        }
    }

    @Test func pagingStops() {
        #expect(!items("paging").isEmpty)
        for item in items("paging") {
            let input = object(item, "in")
            let more = SeeAll.hasMore(
                pageSize: JSONValue.int(input["pageSize"]) ?? 0,
                got: JSONValue.int(input["got"]) ?? 0,
                page: JSONValue.int(input["page"]) ?? 0,
                totalPages: JSONValue.int(input["totalPages"])
            )
            #expect(more == JSONValue.bool(object(item, "out")["more"]), "\(JSONValue.string(item["name"]) ?? "")")
        }
    }

    @Test func dropsRepeatedItems() {
        #expect(SeeAll.fresh([2, 3, 3, 4], after: [1, 2], id: \.self) == [3, 4])
    }
}
