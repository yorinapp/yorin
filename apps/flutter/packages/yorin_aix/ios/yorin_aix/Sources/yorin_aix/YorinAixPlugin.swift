import Flutter
import UIKit

/// The `yorin/aix` channel: method `call` with `{method, json}`, answered with a JSON string, `{"result": …}` or
/// `{"error": {"code", "message"}}`, as the `yorin/extensions` channel answers. The work is MangaKit's
/// `AixSourceManager` and `AixSource` (WasmKit), driven by [AixHost].
///
/// An install that carries a `progressId` reports its download back as `progress` calls (`{id, fraction}`), as the
/// native app's `SourceInstallQueue` shows `.downloading(fraction)`.
public class YorinAixPlugin: NSObject, FlutterPlugin {
    private let host = AixHost()
    private var channel: FlutterMethodChannel?

    public static func register(with registrar: FlutterPluginRegistrar) {
        let instance = YorinAixPlugin()
        let channel = FlutterMethodChannel(name: "yorin/aix", binaryMessenger: registrar.messenger())
        instance.channel = channel
        registrar.addMethodCallDelegate(instance, channel: channel)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard call.method == "call" else {
            result(FlutterMethodNotImplemented)
            return
        }
        let arguments = call.arguments as? [String: Any]
        let method = arguments?["method"] as? String ?? ""
        let json = arguments?["json"] as? String ?? "{}"
        let host = host
        let channel = channel
        let report: @Sendable (String, Double) -> Void = { id, fraction in
            DispatchQueue.main.async {
                channel?.invokeMethod("progress", arguments: ["id": id, "fraction": fraction])
            }
        }
        Task {
            let answer = await host.answer(method: method, json: json, progress: report)
            DispatchQueue.main.async { result(answer) }
        }
    }
}
