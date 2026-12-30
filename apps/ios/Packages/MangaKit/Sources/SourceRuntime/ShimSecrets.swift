import Foundation
import Security

/// Where the shim sources' secure state goes (`shim.pbsecure.*`, `shim.pb8secure.*`, `shim.manasecure.*`,
/// `shim.sttsecure.*`; contracts/source-shims/README.md): the Keychain in the app, memory in tests. The values are the
/// JSON text the shim wrote.
public protocol ShimSecretStore: Sendable {
    func value(source: Int64, key: String) -> String?
    func setValue(_ value: String?, source: Int64, key: String)
    /// Removes every value of `source`.
    func removeAll(source: Int64)
}

public enum ShimSecretKeys {
    /// The preference-key prefixes the host keeps in the secret store instead of the preference store.
    public static let prefixes = ["shim.pbsecure.", "shim.pb8secure.", "shim.manasecure.", "shim.sttsecure."]

    public static func isSecure(_ key: String) -> Bool {
        prefixes.contains { key.hasPrefix($0) }
    }
}

/// Generic-password Keychain items, service `shim.secure`, readable after first unlock and never synced.
public struct KeychainShimSecrets: ShimSecretStore {
    private let service: String

    public init(service: String = "shim.secure") {
        self.service = service
    }

    public func value(source: Int64, key: String) -> String? {
        var query = baseQuery(account(source, key))
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    public func setValue(_ value: String?, source: Int64, key: String) {
        let query = baseQuery(account(source, key))
        SecItemDelete(query as CFDictionary)
        guard let value else { return }
        var attributes = query
        attributes[kSecValueData as String] = Data(value.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    public func removeAll(source: Int64) {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        query[kSecReturnAttributes as String] = true
        var items: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &items) == errSecSuccess,
              let rows = items as? [[String: Any]] else { return }
        for row in rows {
            if let account = row[kSecAttrAccount as String] as? String, account.hasPrefix("\(source)|") {
                SecItemDelete(baseQuery(account) as CFDictionary)
            }
        }
    }

    private func account(_ source: Int64, _ key: String) -> String {
        "\(source)|\(key)"
    }

    private func baseQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}

/// Secrets in memory, for tests and previews.
public final class InMemoryShimSecrets: ShimSecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]

    public init() {}

    public func value(source: Int64, key: String) -> String? {
        lock.withLock { values["\(source)|\(key)"] }
    }

    public func setValue(_ value: String?, source: Int64, key: String) {
        lock.withLock { values["\(source)|\(key)"] = value }
    }

    public func removeAll(source: Int64) {
        lock.withLock { values = values.filter { !$0.key.hasPrefix("\(source)|") } }
    }
}
