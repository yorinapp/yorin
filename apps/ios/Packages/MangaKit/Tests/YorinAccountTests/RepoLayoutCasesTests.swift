import Foundation
import MangaData
import Testing
import YorinAccount

/// `contracts/fixtures/backup/repo_layout_cases.json`, `lift`: the older layouts of a backup's repos still read.
struct RepoLayoutCasesTests {
    private static func rows(_ value: Any?) -> [[String: String]] {
        (value as? [[String: Any]] ?? []).map { $0.compactMapValues { $0 as? String } }
    }

    static func cases() throws -> [String: Any] {
        let url = SyncFixtures.root.deletingLastPathComponent().appendingPathComponent("backup/repo_layout_cases.json")
        return try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    @Test func liftCasesMatch() throws {
        let cases = try #require(Self.cases()["lift"] as? [[String: Any]])
        #expect(cases.count >= 3)
        for entry in cases {
            let name = entry["name"] as? String ?? ""
            let extras = entry["extras"] as? [String: Any] ?? [:]
            let expect = entry["expect"] as? [String: Any] ?? [:]
            let manga = { (value: Any?) in
                Self.rows(value).map {
                    BackupMangaSourceRepo(url: $0["url"] ?? "", name: $0["name"] ?? "", kind: $0["kind"] ?? "")
                }
            }
            let media = Self.rows(extras["mediaSourceRepos"]).map {
                BackupMediaSourceRepo(url: $0["url"] ?? "", name: $0["name"] ?? "", kind: $0["kind"] ?? "")
            }
            let lifted = BackupMangaSourceRepo.lift(mangaRepos: manga(extras["mangaRepos"]), mediaSourceRepos: media)
            #expect(lifted.mangaRepos == manga(expect["mangaRepos"]), "\(name)")
            #expect(
                lifted.mediaSourceRepos.map { [$0.url, $0.kind] }
                    == Self.rows(expect["mediaSourceRepos"]).map { [$0["url"] ?? "", $0["kind"] ?? ""] },
                "\(name)"
            )
        }
    }
}
