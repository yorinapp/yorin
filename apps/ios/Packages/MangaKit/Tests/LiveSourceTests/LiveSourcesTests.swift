import AixRuntime
import ExtensionRuntime
import Foundation
import MangaCore
import MangaData
import MediaRuntime
import NovelRuntime
import SourceRuntime
import Testing

/// Installs and reads one source of each repository in the list `YORIN_LIVE_SOURCES` names (a TSV of format and repo
/// link, `#` comments). Skipped without it: it needs the network, and no real repository belongs in the code.
/// `YORIN_LIVE_FILTER` keeps the rows containing one of its comma separated parts.
///
/// Prints one `LIVE` line per repository (format, host, OK or the failing step, detail) and a `TRY` line per source.
@Suite(.serialized)
struct LiveSourcesTests {
    static let list = ProcessInfo.processInfo.environment["YORIN_LIVE_SOURCES"] ?? ""

    @Test(.enabled(if: !list.isEmpty), .timeLimit(.minutes(240)))
    func everyRepositoryInstallsAndReads() async throws {
        let filter = (ProcessInfo.processInfo.environment["YORIN_LIVE_FILTER"] ?? "")
            .split(separator: ",").map(String.init)
        let rows = try String(contentsOfFile: Self.list, encoding: .utf8).split(whereSeparator: \.isNewline)
            .filter { !$0.hasPrefix("#") }
            .map { $0.split(separator: "\t").map(String.init) }
            .filter { $0.count >= 2 }
            .filter { row in filter.isEmpty || filter.contains { "\(row[0])\t\(row[1])".contains($0) } }
        for row in rows {
            let format = row[0], link = row[1]
            let host = hostLabel(link)
            do {
                let detail = try await LiveRun(format: format).run(link)
                emit("LIVE", format, host, "OK", detail, link)
            } catch let failure as StepFailure {
                emit("LIVE", format, host, "\(failure.step):\(failure.verdict)", failure.message, link)
            } catch {
                emit("LIVE", format, host, "unknown:error", "\(error)", link)
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private func hostLabel(_ link: String) -> String {
        let components = URLComponents(string: link)
        if let repo = components?.queryItems?.first(where: { ["url", "list"].contains($0.name) })?.value,
           let host = URL(string: repo)?.host() {
            return host
        }
        return components?.host ?? link
    }
}

func emit(_ parts: String...) {
    print(parts.map { $0.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ") }
        .joined(separator: "\t"))
    fflush(stdout)
}
