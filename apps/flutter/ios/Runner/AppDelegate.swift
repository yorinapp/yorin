import AppIntents
import AuthenticationServices
import AVFoundation
import AVKit
import Flutter
import MediaPlayer
import Network
import Photos
import UIKit
import UserNotifications
import VisionKit
import WebKit
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // A write to a connection the other side closed sends SIGPIPE to the whole process on iOS, and its default action
    // ends the app without a crash report. Ignored, the write fails with EPIPE, which every caller handles (native
    // `TachiyomiApp`, crash fix 73def4f6b).
    signal(SIGPIPE, SIG_IGN)
    // Notifications show as banners while the app is open (flutter_local_notifications, iOS `willPresent`).
    UNUserNotificationCenter.current().delegate = self
    // Background library updates with the native app's task ids (Info.plist BGTaskSchedulerPermittedIdentifiers);
    // the background isolate gets the plugins too.
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    WorkmanagerPlugin.registerPeriodicTask(withIdentifier: "app.yorin.ios.libraryUpdate", frequency: nil)
    WorkmanagerPlugin.registerBGProcessingTask(withIdentifier: "app.yorin.ios.libraryUpdateFull")
    // The overnight Up next downloads (Dart `queueDownloadsTask`, iOS `QueueDownloads.taskID`).
    WorkmanagerPlugin.registerBGProcessingTask(withIdentifier: "app.yorin.ios.queueDownloads")
    // Video keeps its sound with the silent switch on and plays on in the background (UIBackgroundModes audio).
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    SearchReturnKey.install()
    // Video downloads on background sessions: recreated at launch so the system can hand finished transfers over.
    BackgroundDownloadChannel.resume()
    // The torrent engine reaches the app only if something references it (YorinTorrentKeep.h); Dart opens it.
    TorrentEngineKeep.list = yorin_torrent_keep_list()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// The system relaunched the app for a finished background transfer (video downloads).
  override func application(
    _ application: UIApplication,
    handleEventsForBackgroundURLSession identifier: String,
    completionHandler: @escaping () -> Void
  ) {
    if BackgroundDownloadChannel.owns(identifier) {
      BackgroundDownloadChannel.shared.handleBackgroundEvents(identifier: identifier, completion: completionHandler)
    } else {
      super.application(application, handleEventsForBackgroundURLSession: identifier, completionHandler: completionHandler)
    }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "YorinRunnerChannels") {
      RunnerChannels.register(messenger: registrar.messenger())
      // Discord Rich Presence (Dart `discord_center.dart`); answers "not in this build" without the Social SDK.
      DiscordChannel.register(messenger: registrar.messenger())
      // What the native iOS app left (the in-place update's one-time import, Dart `ios_importer.dart`).
      LegacyStateChannel.register(messenger: registrar.messenger())
      // Video downloads on background sessions (Dart `BackgroundMediaDownloadEngine`).
      BackgroundDownloadChannel.register(messenger: registrar.messenger())
      // Spotlight and Handoff (Dart `continuity.dart`); it also hears the scene's continued activities.
      let continuity = ContinuityChannel(messenger: registrar.messenger())
      ContinuityChannel.shared = continuity
      registrar.addSceneDelegate(continuity)
      // Siri and Shortcuts (`ReaderShortcuts` below, Dart `app_intents_channel.dart`).
      AppIntentsBridge.channel = FlutterMethodChannel(name: "app.yorin/app_intents", binaryMessenger: registrar.messenger())
      // The player's AirPlay button (Dart `PlayerAirPlayButton`).
      registrar.register(AirPlayButtonFactory(), withId: "yorin/airplay_button")
    }
  }
}

/// iOS search bars grey out the Search key while the field is empty (UISearchBar's `enablesReturnKeyAutomatically`).
/// Flutter's text view always leaves it off, so a Dart field with `TextInputAction.search` gets it here.
enum SearchReturnKey {
  static func install() {
    guard let cls = NSClassFromString("FlutterTextInputView"),
          let method = class_getInstanceMethod(cls, NSSelectorFromString("enablesReturnKeyAutomatically"))
    else { return }
    let getter: @convention(block) (NSObject) -> Bool = { view in
      (view.value(forKey: "returnKeyType") as? Int) == UIReturnKeyType.search.rawValue
    }
    method_setImplementation(method, imp_implementationWithBlock(getter))
  }
}

/// Small device questions the Dart side asks (torrent streaming's probes, `torrent_probes.dart`).
enum RunnerChannels {
  static func register(messenger: FlutterBinaryMessenger) {
    // Free space for the torrent cache and downloads.
    FlutterMethodChannel(name: "app.yorin/storage", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard call.method == "freeBytes" else { return result(FlutterMethodNotImplemented) }
      let home = URL(fileURLWithPath: NSHomeDirectory())
      let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
      if let bytes = values?.volumeAvailableCapacityForImportantUsage {
        result(NSNumber(value: bytes))
      } else {
        result(nil)
      }
    }
    // The cookies of the Novel Updates / NovelList login page (Dart `ChannelNovelWebCookies`, iOS
    // `NovelSiteAccount.cookieHeader` and `clearCookies`): `webview_flutter` has no cookie reader, and the sessions
    // are HttpOnly cookies that `document.cookie` cannot see.
    FlutterMethodChannel(name: "app.yorin/web_cookies", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard let arguments = call.arguments as? [String: Any], let host = arguments["host"] as? String else {
        return result(FlutterMethodNotImplemented)
      }
      let store = WKWebsiteDataStore.default().httpCookieStore
      func matching(_ cookies: [HTTPCookie]) -> [HTTPCookie] {
        cookies.filter {
          let domain = $0.domain.hasPrefix(".") ? String($0.domain.dropFirst()) : $0.domain
          return domain == host || domain.hasSuffix("." + host)
        }
      }
      switch call.method {
      case "header":
        store.getAllCookies { cookies in
          let found = matching(cookies)
          result(found.isEmpty ? nil : found.map { "\($0.name)=\($0.value)" }.joined(separator: "; "))
        }
      case "clear":
        store.getAllCookies { cookies in
          let group = DispatchGroup()
          for cookie in matching(cookies) {
            group.enter()
            store.delete(cookie) { group.leave() }
          }
          group.notify(queue: .main) { result(nil) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    // `yorin/platform` `cookies` (Android's `CookieManager.getCookie`): the WebView's cookies for a URL as a `Cookie`
    // header value, HttpOnly ones such as `cf_clearance` included (Dart `platformCookieReader`, the hidden check).
    FlutterMethodChannel(name: "yorin/platform", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard call.method == "cookies" else { return result(FlutterMethodNotImplemented) }
      guard let text = (call.arguments as? [String: Any])?["url"] as? String, let url = URL(string: text),
            let host = url.host?.lowercased()
      else { return result(nil) }
      WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
        let found = cookies.filter {
          let domain = ($0.domain.hasPrefix(".") ? String($0.domain.dropFirst()) : $0.domain).lowercased()
          return host == domain || host.hasSuffix("." + domain)
        }
        result(found.isEmpty ? nil : found.map { "\($0.name)=\($0.value)" }.joined(separator: "; "))
      }
    }
    // The network interfaces a VPN scopes traffic to (`__SCOPED__` of the system proxy settings).
    FlutterMethodChannel(name: "app.yorin/vpn", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard call.method == "scopedInterfaces" else { return result(FlutterMethodNotImplemented) }
      guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any],
            let scoped = settings["__SCOPED__"] as? [String: Any]
      else { return result([String]()) }
      result(Array(scoped.keys))
    }
    // Books › Open in another app (Dart `DocumentOpenInOpener`, iOS `OpenInAnotherApp`): the system "Open in…" menu.
    BooksOpenIn.register(messenger: messenger)
    // Read aloud pauses when a call or another app interrupts the audio session (Dart `FlutterTtsNovelEngine`, iOS
    // `NovelSpeaker`'s `AVAudioSession.interruptionNotification` observer).
    AudioInterruptions.register(messenger: messenger)
    // The book reader's text menu: "Highlight" and "Read aloud from here" (Dart `NovelSelectionMenu`).
    NovelSelectionMenu.register(messenger: messenger)
    // The reader's "Save to Photos" (Dart `ChannelReaderPhotos`): a page's bytes as a new photo, asking for add-only
    // access as iOS `PhotoSaver` does.
    FlutterMethodChannel(name: "app.yorin/photos", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard call.method == "save", let data = (call.arguments as? FlutterStandardTypedData)?.data else {
        return result(FlutterMethodNotImplemented)
      }
      PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
        // iOS `ImageExport.ExportError.photosDenied`'s message, and the library's own error, for the reader's toast.
        guard status == .authorized || status == .limited else {
          return DispatchQueue.main.async {
            result(FlutterError(code: "denied", message: "Allow adding photos in Settings to save images.", details: nil))
          }
        }
        PHPhotoLibrary.shared().performChanges({
          PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
        }) { saved, error in
          DispatchQueue.main.async {
            if saved {
              result(true)
            } else {
              result(FlutterError(code: "save", message: error?.localizedDescription, details: nil))
            }
          }
        }
      }
    }
    // Settings > Accessibility > Display & Text Size > Differentiate Without Colour (Dart
    // `differentiateWithoutColorProvider`), which Flutter's MediaQuery does not report.
    FlutterMethodChannel(name: "app.yorin/accessibility", binaryMessenger: messenger).setMethodCallHandler { call, result in
      switch call.method {
      case "differentiateWithoutColor": result(UIAccessibility.shouldDifferentiateWithoutColor)
      // Reduce Transparency (Dart `ReduceTransparency`): the reader's glass turns solid.
      case "reduceTransparency": result(UIAccessibility.isReduceTransparencyEnabled)
      default: result(FlutterMethodNotImplemented)
      }
    }
    // The side the reader's screen is held on (Dart `PluginReaderPlatform`), for "Locked landscape" and "Locked to
    // current", which keep that side as iOS `ReaderOrientation.mask(current:isPad:)` does.
    FlutterMethodChannel(name: "app.yorin/orientation", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard call.method == "current" else { return result(FlutterMethodNotImplemented) }
      let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
      switch scene?.interfaceOrientation {
      case .portrait: result("portraitUp")
      case .portraitUpsideDown: result("portraitDown")
      case .landscapeLeft: result("landscapeLeft")
      case .landscapeRight: result("landscapeRight")
      default: result(nil)
      }
    }
    // SF Symbols CupertinoIcons lacks (Dart `SfSymbols`): a black template PNG at the screen scale, tinted in Dart.
    FlutterMethodChannel(name: "app.yorin/symbols", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard call.method == "render", let args = call.arguments as? [String: Any], let name = args["name"] as? String
      else { return result(FlutterMethodNotImplemented) }
      let size = CGFloat((args["size"] as? NSNumber)?.doubleValue ?? 17)
      let scale = CGFloat((args["scale"] as? NSNumber)?.doubleValue ?? Double(UIScreen.main.scale))
      let weight = UIImage.SymbolWeight(rawValue: (args["weight"] as? NSNumber)?.intValue ?? 4) ?? .regular
      let config = UIImage.SymbolConfiguration(pointSize: size, weight: weight)
      guard let symbol = UIImage(systemName: name, withConfiguration: config)?.withTintColor(.black, renderingMode: .alwaysOriginal)
      else { return result(nil) }
      let format = UIGraphicsImageRendererFormat()
      format.scale = scale
      format.opaque = false
      let image = UIGraphicsImageRenderer(size: symbol.size, format: format).image { _ in
        symbol.draw(in: CGRect(origin: .zero, size: symbol.size))
      }
      guard let png = image.pngData() else { return result(nil) }
      result([
        "png": FlutterStandardTypedData(bytes: png),
        "width": NSNumber(value: Double(symbol.size.width)),
        "height": NSNumber(value: Double(symbol.size.height)),
      ])
    }
    PlayerBackgroundChannel.shared = PlayerBackgroundChannel(messenger: messenger)
    // The reader's "Select text" (Dart `showLiveText`, iOS `ReaderLiveTextView`): VisionKit Live Text on one page.
    LiveTextChannel.shared = LiveTextChannel(messenger: messenger)
    // Picture in Picture: libmpv's frames cannot go into a PiP window, so the stream is handed to an AVPlayer.
    PlayerPipChannel.shared = PlayerPipChannel(messenger: messenger)
    BonjourChannel.shared = BonjourChannel(messenger: messenger)
    // Backup and sync folders outside the sandbox (iCloud Drive), kept as security-scoped bookmarks.
    FolderAccessChannel.shared = FolderAccessChannel(messenger: messenger)
    // Yorin account and tracker sign-in in an in-app browser sheet (Dart `channelWebAuthenticate`).
    WebAuthChannel.shared = WebAuthChannel(messenger: messenger)
    // Settings › Appearance › App icon (Dart `ChannelAppIconPort`); the sets are in Assets.xcassets.
    FlutterMethodChannel(name: "app.yorin/app_icon", binaryMessenger: messenger).setMethodCallHandler { call, result in
      switch call.method {
      case "supported":
        result(UIApplication.shared.supportsAlternateIcons)
      case "current":
        result(UIApplication.shared.alternateIconName)
      case "set":
        let name = (call.arguments as? [String: Any])?["name"] as? String
        UIApplication.shared.setAlternateIconName(name) { error in
          if let error {
            result(FlutterError(code: "icon", message: error.localizedDescription, details: nil))
          } else {
            result(nil)
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// Now Playing and the lock-screen controls (Dart `ChannelBackgroundPlayback`, channel `yorin/player_background`).
final class PlayerBackgroundChannel {
  static var shared: PlayerBackgroundChannel?

  private let channel: FlutterMethodChannel
  private var targets: [(MPRemoteCommand, Any)] = []
  private var artworkUrl: String?
  private var artwork: MPMediaItemArtwork?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "yorin/player_background", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(nil) }
      switch call.method {
      case "start":
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        self.installCommands()
        result(nil)
      case "update":
        self.update(call.arguments as? [String: Any] ?? [:])
        result(nil)
      case "stop":
        self.removeCommands()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        self.artwork = nil
        self.artworkUrl = nil
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func send(_ name: String) {
    channel.invokeMethod("command", arguments: ["name": name])
  }

  private func installCommands() {
    guard targets.isEmpty else { return }
    let center = MPRemoteCommandCenter.shared()
    func add(_ command: MPRemoteCommand, _ name: String) {
      command.isEnabled = true
      let target = command.addTarget { [weak self] _ in
        self?.send(name)
        return .success
      }
      targets.append((command, target))
    }
    add(center.playCommand, "play")
    add(center.pauseCommand, "pause")
    add(center.togglePlayPauseCommand, "toggle")
    add(center.nextTrackCommand, "next")
    add(center.previousTrackCommand, "previous")
    center.skipForwardCommand.preferredIntervals = [10]
    center.skipBackwardCommand.preferredIntervals = [10]
    add(center.skipForwardCommand, "seekForward")
    add(center.skipBackwardCommand, "seekBack")
    center.changePlaybackPositionCommand.isEnabled = true
    let seek = center.changePlaybackPositionCommand.addTarget { [weak self] event in
      guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
      self?.channel.invokeMethod("seek", arguments: ["positionMs": Int(event.positionTime * 1000)])
      return .success
    }
    targets.append((center.changePlaybackPositionCommand, seek))
  }

  private func removeCommands() {
    for (command, target) in targets {
      command.removeTarget(target)
    }
    targets.removeAll()
  }

  private func update(_ args: [String: Any]) {
    let playing = args["playing"] as? Bool ?? false
    let rate = (args["rate"] as? NSNumber)?.doubleValue ?? 1
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: args["title"] as? String ?? "",
      MPMediaItemPropertyArtist: args["subtitle"] as? String ?? "",
      MPMediaItemPropertyPlaybackDuration: ((args["durationMs"] as? NSNumber)?.doubleValue ?? 0) / 1000,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: ((args["positionMs"] as? NSNumber)?.doubleValue ?? 0) / 1000,
      MPNowPlayingInfoPropertyPlaybackRate: playing ? rate : 0,
      MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
    ]
    let url = args["artworkUrl"] as? String
    if url != artworkUrl {
      artworkUrl = url
      artwork = nil
      if let url, let link = URL(string: url) {
        URLSession.shared.dataTask(with: link) { [weak self] data, _, _ in
          guard let data, let image = UIImage(data: data) else { return }
          DispatchQueue.main.async {
            guard let self, self.artworkUrl == url else { return }
            self.artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            var current = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
            current[MPMediaItemPropertyArtwork] = self.artwork
            MPNowPlayingInfoCenter.default().nowPlayingInfo = current
          }
        }.resume()
      }
    }
    if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
  }
}

/// Picture in Picture (Dart `ChannelPictureInPicture`, channel `yorin/player_pip`). mpv draws into a Flutter texture,
/// which AVPictureInPictureController cannot show, so `enter` opens the same URL (with its headers) in an AVPlayer at
/// mpv's position, in a hidden AVPlayerLayer, and starts PiP once the item is ready. It answers false when AVPlayer
/// cannot open the stream (an MKV, say). `changed {active: true, handOff: true}` tells Dart to pause mpv;
/// `changed {active: false, positionMs}` hands the position back when the window closes.
final class PlayerPipChannel: NSObject, AVPictureInPictureControllerDelegate {
  static var shared: PlayerPipChannel?

  private let channel: FlutterMethodChannel
  private var player: AVPlayer?
  private var layer: AVPlayerLayer?
  private var host: UIView?
  private var pip: AVPictureInPictureController?
  private var statusObservation: NSKeyValueObservation?
  private var possibleObservation: NSKeyValueObservation?
  private var pending: FlutterResult?
  private var automatic = false

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "yorin/player_pip", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(nil) }
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "isAvailable":
        result(AVPictureInPictureController.isPictureInPictureSupported())
      case "setAutomatic":
        // Automatic PiP from inline playback needs an AVPlayer already playing, which mpv is not; the flag is kept
        // for a hand-off controller, and Dart's lifecycle fallback calls `enter` when the app goes inactive.
        self.automatic = args["on"] as? Bool ?? false
        result(nil)
      case "enter":
        self.enter(args, result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func answer(_ value: Bool) {
    let result = pending
    pending = nil
    result?(value)
  }

  private func enter(_ args: [String: Any], _ result: @escaping FlutterResult) {
    guard AVPictureInPictureController.isPictureInPictureSupported(),
          let text = args["url"] as? String, let url = URL(string: text)
    else { return result(false) }
    teardown()
    answer(false)
    let headers = (args["headers"] as? [String: String]) ?? [:]
    let asset = AVURLAsset(url: url, options: headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers])
    let item = AVPlayerItem(asset: asset)
    let player = AVPlayer(playerItem: item)
    let ms = (args["positionMs"] as? NSNumber)?.int64Value ?? 0
    if ms > 0 {
      player.seek(to: CMTime(value: ms, timescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    let layer = AVPlayerLayer(player: player)
    let host = UIView(frame: CGRect(x: 0, y: 0, width: 16, height: 9))
    host.alpha = 0.01
    host.isUserInteractionEnabled = false
    host.layer.addSublayer(layer)
    layer.frame = host.bounds
    let window = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
    guard let root = window?.rootViewController?.view,
          let controller = AVPictureInPictureController(playerLayer: layer)
    else { return result(false) }
    root.addSubview(host)
    controller.delegate = self
    self.player = player
    self.layer = layer
    self.host = host
    self.pip = controller
    pending = result
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    try? AVAudioSession.sharedInstance().setActive(true)
    // Wait until AVPlayer proves it can open the stream, then until PiP is possible, then start it.
    statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
      DispatchQueue.main.async {
        guard let self, self.player?.currentItem === item else { return }
        switch item.status {
        case .readyToPlay:
          self.statusObservation = nil
          self.startWhenPossible()
        case .failed:
          self.statusObservation = nil
          self.teardown()
          self.answer(false)
        default:
          break
        }
      }
    }
  }

  private func startWhenPossible() {
    guard let controller = pip else { return answer(false) }
    possibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] c, _ in
      DispatchQueue.main.async {
        guard let self, c === self.pip, c.isPictureInPicturePossible else { return }
        self.possibleObservation = nil
        self.player?.play()
        c.startPictureInPicture()
        self.answer(true)
      }
    }
  }

  private func teardown() {
    statusObservation = nil
    possibleObservation = nil
    player?.pause()
    layer?.removeFromSuperlayer()
    host?.removeFromSuperview()
    player = nil
    layer = nil
    host = nil
    pip = nil
  }

  private func positionMs() -> Int {
    let seconds = player?.currentTime().seconds ?? 0
    return seconds.isFinite ? Int(seconds * 1000) : 0
  }

  // MARK: AVPictureInPictureControllerDelegate

  func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
    channel.invokeMethod("changed", arguments: ["active": true, "handOff": true])
  }

  func pictureInPictureController(
    _ controller: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
  ) {
    completionHandler(true)
  }

  func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
    let ms = positionMs()
    teardown()
    // Dart seeks mpv to ms and resumes it when the app is in front.
    channel.invokeMethod("changed", arguments: ["active": false, "positionMs": ms])
  }

  func pictureInPictureController(
    _ controller: AVPictureInPictureController,
    failedToStartPictureInPictureWithError error: Error
  ) {
    teardown()
    answer(false)
    channel.invokeMethod("changed", arguments: ["active": false])
  }
}

/// Yorin servers on the local network (Dart `ChannelYorinDiscovery`, channel `app.yorin/bonjour`), as iOS
/// `YorinServerDiscovery`.
final class BonjourChannel {
  static var shared: BonjourChannel?

  private let channel: FlutterMethodChannel
  private var browser: NWBrowser?
  private var endpoints: [String: NWEndpoint] = [:]

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "app.yorin/bonjour", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(nil) }
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "browse":
        self.browse(type: args["type"] as? String ?? "_yorin._tcp")
        result(nil)
      case "stopBrowse":
        self.browser?.cancel()
        self.browser = nil
        result(nil)
      case "resolve":
        let name = args["name"] as? String ?? ""
        let endpoint = self.endpoints[name]
          ?? NWEndpoint.service(name: name, type: args["type"] as? String ?? "_yorin._tcp", domain: "local.", interface: nil)
        BonjourChannel.address(of: endpoint) { address in
          DispatchQueue.main.async { result(address) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func browse(type: String) {
    browser?.cancel()
    let browser = NWBrowser(for: .bonjour(type: type, domain: nil), using: NWParameters())
    browser.browseResultsChangedHandler = { [weak self] results, _ in
      var found: [String: NWEndpoint] = [:]
      for result in results {
        if case let .service(name, _, _, _) = result.endpoint { found[name] = result.endpoint }
      }
      DispatchQueue.main.async {
        guard let self else { return }
        self.endpoints = found
        let names = found.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        self.channel.invokeMethod("found", arguments: names)
      }
    }
    browser.start(queue: .main)
    self.browser = browser
  }

  /// Connects once over IPv4 and answers `http://ip:port` (iOS `YorinServerDiscovery.address(of:)`).
  static func address(of endpoint: NWEndpoint, completion: @escaping (String?) -> Void) {
    let parameters = NWParameters.tcp
    (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
    let connection = NWConnection(to: endpoint, using: parameters)
    let lock = NSLock()
    var done = false
    let finish: (String?) -> Void = { value in
      lock.lock()
      let first = !done
      done = true
      lock.unlock()
      guard first else { return }
      connection.cancel()
      completion(value)
    }
    connection.stateUpdateHandler = { state in
      switch state {
      case .ready:
        if case let .hostPort(host, port)? = connection.currentPath?.remoteEndpoint {
          let text = "\(host)".split(separator: "%").first.map(String.init) ?? "\(host)"
          finish("http://\(text):\(port.rawValue)")
        } else {
          finish(nil)
        }
      case .failed, .cancelled:
        finish(nil)
      default:
        break
      }
    }
    connection.start(queue: .global())
    DispatchQueue.global().asyncAfter(deadline: .now() + 5) { finish(nil) }
  }
}

/// The player's AirPlay button: the system route picker, white, as iOS's player shows it (`AirPlayButton`).
final class AirPlayButtonFactory: NSObject, FlutterPlatformViewFactory {
  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    AirPlayButtonView(frame: frame)
  }
}

final class AirPlayButtonView: NSObject, FlutterPlatformView {
  private let picker: AVRoutePickerView

  init(frame: CGRect) {
    picker = AVRoutePickerView(frame: frame)
    picker.tintColor = .white
    picker.activeTintColor = .systemBlue
    picker.prioritizesVideoDevices = true
    picker.backgroundColor = .clear
    super.init()
  }

  func view() -> UIView { picker }
}

/// Sign-in in an in-app browser sheet, as the native app's `webAuthenticationSession.authenticate(using:
/// callbackURLScheme:preferredBrowserSession: .shared)` (Dart `channelWebAuthenticate`, channel `app.yorin/web_auth`).
/// The session itself catches the callback, so another app that registers the same scheme (the native Yorin app has
/// `yorin://`) never takes it. `authenticate {url, callbackScheme}` answers the callback URL, or the error `cancelled`
/// when the user closes the sheet.
final class WebAuthChannel: NSObject, ASWebAuthenticationPresentationContextProviding {
  static var shared: WebAuthChannel?

  private var session: ASWebAuthenticationSession?

  init(messenger: FlutterBinaryMessenger) {
    super.init()
    FlutterMethodChannel(name: "app.yorin/web_auth", binaryMessenger: messenger).setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "authenticate" else { return result(FlutterMethodNotImplemented) }
      let args = call.arguments as? [String: Any] ?? [:]
      guard let text = args["url"] as? String, let url = URL(string: text),
            let scheme = args["callbackScheme"] as? String
      else { return result(FlutterError(code: "arguments", message: "url and callbackScheme are needed", details: nil)) }
      self.authenticate(url: url, scheme: scheme, result: result)
    }
  }

  private func authenticate(url: URL, scheme: String, result: @escaping FlutterResult) {
    session?.cancel()
    let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { [weak self] callback, error in
      DispatchQueue.main.async {
        self?.session = nil
        if let callback {
          result(callback.absoluteString)
        } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
          result(FlutterError(code: "cancelled", message: nil, details: nil))
        } else {
          result(FlutterError(code: "failed", message: error?.localizedDescription, details: nil))
        }
      }
    }
    // `preferredBrowserSession: .shared`: the Safari cookies, so a Google or Discord login carries over.
    session.prefersEphemeralWebBrowserSession = false
    session.presentationContextProvider = self
    self.session = session
    if !session.start() {
      self.session = nil
      result(FlutterError(code: "failed", message: "The sign-in page could not open.", details: nil))
    }
  }

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow } ?? ASPresentationAnchor()
  }
}

// MARK: Live Text

/// The reader's "Select text" (iOS `ReaderLiveTextView`): the page on its own, fitted to the width and zoomable, with
/// VisionKit's `ImageAnalysisInteraction`, so its text can be selected, copied, looked up and translated. A bar on
/// top says the page and where the analysis is; Done goes back to the reader.
final class LiveTextChannel {
  static var shared: LiveTextChannel?
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "app.yorin/live_text", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "show", let args = call.arguments as? [String: Any],
            let data = (args["bytes"] as? FlutterStandardTypedData)?.data else {
        return result(FlutterMethodNotImplemented)
      }
      let title = args["title"] as? String ?? ""
      let image = UIImage(data: data)
      let controller = LiveTextViewController(image: image, title: title) { result(nil) }
      controller.modalPresentationStyle = .overFullScreen
      controller.modalTransitionStyle = .crossDissolve
      var top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
      while let presented = top?.presentedViewController { top = presented }
      guard let top else { return result(nil) }
      top.present(controller, animated: true)
    }
  }
}

final class LiveTextViewController: UIViewController {
  private let image: UIImage?
  private let pageTitle: String
  private let done: () -> Void
  private let hint = UILabel()
  private var task: Task<Void, Never>?

  init(image: UIImage?, title: String, done: @escaping () -> Void) {
    self.image = image
    pageTitle = title
    self.done = done
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder _: NSCoder) { nil }

  override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black
    overrideUserInterfaceStyle = .dark
    // The page, under the bar.
    if let image {
      let scroll = LiveTextScrollView(image: image)
      scroll.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(scroll)
      NSLayoutConstraint.activate([
        scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 70),
        scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      ])
      analyse(image, in: scroll)
    } else {
      hint.text = "The page could not be read"
    }
    // The bar: the page, the hint, and Done (iOS `.readerBar()`).
    let bar = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    bar.translatesAutoresizingMaskIntoConstraints = false
    bar.layer.cornerRadius = 24
    bar.layer.cornerCurve = .continuous
    bar.layer.borderWidth = 1
    bar.layer.borderColor = UIColor.white.withAlphaComponent(0.12).cgColor
    bar.clipsToBounds = true
    let tint = UIView()
    tint.backgroundColor = UIColor.black.withAlphaComponent(0.45)
    tint.translatesAutoresizingMaskIntoConstraints = false
    bar.contentView.addSubview(tint)
    let titleLabel = UILabel()
    titleLabel.text = pageTitle
    titleLabel.font = .preferredFont(forTextStyle: .headline)
    titleLabel.textColor = .white
    hint.font = .preferredFont(forTextStyle: .caption1)
    hint.textColor = .secondaryLabel
    hint.numberOfLines = 2
    if hint.text == nil { hint.text = "Looking for text…" }
    let labels = UIStackView(arrangedSubviews: [titleLabel, hint])
    labels.axis = .vertical
    labels.spacing = 2
    var configuration = UIButton.Configuration.borderedProminent()
    configuration.title = "Done"
    configuration.cornerStyle = .capsule
    let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in self?.close() })
    button.accessibilityHint = "Back to reading"
    button.setContentHuggingPriority(.required, for: .horizontal)
    let row = UIStackView(arrangedSubviews: [labels, button])
    row.alignment = .center
    row.spacing = 12
    row.translatesAutoresizingMaskIntoConstraints = false
    bar.contentView.addSubview(row)
    view.addSubview(bar)
    NSLayoutConstraint.activate([
      tint.leadingAnchor.constraint(equalTo: bar.contentView.leadingAnchor),
      tint.trailingAnchor.constraint(equalTo: bar.contentView.trailingAnchor),
      tint.topAnchor.constraint(equalTo: bar.contentView.topAnchor),
      tint.bottomAnchor.constraint(equalTo: bar.contentView.bottomAnchor),
      bar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
      bar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
      bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
      row.leadingAnchor.constraint(equalTo: bar.contentView.leadingAnchor, constant: 16),
      row.trailingAnchor.constraint(equalTo: bar.contentView.trailingAnchor, constant: -16),
      row.topAnchor.constraint(equalTo: bar.contentView.topAnchor, constant: 10),
      row.bottomAnchor.constraint(equalTo: bar.contentView.bottomAnchor, constant: -10),
    ])
  }

  private func analyse(_ image: UIImage, in view: LiveTextScrollView) {
    guard #available(iOS 16.0, *), ImageAnalyzer.isSupported else {
      hint.text = "Live Text isn't available on this device"
      return
    }
    hint.text = "Looking for text…"
    let interaction = ImageAnalysisInteraction()
    view.imageView.addInteraction(interaction)
    task = Task { @MainActor [weak self] in
      let analyzer = ImageAnalyzer()
      let configuration = ImageAnalyzer.Configuration([.text, .visualLookUp, .machineReadableCode])
      do {
        let analysis = try await analyzer.analyze(image, configuration: configuration)
        guard !Task.isCancelled else { return }
        interaction.analysis = analysis
        interaction.preferredInteractionTypes = .automatic
        self?.hint.text = analysis.hasResults(for: .text)
          ? "Touch and hold text to select, copy, look up or translate"
          : "No text found on this page"
      } catch {
        self?.hint.text = "The page could not be read"
      }
    }
  }

  private func close() {
    task?.cancel()
    dismiss(animated: true) { [done] in done() }
  }
}

/// A zooming scroll view holding the page at the screen's width (iOS `LiveTextScrollView`).
final class LiveTextScrollView: UIScrollView, UIScrollViewDelegate {
  let imageView: UIImageView
  private var laidOutWidth: CGFloat = 0

  init(image: UIImage) {
    imageView = UIImageView(image: image)
    super.init(frame: .zero)
    imageView.contentMode = .scaleAspectFit
    imageView.isUserInteractionEnabled = true
    addSubview(imageView)
    delegate = self
    minimumZoomScale = 1
    maximumZoomScale = 4
    showsHorizontalScrollIndicator = false
    contentInsetAdjustmentBehavior = .never
    backgroundColor = .black
  }

  @available(*, unavailable)
  required init?(coder _: NSCoder) { nil }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard bounds.width > 0, bounds.width != laidOutWidth else { return }
    laidOutWidth = bounds.width
    zoomScale = 1
    let size = imageView.image?.size ?? .zero
    let height = size.width > 0 ? bounds.width * size.height / size.width : bounds.height
    imageView.frame = CGRect(x: 0, y: 0, width: bounds.width, height: height)
    contentSize = imageView.frame.size
    centre()
  }

  func viewForZooming(in _: UIScrollView) -> UIView? { imageView }

  func scrollViewDidZoom(_: UIScrollView) { centre() }

  /// Keeps a page shorter than the screen in the middle.
  private func centre() {
    let vertical = max((bounds.height - contentSize.height) / 2, 0)
    contentInset = UIEdgeInsets(top: vertical, left: 0, bottom: vertical, right: 0)
  }
}

// MARK: Siri and Shortcuts

/// iOS `AppIntents.swift` and `HabitIntents.swift` for the Flutter app: the intents run in the app's own process,
/// ask Dart (`app_intents_channel.dart`, `AppIntentHandler`) to act, and say its answer.
@MainActor
enum AppIntentsBridge {
  static var channel: FlutterMethodChannel?
  static let notReady = "The library isn't ready yet."

  /// Runs the Dart intent [kind] (an `AppIntentKind` name) and returns what to say. Siri may launch the app for the
  /// intent, so this waits up to five seconds for the engine and the shell to be up.
  static func perform(_ kind: String) async -> String {
    for _ in 0..<50 {
      if let channel, let answer = await ask(channel, kind) { return answer }
      try? await Task.sleep(nanoseconds: 100_000_000)
    }
    return notReady
  }

  /// The answer, or nil while nothing answers on the Dart side yet.
  private static func ask(_ channel: FlutterMethodChannel, _ kind: String) async -> String? {
    await withCheckedContinuation { continuation in
      channel.invokeMethod("perform", arguments: kind) { result in
        if let result = result as? NSObject, result === FlutterMethodNotImplemented {
          continuation.resume(returning: nil)
        } else {
          continuation.resume(returning: (result as? String) ?? notReady)
        }
      }
    }
  }
}

/// "Continue reading": the reader on the most recent unfinished chapter.
@available(iOS 16.0, *)
struct ContinueReadingIntent: AppIntent {
  static let title: LocalizedStringResource = "Continue Reading"
  static let description = IntentDescription("Opens the reader on the chapter you were last reading.")
  static let openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let answer = await AppIntentsBridge.perform("continueReading")
    return .result(dialog: "\(answer)")
  }
}

/// "How many chapters did I read today", said without opening the app.
@available(iOS 16.0, *)
struct ChaptersTodayIntent: AppIntent {
  static let title: LocalizedStringResource = "Chapters Read Today"
  static let description = IntentDescription("Tells you how many chapters you've finished today.")
  static let openAppWhenRun = false

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let answer = await AppIntentsBridge.perform("chaptersToday")
    return .result(dialog: "\(answer)")
  }
}

/// "Open today": today's finished chapters.
@available(iOS 16.0, *)
struct OpenTodayIntent: AppIntent {
  static let title: LocalizedStringResource = "Open Today's Reading"
  static let description = IntentDescription("Shows the chapters you've finished today.")
  static let openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult {
    _ = await AppIntentsBridge.perform("openToday")
    return .result()
  }
}

/// "Open my latest recap": the reading recaps.
@available(iOS 16.0, *)
struct OpenRecapIntent: AppIntent {
  static let title: LocalizedStringResource = "Open Latest Recap"
  static let description = IntentDescription("Opens your weekly and monthly reading recaps.")
  static let openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult {
    _ = await AppIntentsBridge.perform("openRecap")
    return .result()
  }
}

/// "What's new in my library": the last update's chapters still unread, said aloud, and Updates.
@available(iOS 16.0, *)
struct WhatsNewIntent: AppIntent {
  static let title: LocalizedStringResource = "What's New in My Library"
  static let description = IntentDescription("Tells you which new chapters from the last library update are unread.")
  static let openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let answer = await AppIntentsBridge.perform("whatsNew")
    return .result(dialog: "\(answer)")
  }
}

/// "Update library": checks the library for new chapters and shows Updates.
@available(iOS 16.0, *)
struct UpdateLibraryIntent: AppIntent {
  static let title: LocalizedStringResource = "Update Library"
  static let description = IntentDescription("Checks your library for new chapters.")
  static let openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let answer = await AppIntentsBridge.perform("updateLibrary")
    return .result(dialog: "\(answer)")
  }
}

/// iOS `ReaderShortcuts`: the same phrases, short titles and symbols.
@available(iOS 17.0, *)
struct ReaderShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: ContinueReadingIntent(),
      phrases: ["Continue reading in \(.applicationName)", "Resume my manga in \(.applicationName)"],
      shortTitle: "Continue Reading",
      systemImageName: "book"
    )
    AppShortcut(
      intent: ChaptersTodayIntent(),
      phrases: [
        "How many chapters did I read today in \(.applicationName)",
        "My \(.applicationName) reading today",
      ],
      shortTitle: "Chapters Today",
      systemImageName: "book.pages"
    )
    AppShortcut(
      intent: OpenTodayIntent(),
      phrases: ["Open today in \(.applicationName)", "Show today's reading in \(.applicationName)"],
      shortTitle: "Today's Reading",
      systemImageName: "calendar"
    )
    AppShortcut(
      intent: OpenRecapIntent(),
      phrases: ["Open my latest recap in \(.applicationName)", "Show my \(.applicationName) recap"],
      shortTitle: "Latest Recap",
      systemImageName: "sparkles"
    )
    AppShortcut(
      intent: WhatsNewIntent(),
      phrases: ["What's new in my \(.applicationName) library", "What's new in \(.applicationName)"],
      shortTitle: "What's New",
      systemImageName: "bell.badge"
    )
    AppShortcut(
      intent: UpdateLibraryIntent(),
      phrases: ["Update my \(.applicationName) library", "Check \(.applicationName) for new chapters"],
      shortTitle: "Update Library",
      systemImageName: "arrow.clockwise"
    )
  }
}

/// Holds the torrent engine's function list so the linker keeps the C API that Dart finds with dlsym.
enum TorrentEngineKeep {
  nonisolated(unsafe) static var list: UnsafePointer<UnsafeRawPointer?>?
}

/// iOS `OpenInAnotherApp`: the system's "Open in…" menu of the apps that accept a book file, or the share sheet when
/// none does (channel `app.yorin/open_in`, method `open` with the file's path; answers whether something was shown).
enum BooksOpenIn {
  @MainActor private static var retained: UIDocumentInteractionController?

  static func register(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "app.yorin/open_in", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard call.method == "open", let path = call.arguments as? String else { return result(FlutterMethodNotImplemented) }
      // Channel handlers run on the main thread.
      let shown = MainActor.assumeIsolated { open(URL(fileURLWithPath: path)) }
      result(shown)
    }
  }

  @MainActor private static func open(_ file: URL) -> Bool {
    guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
      .first(where: { $0.activationState == .foregroundActive }),
      let root = scene.keyWindow?.rootViewController else { return false }
    var top = root
    while let presented = top.presentedViewController {
      top = presented
    }
    let anchor = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
    let controller = UIDocumentInteractionController(url: file)
    retained = controller
    if controller.presentOpenInMenu(from: anchor, in: top.view, animated: true) {
      return true
    }
    let share = UIActivityViewController(activityItems: [file], applicationActivities: nil)
    share.popoverPresentationController?.sourceView = top.view
    share.popoverPresentationController?.sourceRect = anchor
    top.present(share, animated: true)
    return true
  }
}

/// iOS `NovelSpeaker`'s interruption observer: tells Dart (channel `app.yorin/audio_interruptions`, method `began`)
/// when a call or another app takes the audio session, so Read aloud pauses.
enum AudioInterruptions {
  private static var channel: FlutterMethodChannel?
  private static var observer: (any NSObjectProtocol)?

  static func register(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "app.yorin/audio_interruptions", binaryMessenger: messenger)
    guard observer == nil else { return }
    observer = NotificationCenter.default.addObserver(
      forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
    ) { note in
      let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
        == AVAudioSession.InterruptionType.began.rawValue
      if began {
        channel?.invokeMethod("began", arguments: nil)
      }
    }
  }
}

/// The book reader's system text menu (iOS `NovelReaderWKWebView.buildMenu`): "Highlight" and "Read aloud from here"
/// first, above Copy, Look Up, Translate, Share and Select All. webview_flutter's web view can't be subclassed, so
/// `WKWebView.buildMenu(with:)` is extended once, and only a page of the reader (`https://reader.yorin.invalid/`, Dart
/// `NovelReaderAssets.origin`) gets the items. A tap calls `highlight` or `readAloud` on `app.yorin/novel_selection`.
enum NovelSelectionMenu {
  static let readerHost = "reader.yorin.invalid"
  private static var channel: FlutterMethodChannel?
  private static var installed = false

  static func register(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "app.yorin/novel_selection", binaryMessenger: messenger)
    install()
  }

  /// The items the reader adds to the system's text menu.
  static func selectionMenu() -> UIMenu {
    UIMenu(options: .displayInline, children: [
      UIAction(title: "Highlight", image: UIImage(systemName: "highlighter")) { _ in
        channel?.invokeMethod("highlight", arguments: nil)
      },
      UIAction(title: "Read aloud from here", image: UIImage(systemName: "speaker.wave.2")) { _ in
        channel?.invokeMethod("readAloud", arguments: nil)
      },
    ])
  }

  private typealias BuildMenu = @convention(c) (AnyObject, Selector, UIMenuBuilder) -> Void

  private static func install() {
    guard !installed else { return }
    installed = true
    let selector = #selector(UIResponder.buildMenu(with:))
    guard let inherited = class_getInstanceMethod(WKWebView.self, selector) else { return }
    let original = unsafeBitCast(method_getImplementation(inherited), to: BuildMenu.self)
    let block: @convention(block) (WKWebView, UIMenuBuilder) -> Void = { view, builder in
      original(view, selector, builder)
      guard builder.system == .context, view.url?.host == readerHost else { return }
      builder.insertChild(selectionMenu(), atStartOfMenu: .standardEdit)
    }
    let implementation = imp_implementationWithBlock(block)
    // WKWebView inherits UIResponder's: add its own (which calls the inherited one), or replace the one it has.
    if !class_addMethod(WKWebView.self, selector, implementation, method_getTypeEncoding(inherited)) {
      method_setImplementation(inherited, implementation)
    }
  }
}
