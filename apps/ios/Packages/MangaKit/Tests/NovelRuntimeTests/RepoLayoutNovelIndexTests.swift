import Foundation
import NovelRuntime
import Testing

/// `contracts/fixtures/backup/repo_layout_cases.json`, `novelIndex`: a repo restored from an older backup's field 6
/// becomes kind `ireader` when its index is an IReader index.
struct RepoLayoutNovelIndexTests {
    @Test func novelIndexCasesMatch() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 7 {
            url.deleteLastPathComponent()
        }
        let file = url.appendingPathComponent("contracts/fixtures/backup/repo_layout_cases.json")
        let root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let cases = try #require(root["novelIndex"] as? [[String: Any]])
        #expect(cases.count >= 2)
        for entry in cases {
            let body = entry["body"] as? String ?? ""
            let ireader = NovelSourceManager.isIReaderIndex(url: "https://example.org/index.json", body: body)
            #expect(ireader == (entry["expect"] as? String == "ireader"), "\(entry["name"] ?? "")")
        }
    }
}
