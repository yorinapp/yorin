import Foundation

/// "Use for other titles": whether the engine's CloudStream extensions also look for streams of films and series from
/// search and other sources. A main switch changes every installed extension; each has its own. Pure rules; the
/// engine API is `GET|POST <token>/extensions/<internalName>/settings`.
public enum YorinServerOtherTitles {
    /// The engine's answer: `{"internalName", "useForOtherTitles", "useForOtherTitlesDefault"}`.
    public struct Settings: Sendable, Equatable {
        public let internalName: String
        public let useForOtherTitles: Bool
        public let useForOtherTitlesDefault: Bool
    }

    public static func settings(_ json: Any) -> Settings? {
        guard let o = json as? [String: Any], let name = o["internalName"] as? String,
              let use = o["useForOtherTitles"] as? Bool else { return nil }
        return Settings(
            internalName: name, useForOtherTitles: use,
            useForOtherTitlesDefault: (o["useForOtherTitlesDefault"] as? Bool) ?? use
        )
    }

    /// The installed extensions that report the setting, in their order.
    public static func switchable(_ extensions: [YorinServerExtension]) -> [YorinServerExtension] {
        extensions.filter { $0.isInstalled && $0.useForOtherTitles != nil }
    }

    /// Whether to offer the setting at all: at least one installed extension reports it (an engine that isn't
    /// running, or is too old, reports nothing).
    public static func isAvailable(_ extensions: [YorinServerExtension]) -> Bool {
        !switchable(extensions).isEmpty
    }

    /// The main switch: on when every switchable extension is on.
    public static func allOn(_ extensions: [YorinServerExtension]) -> Bool {
        let list = switchable(extensions)
        return !list.isEmpty && list.allSatisfy { $0.useForOtherTitles == true }
    }

    /// The extensions the main switch must change to reach `on`.
    public static func toChange(_ extensions: [YorinServerExtension], to on: Bool) -> [YorinServerExtension] {
        switchable(extensions).filter { $0.useForOtherTitles != on }
    }
}
