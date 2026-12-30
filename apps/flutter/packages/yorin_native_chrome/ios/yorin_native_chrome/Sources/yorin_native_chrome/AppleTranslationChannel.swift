import Flutter
import Foundation
import SwiftUI
import UIKit
#if canImport(Translation)
  import Translation
#endif
#if canImport(FoundationModels)
  import FoundationModels
#endif

/// The two on-device engines of the iPhone app, for the Flutter app: Apple Translation (iOS 18) and Apple Intelligence
/// (iOS 26, FoundationModels). Port of `AppleTranslation.swift`. Both frameworks are used only behind `#available`
/// (and `canImport`), so the app still runs, and the Dart side falls back, on older iOS versions.
///
/// Channel `yorin_native_chrome/apple_translation`:
/// - `status {kind: "translation"|"intelligence", source, target}` returns `{status, reason?}` where status is
///   `ready`, `needsDownload`, `needsIOS18`, `needsIOS26`, `unsupportedPair` or `unavailable` (reason:
///   `deviceNotEligible`, `appleIntelligenceNotEnabled`, `modelNotReady`, `other`).
/// - `translate {texts, source, target}` returns the translated strings (Apple Translation).
/// - `respond {system, user}` returns the model's reply (Apple Intelligence).
enum AppleTranslationChannel {
  static func register(with messenger: FlutterBinaryMessenger, controller: @escaping () -> UIViewController?) {
    let channel = FlutterMethodChannel(name: "yorin_native_chrome/apple_translation", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "status":
        let kind = args["kind"] as? String ?? "translation"
        let source = args["source"] as? String ?? "auto"
        let target = args["target"] as? String ?? "en"
        Task {
          let out = kind == "intelligence" ? foundationStatus() : await translationStatus(source: source, target: target)
          await MainActor.run { result(out) }
        }
      case "translate":
        let texts = (args["texts"] as? [String]) ?? []
        let source = args["source"] as? String ?? "auto"
        let target = args["target"] as? String ?? "en"
        Task { @MainActor in
          #if canImport(Translation)
            guard #available(iOS 18.0, *) else {
              return result(FlutterError(code: "unavailable", message: "Needs iOS 18", details: nil))
            }
            do {
              AppleTranslationBridge.shared.attach(to: controller())
              result(try await AppleTranslationBridge.shared.translate(texts: texts, source: source, target: target))
            } catch is CancellationError {
              result(FlutterError(code: "cancelled", message: "Cancelled", details: nil))
            } catch let e as BridgeError {
              result(FlutterError(code: "unavailable", message: e.message, details: nil))
            } catch {
              result(FlutterError(code: "unavailable", message: error.localizedDescription, details: nil))
            }
          #else
            result(FlutterError(code: "unavailable", message: "Needs iOS 18", details: nil))
          #endif
        }
      case "respond":
        let system = args["system"] as? String ?? ""
        let user = args["user"] as? String ?? ""
        Task {
          #if canImport(FoundationModels)
            guard #available(iOS 26.0, *) else {
              return await MainActor.run { result(FlutterError(code: "unavailable", message: "Needs iOS 26", details: nil)) }
            }
            guard (foundationStatus()["status"] as? String) == "ready" else {
              return await MainActor.run {
                result(FlutterError(code: "unavailable", message: "Apple Intelligence isn't available", details: nil))
              }
            }
            do {
              let session = LanguageModelSession(instructions: system)
              let reply = try await session.respond(to: user)
              await MainActor.run { result(reply.content) }
            } catch {
              await MainActor.run {
                result(FlutterError(code: "unavailable", message: error.localizedDescription, details: nil))
              }
            }
          #else
            await MainActor.run { result(FlutterError(code: "unavailable", message: "Needs iOS 26", details: nil)) }
          #endif
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// `Translation` knows languages, not scripts: `sr-Latn` asks for Serbian (the Dart side passes base codes).
  static func translationStatus(source: String, target: String) async -> [String: Any] {
    #if canImport(Translation)
      guard #available(iOS 18.0, *) else { return ["status": "needsIOS18"] }
      let availability = LanguageAvailability()
      let to = Locale.Language(identifier: target)
      if source == "auto" {
        // Without a source the system detects it when the text arrives; the target alone decides what we can say.
        let supported = await availability.supportedLanguages
        let ok = supported.contains { $0.minimalIdentifier == to.minimalIdentifier || $0 == to }
        return ["status": ok ? "needsDownload" : "unsupportedPair"]
      }
      let from = Locale.Language(identifier: source)
      switch await availability.status(from: from, to: to) {
      case .installed: return ["status": "ready"]
      case .supported: return ["status": "needsDownload"]
      case .unsupported: return ["status": "unsupportedPair"]
      @unknown default: return ["status": "unsupportedPair"]
      }
    #else
      return ["status": "needsIOS18"]
    #endif
  }

  static func foundationStatus() -> [String: Any] {
    #if canImport(FoundationModels)
      guard #available(iOS 26.0, *) else { return ["status": "needsIOS26"] }
      switch SystemLanguageModel.default.availability {
      case .available: return ["status": "ready"]
      case let .unavailable(reason):
        switch reason {
        case .deviceNotEligible: return ["status": "unavailable", "reason": "deviceNotEligible"]
        case .appleIntelligenceNotEnabled: return ["status": "unavailable", "reason": "appleIntelligenceNotEnabled"]
        case .modelNotReady: return ["status": "unavailable", "reason": "modelNotReady"]
        @unknown default: return ["status": "unavailable", "reason": "other"]
        }
      }
    #else
      return ["status": "needsIOS26"]
    #endif
  }
}

struct BridgeError: Error {
  let message: String
}

#if canImport(Translation)
  @available(iOS 18.0, *)
  @MainActor
  @Observable
  final class AppleTranslationHost {
    var configuration: TranslationSession.Configuration?
  }

  /// The system hands the session to a main-actor closure and wants it used on the same task, so the bridge takes it
  /// in a box and uses it only inside `run`.
  @available(iOS 18.0, *)
  struct SessionBox: @unchecked Sendable {
    let session: TranslationSession
  }

  /// The Translation framework hands a session only to a SwiftUI view (`.translationTask`), so a hidden 1x1 hosting
  /// controller on the Flutter view drives it. The system's download prompt shows over the topmost controller.
  @available(iOS 18.0, *)
  @MainActor
  final class AppleTranslationBridge {
    static let shared = AppleTranslationBridge()

    @MainActor private final class Job {
      let texts: [String]
      var continuation: CheckedContinuation<[String], Error>?
      var started = false
      init(texts: [String]) { self.texts = texts }
    }

    private let host = AppleTranslationHost()
    private var hosting: UIHostingController<HostView>?
    private var pending: Job?
    private var current: Job?
    private var queue: [CheckedContinuation<Void, Never>] = []
    private var busy = false

    func attach(to parent: UIViewController?) {
      guard let parent else { return }
      if let hosting, hosting.parent === parent { return }
      hosting?.willMove(toParent: nil)
      hosting?.view.removeFromSuperview()
      hosting?.removeFromParent()
      let controller = UIHostingController(rootView: HostView(host: host))
      controller.view.backgroundColor = .clear
      controller.view.isUserInteractionEnabled = false
      controller.view.isAccessibilityElement = false
      parent.addChild(controller)
      controller.view.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
      parent.view.addSubview(controller.view)
      controller.didMove(toParent: parent)
      hosting = controller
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
      let job = Job(texts: texts)
      return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { (k: CheckedContinuation<[String], Error>) in
          job.continuation = k
          pending = job
          let to = Locale.Language(identifier: target)
          let from = source == "auto" ? nil : Locale.Language(identifier: source)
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
        await finish(.failure(BridgeError(message: error is CancellationError ? "Cancelled" : error.localizedDescription)))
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

    struct HostView: View {
      let host: AppleTranslationHost

      var body: some View {
        Color.clear
          .frame(width: 1, height: 1)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
          .translationTask(host.configuration) { session in
            await AppleTranslationBridge.shared.run(SessionBox(session: session))
          }
      }
    }
  }
#endif
