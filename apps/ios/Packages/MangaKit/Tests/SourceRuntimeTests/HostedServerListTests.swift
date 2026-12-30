import Foundation
import Testing
@testable import SourceRuntime

@Suite("Hosted server list")
struct HostedServerListTests {
    private func ext(_ pkg: String, format: String?, family: String? = nil) -> LocalInstalledExtension {
        LocalInstalledExtension(
            pkgName: pkg, name: pkg, versionName: "1", versionCode: 1, libVersion: 1.4, lang: "en",
            sources: [], family: family, format: format
        )
    }

    @Test func listsOnlyHostedExtensions() {
        let list = [ext("a", format: "kotatsu"), ext("b", format: nil), ext("c", format: "shosetsu", family: "anime")]
        #expect(HostedServerList.hosted(list).map(\.pkgName) == ["a"])
    }

    @Test func updateWhenRepositoryVersionDiffers() throws {
        let json = #"[{"pkg":"shosetsu:x","name":"X","version":"2","installed":true,"installedVersion":"1"},{"pkg":"b","name":"B","version":"1","installed":true,"installedVersion":"1"}]"#
        let entries = try JSONDecoder().decode([HostedRepoEntry].self, from: Data(json.utf8))
        let installed = [ext("shosetsu:x", format: "shosetsu"), ext("b", format: "ireader")]
        #expect(HostedServerList.updates(installed: installed, entries: entries) == ["shosetsu:x"])
    }

    @Test func errorAnswerKeepsHttpPart() throws {
        let body = #"{"error":{"code":"http","message":"HTTP 403","http":{"status":403,"headers":{"server":"x"},"body":"b","cloudflare":true}}}"#
        #expect {
            _ = try LocalExtensionAnswer.result(Data(body.utf8))
        } throws: { error in
            let e = error as? LocalExtensionError
            return e?.http?.cloudflare == true && e?.httpStatus == 403 && e?.http?.status == 403
        }
    }
}
