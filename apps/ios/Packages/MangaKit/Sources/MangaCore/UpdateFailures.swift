import Foundation

// Library update errors: the failures of the last update run, kept so the "Update errors" screen can list them
// (title, cover, source, reason) and retry or migrate them. Pure rules and a small JSON file; the screens and the
// updaters are in the app.

/// Why a title could not be updated, as the screen groups and words it.
public enum UpdateFailureReason: String, Codable, CaseIterable, Sendable {
    /// The source answered too late or with a server error.
    case sourceNoResponse
    /// The device had no usable connection.
    case network
    /// The source no longer has the title (HTTP 404/410, "not found").
    case notFound
    /// The extension or source that carried the title is not installed.
    case sourceMissing
    /// Anything else; the message says what.
    case other

    /// "Migrate" instead of "Retry": retrying a title the source no longer has cannot work.
    public var offersMigrate: Bool {
        self == .notFound
    }

    /// Reads the cause out of an update error: URL errors by code, HTTP statuses and phrases by the message the
    /// source runtimes raise ("HTTP 404 from host").
    public static func classify(_ error: Error) -> Self {
        if let url = error as? URLError {
            return classify(urlCode: url.code)
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            return classify(urlCode: URLError.Code(rawValue: nsError.code))
        }
        return classify(message: error.localizedDescription)
    }

    static func classify(urlCode code: URLError.Code) -> Self {
        switch code {
        case .timedOut: .sourceNoResponse
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
             .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed, .secureConnectionFailed: .network
        case .fileDoesNotExist, .resourceUnavailable: .notFound
        default: .other
        }
    }

    public static func classify(message: String) -> Self {
        let text = message.lowercased()
        if let status = httpStatus(in: text) {
            switch status {
            case 404, 410: return .notFound
            case 408, 429, 500 ... 599: return .sourceNoResponse
            default: return .other
            }
        }
        if text.contains("timed out") || text.contains("did not respond") || text.contains("no response") {
            return .sourceNoResponse
        }
        if text.contains("offline") || text.contains("internet connection") || text.contains("network connection") {
            return .network
        }
        if text.contains("not installed") || text.contains("isn't installed") || text.contains("extension not found") {
            return .sourceMissing
        }
        if text.contains("not found") || text.contains("no longer available") || text.contains("does not exist") {
            return .notFound
        }
        return .other
    }

    /// The code after "http " ("HTTP 404 from example.org").
    private static func httpStatus(in text: String) -> Int? {
        guard let range = text.range(of: "http ") else { return nil }
        let digits = text[range.upperBound...].prefix { $0.isNumber }
        return digits.count == 3 ? Int(digits) : nil
    }
}

/// Which library a failed title belongs to.
public enum UpdateFailureKind: String, Codable, Sendable {
    case manga, media, novel
}

/// One title the last update could not refresh.
public struct UpdateFailure: Codable, Hashable, Sendable, Identifiable {
    public var kind: UpdateFailureKind
    /// The library row (manga, media or novel id).
    public var titleID: Int64
    public var title: String
    public var coverURL: String?
    public var sourceID: Int64
    public var sourceName: String
    public var reason: UpdateFailureReason
    /// The error text, shown for `.other`.
    public var message: String?

    public var id: String {
        "\(kind.rawValue)-\(titleID)"
    }

    public init(
        kind: UpdateFailureKind,
        titleID: Int64,
        title: String,
        coverURL: String? = nil,
        sourceID: Int64,
        sourceName: String,
        reason: UpdateFailureReason,
        message: String? = nil
    ) {
        self.kind = kind
        self.titleID = titleID
        self.title = title
        self.coverURL = coverURL
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.reason = reason
        self.message = message
    }

    /// A failure from the error an update raised.
    public init(
        kind: UpdateFailureKind,
        titleID: Int64,
        title: String,
        coverURL: String? = nil,
        sourceID: Int64,
        sourceName: String,
        error: Error
    ) {
        let reason = UpdateFailureReason.classify(error)
        self.init(
            kind: kind,
            titleID: titleID,
            title: title,
            coverURL: coverURL,
            sourceID: sourceID,
            sourceName: sourceName,
            reason: reason,
            message: reason == .other ? error.localizedDescription : nil
        )
    }
}

/// The failures of the last update run, with when it ended.
public struct UpdateFailureLog: Codable, Equatable, Sendable {
    /// When the run ended, ms; 0 before any run.
    public var finishedAt: Int64
    public var failures: [UpdateFailure]

    public init(finishedAt: Int64 = 0, failures: [UpdateFailure] = []) {
        self.finishedAt = finishedAt
        self.failures = failures
    }

    /// A finished run replaces the failures of the libraries it updated (`kinds`) and keeps the others (the manga
    /// and novel run and the media run are separate); a title listed twice keeps its last entry.
    public func finished(kinds: Set<UpdateFailureKind>, failures new: [UpdateFailure], at time: Int64) -> Self {
        var seen = Set<String>()
        let unique = Array(new.reversed().filter { seen.insert($0.id).inserted }.reversed())
        return Self(finishedAt: time, failures: failures.filter { !kinds.contains($0.kind) } + unique)
    }

    /// The next run of `kinds` starts: their old failures no longer describe the last run.
    public func starting(kinds: Set<UpdateFailureKind>) -> Self {
        Self(finishedAt: finishedAt, failures: failures.filter { !kinds.contains($0.kind) })
    }

    /// A retry that worked removes that title; the run's time stays.
    public func resolving(_ ids: Set<String>) -> Self {
        Self(finishedAt: finishedAt, failures: failures.filter { !ids.contains($0.id) })
    }

    /// Titles whose failure the failed retry updated (a retry that fails again swaps the entry).
    public func replacing(_ failure: UpdateFailure) -> Self {
        var result = failures
        if let index = result.firstIndex(where: { $0.id == failure.id }) {
            result[index] = failure
        } else {
            result.append(failure)
        }
        return Self(finishedAt: finishedAt, failures: result)
    }

    /// The failures of one kind, for a library's own screen or retry.
    public func failures(of kind: UpdateFailureKind) -> [UpdateFailure] {
        failures.filter { $0.kind == kind }
    }

    /// "6 titles couldn't update" count text parts are built by the screen; this is the plural-free count.
    public var count: Int {
        failures.count
    }
}

/// The log on disk: one small JSON file, rewritten when an update starts (its libraries' old failures leave) and
/// ends (the new ones arrive), so the failures survive restarts.
public struct UpdateFailureStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func load() -> UpdateFailureLog {
        guard let data = try? Data(contentsOf: url),
              let log = try? JSONDecoder().decode(UpdateFailureLog.self, from: data) else { return UpdateFailureLog() }
        return log
    }

    public func save(_ log: UpdateFailureLog) {
        guard let data = try? JSONEncoder().encode(log) else { return }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: url, options: .atomic)
    }
}
