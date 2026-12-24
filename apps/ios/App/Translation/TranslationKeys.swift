import Foundation

/// The user's provider keys, in the Keychain (this device only, so they never travel with a device backup). The
/// UI shows only the last 4 characters; nothing here logs a key.
enum TranslationKeys {
    private static func account(_ provider: String) -> String {
        "translation.key.\(provider)"
    }

    static func key(for provider: String) -> String {
        Keychain.get(account(provider)) ?? ""
    }

    static func set(_ key: String, for provider: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        Keychain.set(trimmed.isEmpty ? nil : trimmed, for: account(provider), thisDeviceOnly: true)
    }

    static func has(_ provider: String) -> Bool {
        !key(for: provider).isEmpty
    }

    /// "••••a91F": the last 4 characters.
    static func masked(_ provider: String) -> String? {
        let k = key(for: provider)
        guard !k.isEmpty else { return nil }
        return "••••" + String(k.suffix(4))
    }
}
