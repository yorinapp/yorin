import Foundation
import Testing
@testable import SourceRuntime

/// The part of Tsundoku (`contracts/fixtures/sources/tsundoku`) this app owns: reading the host's `novel` flag and the
/// `pageText` call. The host (the shared Kotlin extension host, outside this repository) decides which sources are novel
/// ones; the routing rule is the fixture's `loaderCases`.
struct TsundokuNovelTests {
    @Test func theHostsNovelFlagIsRead() throws {
        let json = """
        [{"id":"4718291300457123401","name":"Example Novels","lang":"en","supportsLatest":true,"novel":true},
         {"id":"4718291300457123402","name":"Example Comics","lang":"en","supportsLatest":true},
         {"id":"4718291300457123403","name":"Example Plain","lang":"en","supportsLatest":false,"novel":false}]
        """
        let sources = try JSONDecoder().decode([LocalSourceInfo].self, from: Data(json.utf8))
        #expect(sources.map(\.isNovel) == [true, false, false])
    }

    @Test func pageTextRequestAndAnswer() throws {
        let request = try LocalPageText.request(source: "4718291300457123401", index: 2, url: "/c/2")
        let object = try #require(try JSONSerialization.jsonObject(with: request) as? [String: Any])
        #expect(object["source"] as? String == "4718291300457123401")
        let page = try #require(object["page"] as? [String: Any])
        #expect(page["index"] as? Int == 2)
        #expect(page["url"] as? String == "/c/2")
        #expect(page["imageUrl"] == nil)
        #expect(try LocalPageText.text(from: Data(#"{"text":"One.\n\nTwo."}"#.utf8)) == "One.\n\nTwo.")
        #expect(throws: LocalExtensionError.self) { try LocalPageText.text(from: Data("{}".utf8)) }
    }
}

/// The hosted formats (docs/sources-everywhere.md, step 4): requests, repository entries, the stored repositories.
struct HostedSourcesTests {
    @Test func repoEntriesDecodeAndTellJVMFromScriptEntries() throws {
        let json = """
        {"name":"example","url":"https://repo.example/index.min.json","entries":[
         {"id":"org.example.one","pkg":"org.example.one","name":"One","lang":"en","version":"3","apkUrl":"https://repo.example/apk/one.apk","installed":false},
         {"id":"org.example.two","pkg":"org.example.two","name":"Two","lang":"all","version":2,"jarUrl":"https://repo.example/jar/two.jar","installed":true,"installedVersion":"2"},
         {"id":"org.example.js","pkg":"org.example.js","name":"Three","installed":false}]}
        """
        let repo = try JSONDecoder().decode(HostedRepo.self, from: Data(json.utf8))
        #expect(repo.entries.map(\.hasBinary) == [true, true, false])
        #expect(repo.entries[1].version == "2")
        #expect(repo.entries[1].installedVersion == "2")
    }

    @Test func installRequestsFollowTheHostApi() {
        let kotatsu = HostedCalls.kotatsuInstall(url: "https://parsers.example/p.jar", name: "Example")
        #expect(kotatsu["format"] as? String == "kotatsu")
        #expect(kotatsu["url"] as? String == "https://parsers.example/p.jar")
        let shosetsu = HostedCalls.shosetsuInstall(repoURL: "https://repo.example", id: "12")
        #expect(shosetsu["repoUrl"] as? String == "https://repo.example")
        #expect(shosetsu["id"] as? String == "12")
        let entry = HostedRepoEntry.sample(jar: "https://repo.example/a.jar", apk: "https://repo.example/a.apk")
        let ireader = HostedCalls.ireaderInstall(entry)
        #expect(ireader["jarUrl"] as? String == "https://repo.example/a.jar")
        #expect(ireader["apkUrl"] == nil)
    }

    @Test func storedRepositoriesKeepKotatsuAndShosetsuOnly() throws {
        let suite = try #require(UserDefaults(suiteName: "hosted-store-\(UUID().uuidString)"))
        let store = HostedRepositoryStore(defaults: suite)
        store.add(url: "https://parsers.example/p.jar", name: "", kind: "kotatsu")
        store.add(url: "https://parsers.example/p.jar", name: "Example", kind: "kotatsu")
        store.add(url: "https://repo.example/index.json", name: "Repo", kind: "shosetsu")
        store.add(url: "https://repo.example/other", name: "Nope", kind: "ireader")
        #expect(store.items.map(\.kind) == ["kotatsu", "shosetsu"])
        #expect(store.items[0].name == "Example")
        store.remove(url: "https://parsers.example/p.jar")
        #expect(store.items.count == 1)
    }
}

private extension HostedRepoEntry {
    static func sample(jar: String?, apk: String?) -> HostedRepoEntry {
        var object: [String: Any] = ["pkg": "org.example.a"]
        if let jar { object["jarUrl"] = jar }
        if let apk { object["apkUrl"] = apk }
        // swiftlint:disable:next force_try
        return try! JSONDecoder().decode(HostedRepoEntry.self, from: JSONSerialization.data(withJSONObject: object))
    }
}
