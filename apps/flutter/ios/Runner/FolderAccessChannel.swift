import Flutter
import UIKit
import UniformTypeIdentifiers

/// Picked folders outside the app's sandbox (iCloud Drive, other file providers) for automatic backups and folder
/// sync (Dart `FilePickerBackupFiles.pickFolder` / `withFolder`, channel `app.yorin/folder_access`).
///
/// As the native app (`AutomaticBackups.setFolder`, `SyncController.setFolder`): the picked folder is kept as a
/// security-scoped bookmark, so access survives relaunches, and every use resolves it and brackets the work with
/// `start/stopAccessingSecurityScopedResource`. The bookmarks are stored here by the folder's path (the Dart side
/// keeps only the path).
final class FolderAccessChannel: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  static var shared: FolderAccessChannel?

  static let bookmarksKey = "yorin.folderBookmarks"
  private let channel: FlutterMethodChannel
  private var pending: FlutterResult?
  /// Folders being used, by token, until Dart closes them.
  private var open: [Int: URL] = [:]
  private var nextToken = 1

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "app.yorin/folder_access", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any]
    switch call.method {
    case "pick":
      pick(result: result)
    case "open":
      guard let path = arguments?["path"] as? String else {
        result(FlutterError(code: "args", message: "path missing", details: nil))
        return
      }
      result(openFolder(path: path))
    case "close":
      if let token = arguments?["token"] as? Int, let url = open.removeValue(forKey: token) {
        url.stopAccessingSecurityScopedResource()
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: Picking

  private func pick(result: @escaping FlutterResult) {
    if let previous = pending {
      previous(nil)
    }
    pending = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
    picker.delegate = self
    picker.presentationController?.delegate = self
    picker.allowsMultipleSelection = false
    var top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?
      .rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    guard let top else {
      pending = nil
      result(FlutterError(code: "no_window", message: "Nothing to present the folder picker from.", details: nil))
      return
    }
    top.present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let result = pending else { return }
    pending = nil
    guard let url = urls.first else {
      result(nil)
      return
    }
    do {
      try remember(url)
      result(url.path)
    } catch {
      result(FlutterError(code: "bookmark", message: error.localizedDescription, details: nil))
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pending?(nil)
    pending = nil
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    pending?(nil)
    pending = nil
  }

  // MARK: Bookmarks

  /// Saves `url`'s bookmark under its path (`setFolder`).
  private func remember(_ url: URL) throws {
    let access = url.startAccessingSecurityScopedResource()
    defer {
      if access {
        url.stopAccessingSecurityScopedResource()
      }
    }
    let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    var bookmarks = UserDefaults.standard.dictionary(forKey: Self.bookmarksKey) as? [String: Data] ?? [:]
    bookmarks[url.path] = bookmark
    UserDefaults.standard.set(bookmarks, forKey: Self.bookmarksKey)
  }

  /// Resolves the folder saved for `path` (`resolveFolder`, renewing a stale bookmark) and starts accessing it.
  /// Returns the folder's current path and a token for `close`; just the path when there is no bookmark (a folder
  /// inside the app's own container).
  private func openFolder(path: String) -> [String: Any] {
    let bookmarks = UserDefaults.standard.dictionary(forKey: Self.bookmarksKey) as? [String: Data] ?? [:]
    guard let bookmark = bookmarks[path] else { return ["path": path] }
    var stale = false
    guard let url = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
    else { return ["path": path] }
    if stale {
      // Renewed under the path Dart knows, so the next use finds it.
      let access = url.startAccessingSecurityScopedResource()
      if let renewed = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
        var all = bookmarks
        all[path] = renewed
        UserDefaults.standard.set(all, forKey: Self.bookmarksKey)
      }
      if access {
        url.stopAccessingSecurityScopedResource()
      }
    }
    guard url.startAccessingSecurityScopedResource() else { return ["path": url.path] }
    let token = nextToken
    nextToken += 1
    open[token] = url
    return ["path": url.path, "token": token]
  }
}
