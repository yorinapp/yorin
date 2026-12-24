import Foundation

/// Translated texts and page results on disk, under the app's cache folder (never backed up). One small file per
/// key, in a folder named after the key's first two characters.
public final class TranslationDiskCache: @unchecked Sendable {
    public let directory: URL
    private let fm = FileManager.default
    private let lock = NSLock()

    public init(directory: URL) {
        self.directory = directory
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func url(_ key: String) -> URL {
        directory.appendingPathComponent(String(key.prefix(2)), isDirectory: true).appendingPathComponent(key)
    }

    public func get(_ key: String) -> String? {
        guard let data = try? Data(contentsOf: url(key)) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func getData(_ key: String) -> Data? {
        try? Data(contentsOf: url(key))
    }

    public func set(_ key: String, _ value: String) {
        setData(key, Data(value.utf8))
    }

    public func setData(_ key: String, _ data: Data) {
        let file = url(key)
        lock.lock()
        defer { lock.unlock() }
        try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    /// The bytes everything takes.
    public func size() -> Int64 {
        guard let walk = fm.enumerator(at: directory, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in walk {
            total += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        }
        return total
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        try? fm.removeItem(at: directory)
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
    }
}
