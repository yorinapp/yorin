import Foundation
import SwiftUI
import TranslationCore
import TranslationRuntime
#if canImport(Translation)
    import Translation
#endif
#if canImport(FoundationModels)
    import FoundationModels
#endif

/// What the on-device engines can do on this phone, for the sheet and Settings.
enum OnDeviceStatus: Equatable {
    case ready
    case needsDownload
    case needsIOS18
    case needsIOS26
    case unsupportedPair
    case unavailable(String)

    var label: String {
        switch self {
        case .ready: "Ready"
        case .needsDownload: "Download needed"
        case .needsIOS18: "Needs iOS 18"
        case .needsIOS26: "Needs iOS 26"
        case .unsupportedPair: "This language pair isn't offered"
        case let .unavailable(reason): reason
        }
    }

    var usable: Bool {
        self == .ready || self == .needsDownload
    }
}

enum OnDeviceEngine {
    static func status(source: String, target: String, deviceModel: String) async -> OnDeviceStatus {
        if let model = DeviceModels.model(deviceModel) {
            let ready = await MainActor.run {
                DeviceModelCenter.isSupported(model) && DeviceModelCenter.shared.state(of: model) == .downloaded
            }
            return ready ? .ready : .unavailable("Download the model in Settings › Translation › On device")
        }
        if deviceModel == TranslationPreferences.appleIntelligenceModel {
            return foundationStatus()
        }
        return await appleTranslationStatus(source: source, target: target)
    }

    static func appleTranslationStatus(source: String, target: String) async -> OnDeviceStatus {
        // Apple Translation knows languages, not scripts: `sr-Latn` asks for Serbian and Yorin writes it in Latin.
        let source = TranslationLanguages.baseCode(source), target = TranslationLanguages.baseCode(target)
        #if canImport(Translation)
            guard #available(iOS 18.0, *) else { return .needsIOS18 }
            let availability = LanguageAvailability()
            let to = Locale.Language(identifier: target)
            if source == TranslationLanguages.auto {
                // Without a source the system detects it when the text arrives; the target alone decides what we can
                // say.
                let supported = await availability.supportedLanguages
                let ok = supported.contains { $0.minimalIdentifier == to.minimalIdentifier || $0 == to }
                return ok ? .needsDownload : .unsupportedPair
            }
            let from = Locale.Language(identifier: source)
            switch await availability.status(from: from, to: to) {
            case .installed: return .ready
            case .supported: return .needsDownload
            case .unsupported: return .unsupportedPair
            @unknown default: return .unsupportedPair
            }
        #else
            return .needsIOS18
        #endif
    }

    static func foundationStatus() -> OnDeviceStatus {
        #if canImport(FoundationModels)
            guard #available(iOS 26.0, *) else { return .needsIOS26 }
            switch SystemLanguageModel.default.availability {
            case .available: return .ready
            case let .unavailable(reason):
                switch reason {
                case .deviceNotEligible: return .unavailable("This device can't run Apple Intelligence")
                case .appleIntelligenceNotEnabled: return .unavailable("Turn on Apple Intelligence in Settings")
                case .modelNotReady: return .unavailable("The model is still downloading")
                @unknown default: return .unavailable("Apple Intelligence isn't available")
                }
            }
        #else
            return .needsIOS26
        #endif
    }

    /// The backend for the stored choice.
    @MainActor
    static func backend(deviceModel: String) -> any TranslationBackend {
        if deviceModel == TranslationPreferences.appleIntelligenceModel {
            return AppleIntelligenceBackend()
        }
        return AppleTranslationBackend()
    }
}

// MARK: Apple Translation (iOS 18)

/// Translates with the system's Translation framework. The framework hands a session only to a SwiftUI view
/// (`.translationTask`), so a hidden host view in the screen drives it (`AppleTranslationBridge`).
struct AppleTranslationBackend: TranslationBackend {
    let engineID = "apple"
    let model = ""
    let batchOptions = TranslationBatchOptions(maxChars: 6000, maxSegments: 100, contextLines: 0, separatorCost: 0)
    let parallelism = 1

    func translate(_ job: TranslationJob) async throws -> [String] {
        #if canImport(Translation)
            guard #available(iOS 18.0, *) else { throw TranslationRuntime.TranslationError.unavailable("Needs iOS 18") }
            return try await AppleTranslationBridge.shared.translate(
                texts: job.texts,
                source: TranslationLanguages.baseCode(job.source),
                target: TranslationLanguages.baseCode(job.target)
            )
        #else
            throw TranslationRuntime.TranslationError.unavailable("Needs iOS 18")
        #endif
    }
}

#if canImport(Translation)
    @available(iOS 18.0, *)
    @MainActor
    @Observable
    final class AppleTranslationHost {
        var configuration: TranslationSession.Configuration?
    }

    /// The system hands the session to a main-actor closure and wants it used on the same task, so the bridge takes it
    /// in a
    /// box and uses it only inside `run`.
    @available(iOS 18.0, *)
    struct SessionBox: @unchecked Sendable {
        let session: TranslationSession
    }

    @available(iOS 18.0, *)
    @MainActor
    final class AppleTranslationBridge {
        static let shared = AppleTranslationBridge()

        @MainActor private final class Job {
            let texts: [String]
            let source: String
            let target: String
            var continuation: CheckedContinuation<[String], Error>?
            var started = false
            init(texts: [String], source: String, target: String) {
                self.texts = texts
                self.source = source
                self.target = target
            }
        }

        private var hosts: [AppleTranslationHost] = []
        private var pending: Job?
        private var current: Job?
        private var queue: [CheckedContinuation<Void, Never>] = []
        private var busy = false

        func register(_ host: AppleTranslationHost) {
            hosts.removeAll { $0 === host }
            hosts.append(host)
        }

        func unregister(_ host: AppleTranslationHost) {
            hosts.removeAll { $0 === host }
            if hosts.isEmpty, let job = pending, !job.started {
                pending = nil
                job.continuation?
                    .resume(throwing: TranslationRuntime.TranslationError
                        .unavailable("Translation isn't available on this screen."))
            }
        }

        private func acquire() async {
            if busy {
                await withCheckedContinuation { queue.append($0) }
            } else {
                busy = true
            }
        }

        private func release() {
            if queue.isEmpty {
                busy = false
            } else {
                queue.removeFirst().resume()
            }
        }

        func translate(texts: [String], source: String, target: String) async throws -> [String] {
            await acquire()
            defer { release() }
            try Task.checkCancellation()
            guard let host = hosts.last else {
                throw TranslationRuntime.TranslationError.unavailable("Translation isn't available on this screen.")
            }
            let job = Job(texts: texts, source: source, target: target)
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (k: CheckedContinuation<[String], Error>) in
                    job.continuation = k
                    pending = job
                    let to = Locale.Language(identifier: target)
                    let from = source == TranslationLanguages.auto ? nil : Locale.Language(identifier: source)
                    let configuration = TranslationSession.Configuration(source: from, target: to)
                    if host.configuration == configuration {
                        host.configuration?.invalidate()
                    } else {
                        host.configuration = configuration
                    }
                }
            } onCancel: {
                Task { @MainActor in
                    if let k = job.continuation, self.pending === job || job.started {
                        self.pending = nil
                        job.continuation = nil
                        k.resume(throwing: CancellationError())
                    }
                }
            }
        }

        /// Called by the host view's `translationTask` with a live session.
        nonisolated func run(_ box: SessionBox) async {
            let session = box.session
            guard let texts = await begin() else { return }
            do {
                try await session.prepareTranslation()
                let requests = texts.enumerated().map {
                    TranslationSession.Request(sourceText: $1, clientIdentifier: String($0))
                }
                let responses = try await session.translations(from: requests)
                var out = texts
                for r in responses {
                    if let id = r.clientIdentifier, let i = Int(id), out.indices.contains(i) {
                        out[i] = r.targetText
                    }
                }
                await finish(.success(out))
            } catch {
                await finish(.failure(TranslationRuntime.TranslationError.unavailable(Self.message(error))))
            }
        }

        private func begin() -> [String]? {
            guard let job = pending, !job.started else { return nil }
            job.started = true
            current = job
            pending = nil
            return job.texts
        }

        private func finish(_ result: Result<[String], Error>) {
            current?.continuation?.resume(with: result)
            current?.continuation = nil
            current = nil
        }

        private nonisolated static func message(_ error: Error) -> String {
            if error is CancellationError {
                return "Cancelled"
            }
            return error.localizedDescription
        }
    }

    @available(iOS 18.0, *)
    private struct AppleTranslationHostView: View {
        @State private var host = AppleTranslationHost()

        var body: some View {
            Color.clear
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .translationTask(host.configuration) { session in
                    await AppleTranslationBridge.shared.run(SessionBox(session: session))
                }
                .onAppear { AppleTranslationBridge.shared.register(host) }
                .onDisappear { AppleTranslationBridge.shared.unregister(host) }
        }
    }
#endif

extension View {
    /// Lets Apple Translation run from this screen (a hidden host view; nothing shows). Put it on every screen that
    /// starts a translation, and on a sheet that does, because the system's download prompt shows over the topmost one.
    @ViewBuilder
    func appleTranslationHost() -> some View {
        #if canImport(Translation)
            if #available(iOS 18.0, *) {
                background(AppleTranslationHostView())
            } else {
                self
            }
        #else
            self
        #endif
    }
}

// MARK: Apple Intelligence (iOS 26)

/// The on-device language model through the FoundationModels framework, with the shared LLM prompt.
struct AppleIntelligenceBackend: TranslationBackend {
    let engineID = "apple"
    let model = TranslationPreferences.appleIntelligenceModel
    // The model's context is small: smaller batches than a cloud model.
    let batchOptions = TranslationBatchOptions(maxChars: 1800, maxSegments: 12, contextLines: 3, separatorCost: 0)
    let parallelism = 1

    func translate(_ job: TranslationJob) async throws -> [String] {
        #if canImport(FoundationModels)
            guard #available(iOS 26.0, *) else { throw TranslationRuntime.TranslationError.unavailable("Needs iOS 26") }
            let status = OnDeviceEngine.foundationStatus()
            guard status == .ready else { throw TranslationRuntime.TranslationError.unavailable(status.label) }
            let system = TranslationLLM.systemPrompt(kind: job.kind, source: job.source, target: job.target)
            let user = TranslationLLM.userMessage(texts: job.texts, context: job.context)
            let session = LanguageModelSession(instructions: system)
            do {
                let reply = try await session.respond(to: user)
                switch TranslationLLM.parseReply(reply.content, count: job.texts.count) {
                case let .success(texts): return texts
                case let .failure(e): throw TranslationRuntime.TranslationError
                    .badReply("The on-device model's answer didn't match (\(e.rawValue)).")
                }
            } catch let e as TranslationRuntime.TranslationError {
                throw e
            } catch {
                throw TranslationRuntime.TranslationError.unavailable(error.localizedDescription)
            }
        #else
            throw TranslationRuntime.TranslationError.unavailable("Needs iOS 26")
        #endif
    }
}
