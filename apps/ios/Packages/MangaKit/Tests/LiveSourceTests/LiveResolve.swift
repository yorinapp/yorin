import Foundation
import MangaCore

/// What a pasted link leads to, in the order of `SourcesAddSheet.detect()` (app target): the same MangaKit calls.
enum LiveTarget {
    /// A format the Add sheet opens with its own step (`openFormat`): shim formats and Hayase.
    case format(String, address: URL, body: String)
    /// The usual flow (`open(_:)`): Aidoku, novel, Yorin JS and the rest.
    case kind(SourceLinkKind, address: URL?)
    case message(String)
}

enum LiveResolve {
    private static let ownStep: Set<String> = ["paperback", "mana", "suwatte", "seanime", "ireader", "hayase"]

    static func resolve(_ link: String) async -> LiveTarget {
        var text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        if let scheme = URL(string: text)?.scheme?.lowercased(), scheme != "http", scheme != "https" {
            let found = SourceFormats.detectFormat(text)
            if ["tachiyomi", "mihon"].contains(scheme) {
                if let repo = URLComponents(string: text)?.queryItems?.first(where: { $0.name == "url" })?.value,
                   !repo.isEmpty {
                    text = repo
                }
            } else if !found.viaDetectLink, let format = found.format {
                guard let repo = found.repoURL, URL(string: repo) != nil else {
                    return .message("no repository in the deep link (\(format))")
                }
                text = repo
            }
        }
        var address = LiveNet.normalize(text)
        if let blob = address.flatMap(RepositorySiblings.rawURL(forGitHubBlob:)) {
            address = blob
        }
        guard let start = address else { return .message("not a web address") }
        var body = await LiveNet.fetchText(start)
        if let notice = SourceNotices.notice(forBody: body) {
            return .message(notice)
        }
        let found = SourceFormats.detectFormat(start.absoluteString, fetched: body)
        if !found.viaDetectLink, let format = found.format, ownStep.contains(format), let body {
            return .format(format, address: start, body: body)
        }
        if found.format == nil {
            let hit = await RepoPageResolver.resolve(start.absoluteString, pageBody: body) { link in
                guard let url = URL(string: link) else { return nil }
                return await LiveNet.fetchText(url)
            }
            switch hit {
            case let .notice(message)?:
                return .message(message)
            case let .index(format, url, indexBody)?:
                if let index = URL(string: url) {
                    if ownStep.contains(format), !indexBody.isEmpty {
                        return .format(format, address: index, body: indexBody)
                    }
                    address = index
                    body = indexBody.isEmpty ? nil : indexBody
                }
            case nil:
                break
            }
        }
        let kind = SourceLinks.detectLink(address?.absoluteString ?? text, fetched: body)
        if kind == .unknown, let address {
            for candidate in RepositorySiblings.candidates(forGitHubPage: address) {
                for url in candidate.urls {
                    if let text = await LiveNet.fetchText(url), let first = text.first(where: { !$0.isWhitespace }),
                       first == "[" || first == "{" {
                        return .kind(candidate.kind, address: url)
                    }
                }
            }
        }
        return .kind(kind, address: address)
    }
}
