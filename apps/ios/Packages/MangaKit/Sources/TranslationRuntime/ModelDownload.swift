import CryptoKit
import Foundation
import TranslationCore

/// Where the downloaded models live (app data, excluded from backups) and what is on disk.
public struct DeviceModelStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public func fileURL(_ model: DeviceModel) -> URL {
        directory.appendingPathComponent(model.fileName)
    }

    public func partURL(_ model: DeviceModel) -> URL {
        directory.appendingPathComponent(model.fileName + ".part")
    }

    /// A model counts as downloaded only when the verified file is there.
    public func isDownloaded(_ model: DeviceModel) -> Bool {
        size(fileURL(model)) == model.bytes
    }

    public func partialBytes(_ model: DeviceModel) -> Int64 {
        size(partURL(model))
    }

    public func delete(_ model: DeviceModel) {
        try? FileManager.default.removeItem(at: fileURL(model))
        try? FileManager.default.removeItem(at: partURL(model))
    }

    /// Deletes files of models that are no longer in the catalogue (and their partial downloads), so a removed
    /// model's gigabyte doesn't stay on the device.
    public func removeUnknownFiles(keeping models: [DeviceModel] = DeviceModels.all) {
        let keep = Set(models.flatMap { [$0.fileName, $0.fileName + ".part"] })
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in files where !keep.contains(name) && (name.hasSuffix(".gguf") || name.hasSuffix(".gguf.part")) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    public func ensureDirectory() throws {
        var url = directory
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    /// Bytes of every downloaded model.
    public func totalBytes(_ models: [DeviceModel] = DeviceModels.all) -> Int64 {
        models.filter(isDownloaded).reduce(0) { $0 + $1.bytes }
    }

    private func size(_ url: URL) -> Int64 {
        let n = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
        return n ?? 0
    }
}

/// The network side of a download: the bytes of `url` from `offset` on, as chunks. A transport that cannot resume
/// (the server answers 200) starts at 0 and says so through `restarted`.
public protocol ModelTransport: Sendable {
    /// `offset` is where the file on disk ends. Returns the byte offset the stream really starts at (0 when the
    /// server ignored the range) and the chunks.
    func open(url: URL, offset: Int64) async throws -> (startOffset: Int64, chunks: AsyncThrowingStream<Data, Error>)
}

public enum ModelDownloadError: Error, Equatable, Sendable {
    case network(String)
    case http(Int)
    case wrongSize(expected: Int64, got: Int64)
    case wrongChecksum
    case disk(String)

    public var message: String {
        switch self {
        case let .network(m): m
        case let .http(code): "The download server answered \(code)."
        case .wrongSize, .wrongChecksum: "The downloaded file didn't match. It was removed; try again."
        case let .disk(m): m
        }
    }
}

/// Downloads one model: resumes a partial file with a range request, checks size and SHA-256 before the file counts,
/// and removes a partial file that cannot be resumed. State changes go to `onProgress` (bytes done).
public struct DeviceModelDownloader: Sendable {
    public let store: DeviceModelStore
    public let transport: any ModelTransport

    public init(store: DeviceModelStore, transport: any ModelTransport) {
        self.store = store
        self.transport = transport
    }

    /// Finishes with the verified file in place, or throws `ModelDownloadError` / `CancellationError`. A cancelled
    /// download keeps its partial file only when `keepPartialOnCancel` (a pause); Cancel in the UI removes it.
    public func download(
        _ model: DeviceModel, keepPartialOnCancel: Bool = false,
        onProgress: @Sendable (Int64) -> Void
    ) async throws {
        guard let url = URL(string: model.url) else { throw ModelDownloadError.network("The address isn't valid.") }
        do {
            try store.ensureDirectory()
        } catch {
            throw ModelDownloadError.disk(error.localizedDescription)
        }
        if store.isDownloaded(model) {
            onProgress(model.bytes)
            return
        }
        let part = store.partURL(model)
        var offset = store.partialBytes(model)
        if offset > model.bytes {
            try? FileManager.default.removeItem(at: part)
            offset = 0
        }
        do {
            if offset == model.bytes {
                // The part is complete (the app stopped during the check or the move): no request, just verify.
                onProgress(offset)
                try verify(model, part: part, got: offset)
            } else {
                do {
                    try await fetch(model, url: url, part: part, offset: offset, onProgress: onProgress)
                } catch ModelDownloadError.http(416) where offset > 0 {
                    // The server can't serve that range (the file changed or the part is bad): start again at 0.
                    try? FileManager.default.removeItem(at: part)
                    try await fetch(model, url: url, part: part, offset: 0, onProgress: onProgress)
                }
            }
            try? FileManager.default.removeItem(at: store.fileURL(model))
            try FileManager.default.moveItem(at: part, to: store.fileURL(model))
        } catch is CancellationError {
            if !keepPartialOnCancel {
                try? FileManager.default.removeItem(at: part)
            }
            throw CancellationError()
        } catch let error as ModelDownloadError {
            if error == .wrongChecksum || isWrongSize(error) {
                try? FileManager.default.removeItem(at: part)
            }
            throw error
        } catch {
            // A network failure keeps the partial file so Retry resumes.
            if (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            throw ModelDownloadError.network(error.localizedDescription)
        }
    }

    /// Streams the bytes from `offset` into the part file and verifies it.
    private func fetch(
        _ model: DeviceModel, url: URL, part: URL, offset: Int64, onProgress: @Sendable (Int64) -> Void
    ) async throws {
        let (start, chunks) = try await transport.open(url: url, offset: offset)
        if start != offset {
            // The server sent the whole file again.
            try? FileManager.default.removeItem(at: part)
        }
        if !FileManager.default.fileExists(atPath: part.path) {
            FileManager.default.createFile(atPath: part.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: part)
        defer { try? handle.close() }
        var done = start
        try handle.truncate(atOffset: UInt64(start))
        try handle.seek(toOffset: UInt64(start))
        onProgress(done)
        do {
            for try await chunk in chunks {
                try Task.checkCancellation()
                try handle.write(contentsOf: chunk)
                done += Int64(chunk.count)
                onProgress(done)
            }
        } catch let error where Self.isOutOfSpace(error) {
            try? handle.close()
            try? FileManager.default.removeItem(at: part)
            throw ModelDownloadError.disk("Not enough space on this device. Free some storage and try again.")
        }
        // A cancelled stream ends quietly: that is a cancel, not a short file.
        try Task.checkCancellation()
        try handle.close()
        if done < model.bytes {
            // The server closed early: keep the part, Retry resumes.
            throw ModelDownloadError.network("The connection closed before the download finished. Try again to resume.")
        }
        try verify(model, part: part, got: done)
    }

    static func isOutOfSpace(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSPOSIXErrorDomain, ns.code == Int(ENOSPC) {
            return true
        }
        if ns.domain == NSCocoaErrorDomain, ns.code == NSFileWriteOutOfSpaceError {
            return true
        }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? Error, (underlying as NSError) !== ns {
            return isOutOfSpace(underlying)
        }
        return false
    }

    private func isWrongSize(_ error: ModelDownloadError) -> Bool {
        if case .wrongSize = error {
            return true
        }
        return false
    }

    private func verify(_ model: DeviceModel, part: URL, got: Int64) throws {
        let actual = store.partialBytes(model)
        guard actual == model.bytes else { throw ModelDownloadError.wrongSize(expected: model.bytes, got: actual) }
        guard (try? Self.sha256(of: part)) == model.sha256 else { throw ModelDownloadError.wrongChecksum }
    }

    /// The file's SHA-256 as lowercase hex, read in 4 MB pieces.
    public static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let data = try handle.read(upToCount: 4 << 20) ?? Data()
            if data.isEmpty {
                break
            }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// The real transport: a URLSession data task that streams chunks and resumes with `Range`.
public final class URLSessionModelTransport: NSObject, ModelTransport, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncThrowingStream<Data, Error>.Continuation?
    private var started: CheckedContinuation<Int64, Error>?
    private var requestedOffset: Int64 = 0

    override public init() {
        super.init()
    }

    /// One session per request, invalidated when the request ends, so neither it nor its delegate link leaks.
    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        configuration.waitsForConnectivity = true
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    public func open(url: URL, offset: Int64) async throws -> (startOffset: Int64, chunks: AsyncThrowingStream<
        Data,
        Error
    >) {
        var request = URLRequest(url: url)
        if offset > 0 {
            request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
        }
        let session = makeSession()
        let task = session.dataTask(with: request)
        let chunks = AsyncThrowingStream<Data, Error> { continuation in
            lock.lock()
            self.continuation = continuation
            lock.unlock()
            continuation.onTermination = { _ in
                task.cancel()
                session.invalidateAndCancel()
            }
        }
        lock.withLock { requestedOffset = offset }
        let start = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Int64, Error>) in
                lock.lock()
                started = c
                lock.unlock()
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
        return (start, chunks)
    }

    public func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        lock.lock()
        let c = started
        started = nil
        let offset = requestedOffset
        lock.unlock()
        switch status {
        case 206: c?.resume(returning: offset)
        case 200: c?.resume(returning: 0)
        default:
            c?.resume(throwing: ModelDownloadError.http(status))
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        let c = continuation
        lock.unlock()
        c?.yield(data)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let c = continuation
        let s = started
        started = nil
        continuation = nil
        lock.unlock()
        if let error {
            s?.resume(throwing: error)
            c?.finish(throwing: error)
        } else {
            c?.finish()
        }
        session.finishTasksAndInvalidate()
    }
}
