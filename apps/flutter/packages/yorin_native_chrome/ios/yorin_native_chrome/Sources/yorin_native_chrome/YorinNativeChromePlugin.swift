import Flutter
import UIKit

/// The native iPhone tab bar for the Flutter app.
///
/// A real `UITabBarController` (what SwiftUI's `TabView` is built on, so on the iOS 26+ SDK it is the same floating
/// Liquid Glass bar as the SwiftUI app) is added as a child of the `FlutterViewController`, over the Flutter view.
/// Its pages are empty and transparent; only the bar takes touches, everything else falls through to Flutter. The
/// Flutter content is drawn under the bar, so the glass refracts it.
///
/// Dart talks to it on the `yorin_native_chrome/tab_bar` channel (see `lib/yorin_native_chrome.dart`).
public final class YorinNativeChromePlugin: NSObject, FlutterPlugin {
  private let channel: FlutterMethodChannel
  private weak var registrar: FlutterPluginRegistrar?
  private var host: TabBarHost?
  private var menus: NativeMenuPresenter?

  init(channel: FlutterMethodChannel, registrar: FlutterPluginRegistrar) {
    self.channel = channel
    self.registrar = registrar
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "yorin_native_chrome/tab_bar", binaryMessenger: registrar.messenger())
    let instance = YorinNativeChromePlugin(channel: channel, registrar: registrar)
    registrar.addMethodCallDelegate(instance, channel: channel)

    let menuChannel = FlutterMethodChannel(name: "yorin_native_chrome/menu", binaryMessenger: registrar.messenger())
    let menus = NativeMenuPresenter(channel: menuChannel) { [weak instance] in instance?.flutterViewController()?.view }
    instance.menus = menus
    menuChannel.setMethodCallHandler { call, result in menus.handle(call, result: result) }

    VisionOcr.register(with: registrar.messenger())
    AppleTranslationChannel.register(with: registrar.messenger()) { [weak instance] in instance?.flutterViewController() }
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "configure":
      guard let host = resolveHost() else {
        result(FlutterError(code: "no_view_controller", message: "No FlutterViewController to attach the tab bar to", details: nil))
        return
      }
      let items = (args["items"] as? [[String: Any]] ?? []).map(TabItem.init)
      host.configure(
        items: items,
        selectedIndex: args["selectedIndex"] as? Int ?? 0,
        tint: (args["tint"] as? NSNumber).map { UIColor(argb: $0.uint32Value) },
        style: args["brightness"] as? String
      )
      result(nil)
    case "select":
      host?.select(args["index"] as? Int ?? 0)
      result(nil)
    case "setHidden":
      host?.setHidden(args["hidden"] as? Bool ?? false, animated: args["animated"] as? Bool ?? true)
      result(nil)
    case "setDimmed":
      host?.setDimmed(args["dimmed"] as? Bool ?? false)
      result(nil)
    case "dispose":
      host?.remove()
      host = nil
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func resolveHost() -> TabBarHost? {
    if let host, host.isAttached { return host }
    guard let flutterVC = flutterViewController() else { return nil }
    let host = TabBarHost(parent: flutterVC)
    host.onSelect = { [weak self] index in
      self?.channel.invokeMethod("onSelect", arguments: ["index": index])
    }
    host.onInsets = { [weak self] bottom in
      self?.channel.invokeMethod("onInsets", arguments: ["bottom": bottom])
    }
    self.host = host
    return host
  }

  fileprivate func flutterViewController() -> UIViewController? {
    if let vc = registrar?.viewController { return vc }
    // Older engines, or a registrar from before the view controller existed: the key window's Flutter controller.
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
    let root = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController
    return root.flatMap(Self.findFlutter) ?? root
  }

  private static func findFlutter(_ vc: UIViewController) -> UIViewController? {
    if vc is FlutterViewController { return vc }
    for child in vc.children { if let found = findFlutter(child) { return found } }
    return vc.presentedViewController.flatMap(findFlutter)
  }
}

struct TabItem {
  let title: String
  let symbol: String
  let selectedSymbol: String?
  let badge: String?

  init(_ map: [String: Any]) {
    title = map["title"] as? String ?? ""
    symbol = map["symbol"] as? String ?? "circle"
    selectedSymbol = map["selectedSymbol"] as? String
    badge = map["badge"] as? String
  }
}

/// Lets touches through everywhere except on the tab bar.
final class PassthroughView: UIView {
  weak var tabBar: UITabBar?
  var onLayout: (() -> Void)?

  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    guard let tabBar, !tabBar.isHidden, tabBar.alpha > 0.01 else { return nil }
    let hit = super.hitTest(point, with: event)
    guard let hit, hit.isDescendant(of: tabBar) else { return nil }
    return hit
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    onLayout?()
  }
}

/// An empty, see-through page: the Flutter view shows through it.
final class ClearPage: UIViewController {
  override func loadView() {
    let view = UIView()
    view.backgroundColor = .clear
    view.isUserInteractionEnabled = false
    self.view = view
  }
}

final class TabBarHost: NSObject, UITabBarControllerDelegate {
  private weak var parent: UIViewController?
  private let container = PassthroughView()
  private let controller = UITabBarController()
  private var hidden = false
  private var lastInset: CGFloat = -1
  private var observation: NSKeyValueObservation?
  /// The controller the tab bar controller is a child of, if any (see `init`).
  private weak var containmentParent: UIViewController?

  var onSelect: ((Int) -> Void)?
  var onInsets: ((Double) -> Void)?

  var isAttached: Bool { parent != nil && container.superview != nil }

  init(parent: UIViewController) {
    self.parent = parent
    super.init()
    controller.delegate = self
    controller.view.backgroundColor = .clear
    if #available(iOS 18.0, *) {
      // iPad: keep the bar at the bottom as on iPhone (iPadOS 18 would move it to the top); the shell decides
      // whether iPad uses it at all.
      controller.mode = .tabBar
      controller.traitOverrides.horizontalSizeClass = .compact
    }

    container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    container.backgroundColor = .clear
    container.tabBar = controller.tabBar

    controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    container.addSubview(controller.view)
    // Beside the Flutter view rather than inside it: Flutter's accessibility bridge sets the Flutter view's
    // `accessibilityElements` to its semantics tree alone, which would hide the bar's buttons from VoiceOver and UI
    // tests. As a sibling just above it (and below anything presented later), the bar is in the accessibility tree
    // as a real `UITabBar`, as in the SwiftUI app.
    //
    // UIKit requires a child controller's view to sit inside its parent's view, so the tab bar controller becomes a
    // child of whichever controller owns the view it is placed in: the Flutter controller when the bar goes inside
    // the Flutter view, the controller owning the Flutter view's superview otherwise, or none when that superview
    // is the window (the Flutter controller is the root); a parentless controller in the window gets its traits
    // and safe area from the window.
    // The controller is attached before its view enters that hierarchy, as UIKit's containment expects.
    let host = parent.view.superview
    let owner = Self.owningController(of: host ?? parent.view)
    containmentParent = owner
    owner?.addChild(controller)
    if let host {
      container.frame = parent.view.frame
      host.insertSubview(container, aboveSubview: parent.view)
    } else {
      container.frame = parent.view.bounds
      parent.view.addSubview(container)
    }
    controller.view.frame = container.bounds
    if let owner { controller.didMove(toParent: owner) }

    container.onLayout = { [weak self] in self?.reportInsets() }
    observation = controller.tabBar.observe(\.frame, options: [.new]) { [weak self] _, _ in
      DispatchQueue.main.async { self?.reportInsets() }
    }
  }

  func configure(items: [TabItem], selectedIndex: Int, tint: UIColor?, style: String?) {
    var pages = controller.viewControllers ?? []
    if pages.count != items.count {
      pages = items.map { _ in ClearPage() }
      controller.setViewControllers(pages, animated: false)
    }
    for (page, item) in zip(pages, items) {
      let image = UIImage(systemName: item.symbol)
      let selected = item.selectedSymbol.flatMap { UIImage(systemName: $0) } ?? image
      if page.tabBarItem.title != item.title { page.tabBarItem.title = item.title }
      page.tabBarItem.image = image
      page.tabBarItem.selectedImage = selected
      page.tabBarItem.badgeValue = item.badge
    }
    if !items.isEmpty { controller.selectedIndex = max(0, min(selectedIndex, items.count - 1)) }
    controller.tabBar.tintColor = tint
    controller.view.tintColor = tint
    switch style {
    case "light": controller.overrideUserInterfaceStyle = .light
    case "dark": controller.overrideUserInterfaceStyle = .dark
    default: controller.overrideUserInterfaceStyle = .unspecified
    }
    container.setNeedsLayout()
  }

  func select(_ index: Int) {
    guard let count = controller.viewControllers?.count, index >= 0, index < count else { return }
    controller.selectedIndex = index
  }

  func setHidden(_ hidden: Bool, animated: Bool) {
    guard hidden != self.hidden else { return }
    self.hidden = hidden
    if #available(iOS 18.0, *) {
      controller.setTabBarHidden(hidden, animated: animated)
    } else {
      let bar = controller.tabBar
      let offset = bar.bounds.height + 20
      if !hidden { bar.isHidden = false }
      UIView.animate(withDuration: animated ? 0.3 : 0, animations: {
        bar.transform = hidden ? CGAffineTransform(translationX: 0, y: offset) : .identity
      }, completion: { _ in bar.isHidden = self.hidden })
    }
    reportInsets(force: true)
  }

  /// An alert is up: the bar dims with the screen (tint adjusted, faded under Flutter's barrier) and lets touches
  /// through to it, as UIKit's dimming view does over a real tab bar.
  func setDimmed(_ dimmed: Bool) {
    let bar = controller.tabBar
    bar.tintAdjustmentMode = dimmed ? .dimmed : .automatic
    container.isUserInteractionEnabled = !dimmed
    UIView.animate(withDuration: 0.25) { bar.alpha = dimmed ? 0.55 : 1 }
  }

  func remove() {
    observation = nil
    let contained = controller.parent != nil
    if contained { controller.willMove(toParent: nil) }
    container.removeFromSuperview()
    controller.view.removeFromSuperview()
    if contained { controller.removeFromParent() }
    containmentParent = nil
  }

  /// The view controller whose view is [view] or the nearest of its ancestors, as UIKit's containment check finds it.
  private static func owningController(of view: UIView) -> UIViewController? {
    var responder: UIResponder? = view
    while let current = responder {
      if let vc = current as? UIViewController { return vc }
      responder = current.next
    }
    return nil
  }

  /// Space at the bottom of the screen the bar covers (its top to the screen's bottom edge), in points: Flutter's
  /// logical pixels.
  private func reportInsets(force: Bool = false) {
    let bar = controller.tabBar
    let inset: CGFloat
    if hidden || bar.isHidden || bar.window == nil {
      inset = 0
    } else {
      let frame = bar.convert(bar.bounds, to: container)
      inset = max(0, container.bounds.height - frame.minY)
    }
    guard force || abs(inset - lastInset) > 0.5 else { return }
    lastInset = inset
    onInsets?(Double(inset))
  }

  // MARK: UITabBarControllerDelegate

  func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
    if let index = tabBarController.viewControllers?.firstIndex(of: viewController) {
      onSelect?(index)
    }
    return true
  }
}

extension UIColor {
  convenience init(argb: UInt32) {
    self.init(
      red: CGFloat((argb >> 16) & 0xFF) / 255,
      green: CGFloat((argb >> 8) & 0xFF) / 255,
      blue: CGFloat(argb & 0xFF) / 255,
      alpha: CGFloat((argb >> 24) & 0xFF) / 255
    )
  }
}
