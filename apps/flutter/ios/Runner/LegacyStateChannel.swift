import Flutter
import Foundation
import Security
import UserNotifications

/// What the native iOS app (apps/ios) left on this device, read once by the in-place update's importer (Dart
/// `ios_importer.dart`, channel `app.yorin/legacy_state`; docs/flutter-rewrite.md section 8).
///
/// The Flutter build ships under the same bundle id, so the native app's `UserDefaults`, Keychain items, cookies and
/// folder bookmarks are all still here; `shared_preferences` and `flutter_secure_storage` just cannot see them
/// (their keys are `flutter.`-prefixed, their Keychain items always carry a service). Everything here only reads,
/// except `resolveBookmark` (which saves the folder where `FolderAccessChannel` looks) and `removeNotifications`.
enum LegacyStateChannel {
  static func register(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "app.yorin/legacy_state", binaryMessenger: messenger).setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "defaults":
        result(defaults(suite: args["suite"] as? String))
      case "keychainItems":
        result(keychainItems(service: args["service"] as? String))
      case "resolveBookmark":
        guard let data = args["data"] as? FlutterStandardTypedData else { return result(nil) }
        result(resolveBookmark(data.data))
      case "cookies":
        result(cookies())
      case "removeNotifications":
        let ids = args["identifiers"] as? [String] ?? []
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  // MARK: UserDefaults

  /// The app's own `UserDefaults` domain (or the suite [suite]), without the Flutter plugin's `flutter.` keys and
  /// without the global domain. Values are made codec-safe: `Data` as `{"$data": bytes}`, `Date` as
  /// `{"$date": seconds since 1970}`.
  private static func defaults(suite: String?) -> [String: Any] {
    guard let name = suite ?? Bundle.main.bundleIdentifier,
          let domain = UserDefaults.standard.persistentDomain(forName: name) else { return [:] }
    var out: [String: Any] = [:]
    for (key, value) in domain where !key.hasPrefix("flutter.") {
      if let safe = sanitize(value) {
        out[key] = safe
      }
    }
    return out
  }

  private static func sanitize(_ value: Any) -> Any? {
    switch value {
    case let data as Data:
      return ["$data": FlutterStandardTypedData(bytes: data)]
    case let date as Date:
      return ["$date": date.timeIntervalSince1970]
    case let number as NSNumber:
      return number
    case let string as String:
      return string
    case let array as [Any]:
      return array.compactMap(sanitize)
    case let dictionary as [String: Any]:
      return dictionary.compactMapValues(sanitize)
    default:
      return nil
    }
  }

  // MARK: Keychain

  /// Generic passwords of service [service], or with no service at all when nil (App/Tracking/Keychain.swift keys
  /// items by account only). Each as `{account, value}` with the value as UTF-8 text; the originals stay.
  private static func keychainItems(service: String?) -> [[String: String]] {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecReturnAttributes as String: true,
      kSecMatchLimit as String: kSecMatchLimitAll,
    ]
    if let service {
      query[kSecAttrService as String] = service
    }
    var found: AnyObject?
    guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess,
          let items = found as? [[String: Any]] else { return [] }
    var out: [[String: String]] = []
    for attributes in items {
      guard let account = attributes[kSecAttrAccount as String] as? String else { continue }
      let itemService = attributes[kSecAttrService as String] as? String ?? ""
      if service == nil, !itemService.isEmpty { continue }
      let read: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrAccount as String: account,
        kSecAttrService as String: itemService,
        kSecReturnData as String: true,
        kSecMatchLimit as String: kSecMatchLimitOne,
      ]
      var data: AnyObject?
      guard SecItemCopyMatching(read as CFDictionary, &data) == errSecSuccess,
            let bytes = data as? Data, let text = String(data: bytes, encoding: .utf8) else { continue }
      out.append(["account": account, "value": text])
    }
    return out
  }

  // MARK: Folders

  /// Resolves a native security-scoped bookmark (`backup_folder_bookmark`, `sync_folder_bookmark`) and saves a fresh
  /// one under the folder's path in `FolderAccessChannel`'s dictionary, so the Dart side only needs the path.
  private static func resolveBookmark(_ bookmark: Data) -> String? {
    var stale = false
    guard let url = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
    else { return nil }
    let access = url.startAccessingSecurityScopedResource()
    defer {
      if access {
        url.stopAccessingSecurityScopedResource()
      }
    }
    let fresh = (try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)) ?? bookmark
    let key = FolderAccessChannel.bookmarksKey
    var bookmarks = UserDefaults.standard.dictionary(forKey: key) as? [String: Data] ?? [:]
    bookmarks[url.path] = fresh
    UserDefaults.standard.set(bookmarks, forKey: key)
    return url.path
  }

  // MARK: Cookies

  /// `HTTPCookieStorage.shared` (the native sources' and novel downloads' jar) in Dart `StoredCookie` JSON.
  private static func cookies() -> [[String: Any]] {
    (HTTPCookieStorage.shared.cookies ?? []).map { cookie in
      var json: [String: Any] = [
        "name": cookie.name,
        "value": cookie.value,
        "domain": cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain,
        "hostOnly": !cookie.domain.hasPrefix("."),
        "path": cookie.path.isEmpty ? "/" : cookie.path,
        "secure": cookie.isSecure,
        "httpOnly": cookie.isHTTPOnly,
      ]
      if let expires = cookie.expiresDate {
        json["expires"] = Int64(expires.timeIntervalSince1970 * 1000)
      }
      return json
    }
  }
}
