import Flutter
import UIKit

/// The system menus for Flutter: `UIMenu`s presented from a rectangle of the Flutter view, on the
/// `yorin_native_chrome/menu` channel (see `lib/src/native_menu.dart`).
///
/// A pull-down menu (SwiftUI `Menu`) is a transparent `UIButton` laid exactly over the Flutter widget that was tapped,
/// with the menu as its primary action; a context menu (SwiftUI `.contextMenu`) is a view showing a snapshot of the
/// pressed widget with a `UIContextMenuInteraction`. Either is presented at once and removed when the menu ends, so
/// the menu morphs out of the right place with the system's own look, haptics and animations.
///
/// UIKit has no public call that opens a menu without a touch on its view, so presentation uses
/// `UIContextMenuInteraction`'s `_presentMenuAtLocation:` when the running iOS has it (iOS 14 to 26; the same call
/// React Native's and other cross-platform menu libraries make), else `UIControl.performPrimaryAction()` on
/// iOS 17.4+. If neither is there, `show` answers false and Dart draws its own menu.
final class NativeMenuPresenter: NSObject {
  private let channel: FlutterMethodChannel
  private let hostView: () -> UIView?
  private var open: [Int: MenuSource] = [:]
  /// The colour the menu being built draws its rows' symbols in (SwiftUI's `.tint`); nil for the label colour.
  private var tint: UIColor?

  init(channel: FlutterMethodChannel, hostView: @escaping () -> UIView?) {
    self.channel = channel
    self.hostView = hostView
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "show", "showContextMenu":
      guard let view = hostView() else {
        result(false)
        return
      }
      let token = args["token"] as? Int ?? 0
      let anchor = Self.rect(args["anchor"] as? [String: Any])
      tint = (args["iconTint"] as? NSNumber).map { Self.color(argb: $0.uint32Value) }
      let menu = buildMenu(title: args["title"] as? String, items: args["items"] as? [[String: Any]] ?? [], token: token)
      let source: MenuSource
      if call.method == "show" {
        source = PullDownSource(frame: anchor, menu: menu)
      } else {
        let data = (args["preview"] as? FlutterStandardTypedData)?.data
        let image = data.flatMap { UIImage(data: $0, scale: view.window?.screen.scale ?? UIScreen.main.scale) }
        source = ContextMenuSource(
          frame: anchor,
          menu: menu,
          preview: image,
          cornerRadius: CGFloat((args["cornerRadius"] as? NSNumber)?.doubleValue ?? 12),
          location: Self.point(args["location"] as? [String: Any])
        )
      }
      source.onEnd = { [weak self] in
        guard let self else { return }
        self.open[token] = nil
        self.channel.invokeMethod("onDismiss", arguments: ["token": token])
      }
      view.addSubview(source.view)
      open[token] = source
      if source.present() {
        result(true)
      } else {
        source.view.removeFromSuperview()
        open[token] = nil
        result(false)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: Building the menu

  private func buildMenu(title: String?, items: [[String: Any]], token: Int) -> UIMenu {
    UIMenu(title: title ?? "", children: elements(items, token: token))
  }

  private func elements(_ items: [[String: Any]], token: Int) -> [UIMenuElement] {
    items.compactMap { item in
      switch item["type"] as? String {
      case "action":
        let id = item["id"] as? String ?? ""
        let plain = item["destructive"] as? Bool != true && item["disabled"] as? Bool != true
        let action = UIAction(
          title: item["title"] as? String ?? "",
          image: Self.symbol(item["symbol"] as? String, tint: plain ? tint : nil)
        ) { [weak self] _ in
          self?.channel.invokeMethod("onAction", arguments: ["token": token, "id": id])
        }
        if let subtitle = item["subtitle"] as? String, !subtitle.isEmpty, #available(iOS 16.0, *) {
          action.subtitle = subtitle
        }
        var attributes: UIMenuElement.Attributes = []
        if item["destructive"] as? Bool == true { attributes.insert(.destructive) }
        if item["disabled"] as? Bool == true { attributes.insert(.disabled) }
        action.attributes = attributes
        action.state = item["checked"] as? Bool == true ? .on : .off
        return action
      case "section":
        return UIMenu(
          title: item["title"] as? String ?? "",
          options: .displayInline,
          children: elements(item["children"] as? [[String: Any]] ?? [], token: token)
        )
      case "submenu":
        let menu = UIMenu(
          title: item["title"] as? String ?? "",
          image: Self.symbol(item["symbol"] as? String, tint: tint),
          children: elements(item["children"] as? [[String: Any]] ?? [], token: token)
        )
        if let subtitle = item["subtitle"] as? String, !subtitle.isEmpty, #available(iOS 16.0, *) {
          menu.subtitle = subtitle
        }
        return menu
      default:
        return nil
      }
    }
  }

  private static func symbol(_ name: String?, tint: UIColor? = nil) -> UIImage? {
    guard let name, !name.isEmpty, let image = UIImage(systemName: name) else { return nil }
    guard let tint else { return image }
    return image.withTintColor(tint, renderingMode: .alwaysOriginal)
  }

  private static func color(argb: UInt32) -> UIColor {
    UIColor(
      red: CGFloat((argb >> 16) & 0xFF) / 255,
      green: CGFloat((argb >> 8) & 0xFF) / 255,
      blue: CGFloat(argb & 0xFF) / 255,
      alpha: CGFloat((argb >> 24) & 0xFF) / 255
    )
  }

  /// A point in the anchor's coordinates, or nil when Dart sent none.
  private static func point(_ map: [String: Any]?) -> CGPoint? {
    guard let map, let x = map["x"] as? NSNumber, let y = map["y"] as? NSNumber else { return nil }
    return CGPoint(x: x.doubleValue, y: y.doubleValue)
  }

  private static func rect(_ map: [String: Any]?) -> CGRect {
    func value(_ key: String) -> CGFloat { CGFloat((map?[key] as? NSNumber)?.doubleValue ?? 0) }
    return CGRect(x: value("x"), y: value("y"), width: max(1, value("width")), height: max(1, value("height")))
  }
}

// MARK: Presenting

/// A view a menu comes out of, removed once the menu ends.
class MenuSource: NSObject {
  var onEnd: (() -> Void)?
  var view: UIView { fatalError("subclass") }
  func present() -> Bool { false }

  /// Set once the system shows the menu.
  fileprivate var displayed = false

  fileprivate func ended() {
    view.removeFromSuperview()
    onEnd?()
    onEnd = nil
  }

  /// If the menu never appeared (a presentation call that did nothing), takes the invisible view away again so it
  /// cannot swallow touches, and tells Dart the menu is over.
  fileprivate func watchForNoShow() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
      guard let self, !self.displayed, self.onEnd != nil else { return }
      self.ended()
    }
  }

  /// `_presentMenuAtLocation:` on `interaction`, if this iOS has it.
  fileprivate static func presentPrivately(_ interaction: UIContextMenuInteraction?, at point: CGPoint) -> Bool {
    guard let interaction else { return false }
    let selector = NSSelectorFromString(["_present", "Menu", "AtLocation:"].joined())
    guard interaction.responds(to: selector) else { return false }
    typealias Present = @convention(c) (AnyObject, Selector, CGPoint) -> Void
    let present = unsafeBitCast(interaction.method(for: selector), to: Present.self)
    present(interaction, selector, point)
    return true
  }
}

/// A transparent button over the tapped Flutter widget with the menu as its primary action.
final class PullDownSource: MenuSource {
  private let button: MenuButton

  init(frame: CGRect, menu: UIMenu) {
    button = MenuButton(frame: frame)
    super.init()
    button.backgroundColor = .clear
    button.menu = menu
    button.showsMenuAsPrimaryAction = true
    // SwiftUI menus keep their order when they open upward over the button; UIKit's default reverses it.
    if #available(iOS 16.0, *) {
      button.preferredMenuElementOrder = .fixed
    }
    button.onEnd = { [weak self] in self?.ended() }
    button.onDisplay = { [weak self] in self?.displayed = true }
  }

  override var view: UIView { button }

  override func present() -> Bool {
    let center = CGPoint(x: button.bounds.midX, y: button.bounds.midY)
    if Self.presentPrivately(button.contextMenuInteraction, at: center) {
      watchForNoShow()
      return true
    }
    if #available(iOS 17.4, *) {
      button.performPrimaryAction()
      watchForNoShow()
      return true
    }
    return false
  }
}

/// Tells when its menu has gone.
final class MenuButton: UIButton {
  var onEnd: (() -> Void)?
  var onDisplay: (() -> Void)?

  override func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction,
    willDisplayMenuFor configuration: UIContextMenuConfiguration,
    animator: UIContextMenuInteractionAnimating?
  ) {
    super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
    onDisplay?()
  }

  override func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction,
    willEndFor configuration: UIContextMenuConfiguration,
    animator: UIContextMenuInteractionAnimating?
  ) {
    super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
    if let animator {
      animator.addCompletion { [weak self] in self?.onEnd?() }
    } else {
      DispatchQueue.main.async { [weak self] in self?.onEnd?() }
    }
  }
}

/// A snapshot of the pressed Flutter widget that lifts out of the page with the menu beside it.
final class ContextMenuSource: MenuSource, UIContextMenuInteractionDelegate {
  private let container: UIView
  private let imageView: UIImageView
  private let menu: UIMenu
  private let cornerRadius: CGFloat
  /// Where the press began; UIKit lines the menu up with that side of the preview.
  private let location: CGPoint?
  private var interaction: UIContextMenuInteraction?

  init(frame: CGRect, menu: UIMenu, preview: UIImage?, cornerRadius: CGFloat, location: CGPoint? = nil) {
    container = UIView(frame: frame)
    imageView = UIImageView(frame: CGRect(origin: .zero, size: frame.size))
    self.menu = menu
    self.cornerRadius = cornerRadius
    self.location = location
    super.init()
    container.backgroundColor = .clear
    imageView.image = preview
    imageView.contentMode = .scaleToFill
    imageView.layer.cornerRadius = cornerRadius
    imageView.layer.cornerCurve = .continuous
    imageView.clipsToBounds = true
    // Invisible until the lift: the Flutter widget under it is the same picture.
    imageView.alpha = 0
    container.addSubview(imageView)
    let interaction = UIContextMenuInteraction(delegate: self)
    container.addInteraction(interaction)
    self.interaction = interaction
  }

  override var view: UIView { container }

  override func present() -> Bool {
    let center = location ?? CGPoint(x: container.bounds.midX, y: container.bounds.midY)
    imageView.alpha = 1
    if Self.presentPrivately(interaction, at: center) {
      watchForNoShow()
      return true
    }
    imageView.alpha = 0
    return false
  }

  func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction,
    configurationForMenuAtLocation location: CGPoint
  ) -> UIContextMenuConfiguration? {
    UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [menu] _ in menu }
  }

  func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction,
    previewForHighlightingMenuWithConfiguration configuration: UIContextMenuConfiguration
  ) -> UITargetedPreview? {
    targetedPreview()
  }

  func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction,
    previewForDismissingMenuWithConfiguration configuration: UIContextMenuConfiguration
  ) -> UITargetedPreview? {
    targetedPreview()
  }

  func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction,
    willDisplayMenuFor configuration: UIContextMenuConfiguration,
    animator: UIContextMenuInteractionAnimating?
  ) {
    displayed = true
  }

  func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction,
    willEndFor configuration: UIContextMenuConfiguration,
    animator: UIContextMenuInteractionAnimating?
  ) {
    if let animator {
      animator.addCompletion { [weak self] in self?.ended() }
    } else {
      DispatchQueue.main.async { [weak self] in self?.ended() }
    }
  }

  private func targetedPreview() -> UITargetedPreview? {
    guard imageView.image != nil else { return nil }
    let parameters = UIPreviewParameters()
    parameters.backgroundColor = .clear
    parameters.visiblePath = UIBezierPath(roundedRect: imageView.bounds, cornerRadius: cornerRadius)
    return UITargetedPreview(view: imageView, parameters: parameters)
  }
}
