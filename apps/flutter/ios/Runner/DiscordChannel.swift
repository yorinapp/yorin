import Flutter
import Foundation

/// Discord Rich Presence for the Dart side (`discord_center.dart`, channel `app.yorin/discord`): the native app's
/// `BridgeSink` (apps/ios/App/Discord/DiscordSink.swift) over `YorinDiscordBridge`. The Social SDK is linked only when
/// tool/discord-sdk.sh found it (`YORIN_DISCORD`); otherwise `isAvailable` answers false and Settings hides Discord.
/// The SDK's callbacks are pumped here on a 100 ms timer while signing in or connected.
final class DiscordChannel: NSObject {
    private let channel: FlutterMethodChannel

    #if YORIN_DISCORD
        /// The native app's application id (MangaCore `DiscordPresence.applicationID`).
        private let bridge = YorinDiscordBridge(applicationID: 1_577_687_117_272_711_278)
        private var pump: Timer?
        private var active = 0
    #endif

    private init(messenger: FlutterBinaryMessenger) {
        channel = FlutterMethodChannel(name: "app.yorin/discord", binaryMessenger: messenger)
        super.init()
        #if YORIN_DISCORD
            bridge.onTokenExpiring = { [weak self] in
                DispatchQueue.main.async { self?.channel.invokeMethod("tokenExpiring", arguments: nil) }
            }
            bridge.onDisconnected = { [weak self] _ in
                DispatchQueue.main.async {
                    self?.connectedPump = false
                    self?.stopPumpIfIdle()
                    self?.channel.invokeMethod("disconnected", arguments: nil)
                }
            }
        #endif
        channel.setMethodCallHandler { [weak self] call, result in
            self?.handle(call, result)
        }
    }

    private static var shared: DiscordChannel?

    static func register(messenger: FlutterBinaryMessenger) {
        shared = DiscordChannel(messenger: messenger)
    }

    private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
        #if YORIN_DISCORD
            let args = call.arguments as? [String: Any] ?? [:]
            switch call.method {
            case "isAvailable":
                result(true)
            case "authorize":
                startPump()
                bridge.authorize { [weak self] access, refresh, expiresIn, cancelled, error in
                    DispatchQueue.main.async {
                        self?.stopPump()
                        result(Self.tokens(access, refresh, expiresIn, cancelled: cancelled, error: error))
                    }
                }
            case "refresh":
                startPump()
                bridge.refreshToken(args["refreshToken"] as? String ?? "") { [weak self] access, refresh, expiresIn, error in
                    DispatchQueue.main.async {
                        self?.stopPump()
                        result(Self.tokens(access, refresh, expiresIn, cancelled: false, error: error))
                    }
                }
            case "connect":
                startPump()
                bridge.connect(withAccessToken: args["accessToken"] as? String ?? "") { [weak self] connected, name, error in
                    DispatchQueue.main.async {
                        // Connected: the pump keeps running until the connection ends.
                        if connected { self?.connectedPump = true }
                        self?.stopPump()
                        result(["connected": connected, "name": name as Any, "error": error as Any])
                    }
                }
            case "disconnect":
                bridge.disconnect()
                connectedPump = false
                stopPumpIfIdle()
                result(nil)
            case "update":
                startPump()
                bridge.updateActivityType(
                    args["type"] as? Int ?? 0,
                    details: args["details"] as? String ?? "",
                    state: args["state"] as? String,
                    startMs: UInt64(max(args["startMs"] as? Int64 ?? 0, 0)),
                    endMs: UInt64(max(args["endMs"] as? Int64 ?? 0, 0)),
                    largeImage: args["largeImage"] as? String ?? "logo",
                    largeText: args["largeText"] as? String ?? "",
                    smallImage: args["smallImage"] as? String ?? "yorin",
                    smallText: args["smallText"] as? String ?? "",
                    buttonLabels: args["buttonLabels"] as? [String] ?? [],
                    buttonURLs: args["buttonUrls"] as? [String] ?? []
                ) { [weak self] ok, retryAfter in
                    DispatchQueue.main.async {
                        self?.stopPump()
                        result(["ok": ok, "retryAfter": retryAfter])
                    }
                }
            case "clear":
                bridge.clearActivity()
                result(nil)
            default:
                result(FlutterMethodNotImplemented)
            }
        #else
            if call.method == "isAvailable" {
                result(false)
            } else {
                result(FlutterError(code: "unavailable", message: "Discord presence is not in this build", details: nil))
            }
        #endif
    }

    #if YORIN_DISCORD
        /// The connection is up: keep `RunCallbacks` going until it drops or is closed.
        private var connectedPump = false

        /// One pending call more that needs callbacks pumped.
        private func startPump() {
            active += 1
            guard pump == nil else { return }
            pump = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
                YorinDiscordBridge.runCallbacks()
            }
        }

        /// One pending call fewer; the timer stops once nothing needs it.
        private func stopPump() {
            active = max(active - 1, 0)
            stopPumpIfIdle()
        }

        private func stopPumpIfIdle() {
            guard active == 0, !connectedPump else { return }
            pump?.invalidate()
            pump = nil
        }

        private static func tokens(
            _ access: String?,
            _ refresh: String?,
            _ expiresIn: Int,
            cancelled: Bool,
            error: String?
        ) -> [String: Any] {
            guard let access, error == nil else {
                return ["cancelled": cancelled, "error": error ?? (cancelled ? "cancelled" : "Sign-in failed")]
            }
            return ["accessToken": access, "refreshToken": refresh as Any, "expiresIn": expiresIn]
        }
    #endif
}
