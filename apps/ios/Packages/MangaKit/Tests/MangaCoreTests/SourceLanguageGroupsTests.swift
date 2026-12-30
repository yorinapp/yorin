import Foundation
import MangaCore
import Testing

/// contracts/fixtures/sources/language-groups.json.
struct SourceLanguageGroupsTests {
    private struct Source: Decodable {
        let id: String
        let name: String
        let lang: String
        let repository: String
        let package: String?

        var model: SourceLanguageGroups.Source {
            .init(id: id, name: name, lang: lang, repository: repository, package: package)
        }
    }

    private struct Grouping: Decodable {
        struct Expected: Decodable {
            let id: String
            let name: String
            let ids: [String]
        }

        let name: String
        let sources: [Source]
        let expect: [Expected]
    }

    private struct Choice: Decodable {
        struct Expected: Decodable {
            struct Detail: Decodable {
                let language: String?
                let languages: Int?
            }

            let visible: [String]
            let opens: String?
            let rowDetail: Detail?
            let hidden: Int
        }

        let name: String
        let sources: [Source]
        let languages: [String]
        let showEvery: Bool
        let lastUsed: String?
        let expect: Expected
    }

    private struct Fixture: Decodable {
        let languageNames: [String: [String]]
        let strip: [[String]]
        let group: [Grouping]
        let choose: [Choice]
    }

    private static func fixture() throws -> Fixture {
        var root = URL(fileURLWithPath: #filePath)
        // .../apps/ios/Packages/MangaKit/Tests/MangaCoreTests/<file>
        for _ in 0 ..< 7 {
            root.deleteLastPathComponent()
        }
        let url = root.appendingPathComponent("contracts/fixtures/sources/language-groups.json")
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }

    @Test
    func languageNamesMatchTheFixture() throws {
        #expect(try SourceLanguageGroups.languageNames == Self.fixture().languageNames)
    }

    @Test
    func strippedNames() throws {
        for item in try Self.fixture().strip {
            #expect(SourceLanguageGroups.strippedName(item[0], lang: item[1]) == item[2], "\(item[0]) \(item[1])")
        }
    }

    @Test
    func grouping() throws {
        for item in try Self.fixture().group {
            let groups = SourceLanguageGroups.group(item.sources.map(\.model))
            #expect(groups.map(\.id) == item.expect.map(\.id), "\(item.name)")
            #expect(groups.map(\.name) == item.expect.map(\.name), "\(item.name)")
            #expect(groups.map { $0.sources.map(\.id) } == item.expect.map(\.ids), "\(item.name)")
        }
    }

    @Test
    func choosing() throws {
        for item in try Self.fixture().choose {
            let group = SourceLanguageGroups.Group(id: "g", name: "g", sources: item.sources.map(\.model))
            let visible = SourceLanguageGroups.visible(group, languages: item.languages, showEvery: item.showEvery)
            let codes = visible.map { SourceLanguageGroups.code($0.lang) }
            #expect(codes == item.expect.visible, "\(item.name)")
            let opens = SourceLanguageGroups.opens(visible, lastUsed: item.lastUsed)
            #expect(opens.map { SourceLanguageGroups.code($0.lang) } == item.expect.opens, "\(item.name)")
            #expect(codes.count == 1 ? codes.first == item.expect.rowDetail?.language : true, "\(item.name)")
            #expect(codes.count > 1 ? codes.count == item.expect.rowDetail?.languages : true, "\(item.name)")
            #expect(item.sources.count - visible.count == item.expect.hidden, "\(item.name)")
        }
    }
}
