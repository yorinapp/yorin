import CoreSpotlight
import Flutter
import UIKit
import UniformTypeIdentifiers

class SceneDelegate: FlutterSceneDelegate {

}

/// Settings › Sync › Continuity (Dart `continuity.dart`, channel `app.yorin/continuity`), as the native app's
/// `SpotlightIndexer` and `Handoff`:
/// - `index {items}`, `delete {ids}`, `deleteDomain`: the library in Spotlight (CoreSpotlight needs no entitlement).
/// - `setActivity {type, title, userInfo, requiredKeys, webpageURL, targetContentIdentifier}` or nil: the Handoff
///   activity the details page and the reader advertise.
/// - `ready`: Dart is listening; answers what arrived before (a Spotlight result or Handoff that launched the app).
/// Incoming, as `continue {type, identifier | userInfo}`: a Spotlight result (`type` = `spotlight`) or a handed-off
/// manga or chapter (`app.yorin.reader.manga`, `.chapter`, both in Info.plist `NSUserActivityTypes`).
final class ContinuityChannel: NSObject, FlutterSceneLifeCycleDelegate {
  static var shared: ContinuityChannel?

  static let mangaType = "app.yorin.reader.manga"
  static let chapterType = "app.yorin.reader.chapter"

  private let channel: FlutterMethodChannel
  private var activity: NSUserActivity?
  private var ready = false
  private var pending: [[String: Any]] = []

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "app.yorin/continuity", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(nil) }
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "ready":
        self.ready = true
        let waiting = self.pending
        self.pending = []
        result(waiting)
      case "setActivity":
        self.setActivity(call.arguments as? [String: Any])
        result(nil)
      case "index":
        self.index(args["items"] as? [[String: Any]] ?? [], result: result)
      case "delete":
        let ids = args["ids"] as? [String] ?? []
        CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: ids) { _ in
          DispatchQueue.main.async { result(nil) }
        }
      case "deleteDomain":
        let domain = args["domain"] as? String ?? "library"
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in
          DispatchQueue.main.async { result(nil) }
        }
      case "available":
        result(CSSearchableIndex.isIndexingAvailable())
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  // MARK: Incoming

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    var handled = false
    for activity in connectionOptions?.userActivities ?? [] where receive(activity) {
      handled = true
    }
    return handled
  }

  func scene(_ scene: UIScene, continue userActivity: NSUserActivity) -> Bool {
    receive(userActivity)
  }

  /// Hands a Spotlight result or a Handoff to Dart, or keeps it until Dart is ready. False for other activities.
  @discardableResult
  func receive(_ activity: NSUserActivity) -> Bool {
    guard let payload = Self.payload(activity) else { return false }
    if ready {
      channel.invokeMethod("continue", arguments: payload)
    } else {
      pending.append(payload)
    }
    return true
  }

  static func payload(_ activity: NSUserActivity) -> [String: Any]? {
    if activity.activityType == CSSearchableItemActionType {
      guard let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return nil }
      return ["type": "spotlight", "identifier": identifier]
    }
    guard activity.activityType == mangaType || activity.activityType == chapterType else { return nil }
    var info: [String: Any] = [:]
    for (key, value) in activity.userInfo ?? [:] {
      guard let key = key as? String else { continue }
      if let text = value as? String {
        info[key] = text
      } else if let number = value as? NSNumber {
        info[key] = number
      }
    }
    return ["type": activity.activityType, "userInfo": info]
  }

  // MARK: Handoff

  private func setActivity(_ args: [String: Any]?) {
    guard let args, let type = args["type"] as? String else {
      activity?.invalidate()
      activity = nil
      return
    }
    let next = activity?.activityType == type ? activity! : NSUserActivity(activityType: type)
    if next !== activity {
      activity?.invalidate()
    }
    next.title = args["title"] as? String
    next.isEligibleForHandoff = true
    next.isEligibleForSearch = false
    next.webpageURL = (args["webpageURL"] as? String).flatMap(URL.init(string:))
    next.targetContentIdentifier = args["targetContentIdentifier"] as? String
    next.userInfo = args["userInfo"] as? [String: Any] ?? [:]
    next.requiredUserInfoKeys = Set(args["requiredKeys"] as? [String] ?? [])
    next.needsSave = true
    activity = next
    // The key window's root view controller owns it, as SwiftUI's `.userActivity` does for its view.
    let window = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
    window?.rootViewController?.userActivity = next
    next.becomeCurrent()
  }

  // MARK: Spotlight

  private func index(_ items: [[String: Any]], result: @escaping FlutterResult) {
    guard CSSearchableIndex.isIndexingAvailable() else { return result(false) }
    DispatchQueue.global(qos: .utility).async {
      let searchable = items.compactMap(Self.item)
      CSSearchableIndex.default().indexSearchableItems(searchable) { error in
        DispatchQueue.main.async { result(error == nil) }
      }
    }
  }

  private static func item(_ map: [String: Any]) -> CSSearchableItem? {
    guard let identifier = map["id"] as? String, let title = map["title"] as? String else { return nil }
    let attributes = CSSearchableItemAttributeSet(contentType: .content)
    attributes.title = title
    attributes.displayName = title
    attributes.contentDescription = map["description"] as? String
    attributes.creator = map["creator"] as? String
    attributes.artist = map["artist"] as? String
    attributes.alternateNames = map["alternateNames"] as? [String]
    attributes.keywords = map["keywords"] as? [String]
    if let text = map["thumbnailURL"] as? String, let url = URL(string: text),
       let image = fetchImage(url, headers: map["thumbnailHeaders"] as? [String: String] ?? [:]) {
      // A small JPEG of the cover (the native app's `SpotlightIndexer.thumbnail`).
      let thumbnail = image.preparingThumbnail(of: CGSize(width: 120, height: 180)) ?? image
      attributes.thumbnailData = thumbnail.jpegData(compressionQuality: 0.7)
    }
    let item = CSSearchableItem(
      uniqueIdentifier: identifier,
      domainIdentifier: map["domain"] as? String ?? "library",
      attributeSet: attributes
    )
    item.expirationDate = .distantFuture
    return item
  }

  /// The cover with the source's headers (a referer, a cookie), from the URL cache when it is there. Runs on the
  /// indexing queue, never the main thread.
  private static func fetchImage(_ url: URL, headers: [String: String]) -> UIImage? {
    var request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 20)
    for (key, value) in headers {
      request.setValue(value, forHTTPHeaderField: key)
    }
    let done = DispatchSemaphore(value: 0)
    var image: UIImage?
    URLSession.shared.dataTask(with: request) { data, response, _ in
      if let data, (response as? HTTPURLResponse).map({ (200 ..< 300).contains($0.statusCode) }) ?? true {
        image = UIImage(data: data)
      }
      done.signal()
    }.resume()
    _ = done.wait(timeout: .now() + 25)
    return image
  }
}
