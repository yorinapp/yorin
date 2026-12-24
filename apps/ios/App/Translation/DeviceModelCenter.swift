import Foundation
import Network
import Observation
import TranslationCore
import TranslationRuntime

/// Downloads, deletes and chooses the on-device AI models. One download at a time per model; the screen shows
/// `state(of:)`.
@MainActor
@Observable
final class DeviceModelCenter {
    static let shared = DeviceModelCenter()

    enum State: Equatable {
        case notDownloaded
        case downloading(done: Int64)
        case downloaded
        case failed(String)
    }

    let store: DeviceModelStore
    private(set) var states: [String: State] = [:]
    private(set) var onCellular = false
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private let monitor = NWPathMonitor()

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        store = DeviceModelStore(directory: base.appendingPathComponent("TranslationModels", isDirectory: true))
        store.removeUnknownFiles()
        for model in DeviceModels.all {
            states[model.id] = store.isDownloaded(model) ? .downloaded : .notDownloaded
        }
        monitor.pathUpdateHandler = { [weak self] path in
            let expensive = path.isExpensive
            Task { @MainActor in self?.onCellular = expensive }
        }
        monitor.start(queue: DispatchQueue(label: "app.yorin.model-network"))
    }

    static func isSupported(_ model: DeviceModel) -> Bool {
        model.isSupportedOnIOS(physicalMemory: ProcessInfo.processInfo.physicalMemory)
    }

    func state(of model: DeviceModel) -> State {
        states[model.id] ?? .notDownloaded
    }

    var downloaded: [DeviceModel] {
        DeviceModels.all.filter { state(of: $0) == .downloaded }
    }

    /// Bytes on disk, for the "N · size" value in Settings.
    var downloadedBytes: Int64 {
        store.totalBytes()
    }

    /// The file of a downloaded model, or nil.
    func path(of model: DeviceModel) -> String? {
        store.isDownloaded(model) ? store.fileURL(model).path : nil
    }

    func partialBytes(of model: DeviceModel) -> Int64 {
        store.partialBytes(model)
    }

    func start(_ model: DeviceModel) {
        guard tasks[model.id] == nil, Self.isSupported(model) else { return }
        states[model.id] = .downloading(done: store.partialBytes(model))
        let store = store
        let id = model.id
        tasks[id] = Task { [weak self] in
            let throttle = Throttle()
            do {
                try await DeviceModelDownloader(store: store, transport: URLSessionModelTransport())
                    .download(model) { done in
                        if throttle.allow(final: done == model.bytes) {
                            Task { @MainActor in self?.progress(id, done) }
                        }
                    }
                self?.finish(id, .downloaded)
            } catch is CancellationError {
                self?.cancelled(id)
            } catch let error as ModelDownloadError {
                self?.finish(id, .failed(error.message))
            } catch {
                self?.finish(id, .failed(error.localizedDescription))
            }
        }
    }

    func cancel(_ model: DeviceModel) {
        tasks[model.id]?.cancel()
    }

    /// Removes the file. When it is the model in use, the system engine takes over again.
    func delete(_ model: DeviceModel, prefs: TranslationPreferences = .shared) {
        tasks[model.id]?.cancel()
        store.delete(model)
        states[model.id] = .notDownloaded
        if prefs.deviceModel == model.id {
            prefs.deviceModel = ""
            Task { await LlamaEngine.shared.unload() }
        }
    }

    /// "Use": the On device mode with this model.
    func use(_ model: DeviceModel, prefs: TranslationPreferences = .shared) {
        guard state(of: model) == .downloaded else { return }
        prefs.mode = .device
        prefs.deviceModel = model.id
    }

    private func progress(_ id: String, _ done: Int64) {
        if case .downloading = states[id] {
            states[id] = .downloading(done: done)
        }
    }

    /// A cancelled download ends in the state the user chose (Cancel: not downloaded; Delete already set it).
    private func cancelled(_ id: String) {
        tasks[id] = nil
        if case .downloading = states[id] {
            states[id] = .notDownloaded
        }
    }

    private func finish(_ id: String, _ state: State) {
        tasks[id] = nil
        states[id] = state
    }

    /// The backend for a model id, if it is downloaded and this device can run it.
    func backend(forModelID id: String) -> (any TranslationBackend)? {
        guard let model = DeviceModels.model(id), Self.isSupported(model),
              let path = path(of: model) else { return nil }
        return DeviceModelBackend(model: model, llm: LlamaChat(model: model, path: path))
    }
}

/// At most ten progress updates a second.
private final class Throttle: @unchecked Sendable {
    private let lock = NSLock()
    private var last = Date.distantPast

    func allow(final: Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let now = Date()
        if final || now.timeIntervalSince(last) >= 0.1 {
            last = now
            return true
        }
        return false
    }
}
