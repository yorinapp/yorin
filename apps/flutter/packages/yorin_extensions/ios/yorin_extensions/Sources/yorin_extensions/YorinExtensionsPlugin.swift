import Flutter
import UIKit

/// The iOS side of yorin_extensions: Mihon (and Aniyomi) extensions in the app's own Java VM, as the native app runs
/// them (apps/ios/App/LocalExtensions, docs/ios-on-device-extensions.md). `call` is the extension host protocol, the
/// same as on Android; the runtime methods are the native `LocalExtensionsHub`'s runtime half (its state is kept in
/// Dart, `lib/sources/mihon/local_runtime.dart`):
///
/// - `runtimeInfo`: what the build has and where the runtime is (JSON, see `info()`).
/// - `start`: starts the VM now (Try again, or before a repository is read); the runtime starts on first use otherwise.
/// - `announce`, `downloadRuntime`, `cancelDownload`, `removeRuntime`: the signed download (`LocalRuntimeDownload`).
/// - `setRuntimeURL`: the download's address override (`manga.localExtensions.runtimeURL`, debug).
///
/// Every change is sent on `yorin/extensions/events` as `{"type": "runtime", ...info}`. Until the VM has started,
/// `sources` and `installed` answer from the list the host gave last (native: the hub's remembered list), so listing
/// the installed sources at launch doesn't start the VM.
public class YorinExtensionsPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    private let jvm = LocalExtensionJVM.shared
    private var download: LocalRuntimeDownload!
    private var sink: FlutterEventSink?
    /// A call or `start` is starting the VM.
    private var starting = false
    private static let installedKey = "yorin.localExtensions.installedAnswer"
    private static let bundledBytes: Int64? = LocalExtensionJVM.bundledFiles?.bytes

    public static func register(with registrar: FlutterPluginRegistrar) {
        let instance = YorinExtensionsPlugin()
        MainActor.assumeIsolated {
            instance.download = LocalRuntimeDownload()
            instance.download.onChange = { [weak instance] in instance?.emit() }
            instance.jvm.use(instance.runtimeFiles)
        }
        let channel = FlutterMethodChannel(name: "yorin/extensions", binaryMessenger: registrar.messenger())
        registrar.addMethodCallDelegate(instance, channel: channel)
        let events = FlutterEventChannel(name: "yorin/extensions/events", binaryMessenger: registrar.messenger())
        events.setStreamHandler(instance)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        MainActor.assumeIsolated {
            switch call.method {
            case "call":
                let method = args["method"] as? String ?? ""
                let json = args["json"] as? String ?? "{}"
                Task { @MainActor in result(await self.hostCall(method, json: json)) }
            case "runtimeInfo":
                result(self.infoJSON())
            case "start":
                Task { @MainActor in
                    await self.startVM()
                    result(self.infoJSON())
                }
            case "announce":
                Task { @MainActor in
                    await self.download.announce()
                    result(self.infoJSON())
                }
            case "downloadRuntime":
                self.startDownload()
                result(self.infoJSON())
            case "cancelDownload":
                self.download.cancel()
                result(self.infoJSON())
            case "acknowledgeUpdateNotice":
                self.download.acknowledgeUpdateNotice()
                result(self.infoJSON())
            case "removeRuntime":
                self.download.remove()
                self.jvm.use(self.runtimeFiles)
                result(self.infoJSON())
            case "forgetRepository":
                // Native `LocalExtensionsHub.removeRepository`: the remembered listing goes with the repository.
                if let url = args["url"] as? String {
                    var listings = self.repoListings
                    listings[url] = nil
                    self.repoListings = listings
                }
                result(nil)
            case "setRuntimeURL":
                let url = (args["url"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
                UserDefaults.standard.set(url.isEmpty ? nil : url, forKey: LocalRuntimeDownload.overrideKey)
                result(self.infoJSON())
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }

    // MARK: Host calls

    @MainActor
    private func hostCall(_ method: String, json rawJson: String) async -> String {
        var json = rawJson
        if method == "server.start" { json = Self.engineStartArguments(json) }
        guard jvm.hasVM else {
            return LocalExtensionError(code: "unsupported", message: "This build doesn't include the extension runtime.").answer
        }
        if !jvm.isStarted, method == "installed" || method == "sources" {
            return remembered(method)
        }
        // A repository's last listing until the VM runs (native: `LocalRepositoryRecord.extensions`), so opening
        // Settings › Sources doesn't start it.
        // `fresh` (a pull to refresh, native `LocalExtensionsHub.refresh`) starts the VM and fetches the index again.
        let repoURL = method == "repo" ? Self.url(in: json) : nil
        if !jvm.isStarted, let repoURL, !Self.isFresh(json), let listing = repoListings[repoURL] {
            return listing
        }
        jvm.use(runtimeFiles)
        let wasStarted = jvm.isStarted
        if !wasStarted, jvm.startFailure == nil {
            starting = true
            emit()
        }
        let answer = await jvm.call(method, json: json)
        if !wasStarted {
            starting = false
            emit()
            if jvm.isStarted { await refreshInstalled() }
        }
        if let repoURL, Self.isResult(answer) {
            var listings = repoListings
            listings[repoURL] = answer
            repoListings = listings
        }
        if method == "installed" {
            remember(installedAnswer: answer)
        } else if method == "install" || method == "uninstall", Self.isResult(answer) {
            await refreshInstalled()
        }
        return answer
    }

    @MainActor
    private func startVM() async {
        guard jvm.hasVM, !jvm.isStarted else { return }
        jvm.use(runtimeFiles)
        guard runtimeFiles != nil else {
            if !download.isBusy { startDownload() }
            return
        }
        starting = true
        emit()
        let jvm = jvm
        _ = await Task.detached(priority: .userInitiated) { () -> Result<Void, Error> in
            Result { try jvm.start() }
        }.value
        starting = false
        emit()
        if jvm.isStarted { await refreshInstalled() }
    }

    /// After a start, an install or an uninstall: the host's list, remembered for the next launch.
    @MainActor
    private func refreshInstalled() async {
        remember(installedAnswer: await jvm.call("installed", json: "{}"))
    }

    private func remember(installedAnswer answer: String) {
        guard Self.isResult(answer) else { return }
        UserDefaults.standard.set(answer, forKey: Self.installedKey)
    }

    /// `installed` or `sources` from the last `installed` answer (each source with its extension's package and family).
    private func remembered(_ method: String) -> String {
        let answer = UserDefaults.standard.string(forKey: Self.installedKey) ?? #"{"result":[]}"#
        guard method == "sources" else { return answer }
        let object = (try? JSONSerialization.jsonObject(with: Data(answer.utf8))) as? [String: Any]
        let extensions = object?["result"] as? [[String: Any]] ?? []
        var sources: [[String: Any]] = []
        for ext in extensions {
            for case var source as [String: Any] in ext["sources"] as? [Any] ?? [] {
                if source["pkgName"] == nil { source["pkgName"] = ext["pkgName"] }
                if source["family"] == nil, let family = ext["family"] { source["family"] = family }
                sources.append(source)
            }
        }
        let data = (try? JSONSerialization.data(withJSONObject: ["result": sources])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    private static let repoListingsKey = "yorin.localExtensions.repoAnswers"

    /// Each repository's last `repo` answer, by its address.
    private var repoListings: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: Self.repoListingsKey) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: Self.repoListingsKey) }
    }

    /// The CloudStream engine's `server.start` arguments (native `LocalExtensionsHub.startCloudStream`): the folder,
    /// this app's own port (Yorin, Friends and a dev build can share a phone; a second engine on a port in use fails
    /// with "Address already in use") and the name, each unless the caller gave one.
    private static func engineStartArguments(_ json: String) -> String {
        var args = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
        if args["dataDir"] == nil {
            args["dataDir"] = LocalExtensionJVM.dataDirectory.appendingPathComponent("cloudstream-server", isDirectory: true).path
        }
        if args["port"] == nil { args["port"] = enginePort(forBundle: Bundle.main.bundleIdentifier) }
        if args["name"] == nil { args["name"] = "This iPhone" }
        let data = (try? JSONSerialization.data(withJSONObject: args)) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// Native `LocalExtensionsHub.port(forBundle:)` (46107 for nightly, so it can sit beside the plain app).
    static func enginePort(forBundle id: String?) -> Int {
        switch id {
        case "app.yorin.ios.friends": return 46105
        case "app.yorin.ios.nightly": return 46107
        case let id? where id.hasPrefix("app.yorin.ios.dev"): return 46106
        default: return 46104
        }
    }

    private static func url(in json: String) -> String? {
        ((try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any])?["url"] as? String
    }

    private static func isFresh(_ json: String) -> Bool {
        ((try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any])?["fresh"] as? Bool == true
    }

    private static func isResult(_ answer: String) -> Bool {
        let object = (try? JSONSerialization.jsonObject(with: Data(answer.utf8))) as? [String: Any]
        return object?["error"] == nil && object?.keys.contains("result") == true
    }

    // MARK: Runtime

    /// The runtime's files: the downloaded ones, else (a dev build) the bundled ones.
    @MainActor
    private var runtimeFiles: LocalExtensionJVM.Files? {
        if let installed = download.installed {
            return LocalExtensionJVM.Files(
                home: installed.directory.appendingPathComponent("home"),
                jars: installed.directory.appendingPathComponent("jars"),
                bundled: false
            )
        }
        return LocalExtensionJVM.bundledFiles
    }

    @MainActor
    private func startDownload() {
        download.start { [weak self] in
            guard let self else { return }
            jvm.use(runtimeFiles)
            emit()
        }
    }

    /// The runtime as the Dart side needs it (`LocalRuntimeInfo.fromJson`).
    @MainActor
    private func info() -> [String: Any] {
        var info: [String: Any] = [
            "hasVM": jvm.hasVM,
            "started": jvm.isStarted,
            "starting": starting,
            "hasFiles": runtimeFiles != nil,
            "bundled": LocalExtensionJVM.bundledFiles != nil,
            "configured": download.isConfigured,
            // A runtime older than the minimum is here: it downloads again by itself ("Updating").
            "outdated": download.isOutdated,
        ]
        if let notice = download.pendingUpdateNotice {
            info["updateNotice"] = notice
        }
        if let failure = jvm.startFailure {
            info["failure"] = ["code": failure.code, "message": failure.message]
        }
        if let times = jvm.startTimes {
            info["startTimes"] = ["vm": times.vmMilliseconds, "host": times.hostMilliseconds]
        }
        if let installed = download.installed {
            info["downloaded"] = ["version": installed.version, "bytes": installed.bytes]
        }
        if let bytes = download.installed?.bytes ?? Self.bundledBytes ?? download.announcedBytes {
            info["runtimeBytes"] = bytes
        }
        if let announced = download.announcedBytes {
            info["announcedBytes"] = announced
        }
        var state: [String: Any]
        switch download.state {
        case .idle: state = ["state": "idle"]
        case .checking: state = ["state": "checking"]
        case let .downloading(received, total): state = ["state": "downloading", "received": received, "total": total]
        case .verifying: state = ["state": "verifying"]
        case let .failed(reason): state = ["state": "failed", "error": reason]
        }
        if let left = download.secondsLeft { state["secondsLeft"] = left }
        info["download"] = state
        return info
    }

    @MainActor
    private func infoJSON() -> String {
        let data = (try? JSONSerialization.data(withJSONObject: info())) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    private func emit() {
        MainActor.assumeIsolated {
            guard let sink else { return }
            var event = info()
            event["type"] = "runtime"
            let data = (try? JSONSerialization.data(withJSONObject: event)) ?? Data()
            sink(String(decoding: data, as: UTF8.self))
        }
    }

    public func onListen(withArguments _: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        sink = events
        return nil
    }

    public func onCancel(withArguments _: Any?) -> FlutterError? {
        sink = nil
        return nil
    }
}
