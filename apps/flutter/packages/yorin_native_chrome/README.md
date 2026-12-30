# yorin_native_chrome

The native iPhone tab bar for the Yorin Flutter app (`docs/flutter-rewrite.md`).

On iOS a real `UITabBarController` (what SwiftUI's `TabView` is built on) is added as a child of the
`FlutterViewController`, over the Flutter view. Its pages are empty and transparent; only the bar takes touches. So
on the iOS 26+ SDK it is the same floating Liquid Glass bar as the SwiftUI app, and Flutter content scrolls under it
and is refracted. On Android and elsewhere `NativeTabBar.isSupported` is false and `NativeTabBarScaffold` shows the
Flutter fallback bar it is given.

- `NativeTabBar.configure(items:, selectedIndex:, tint:, brightness:)`: items are titles + SF Symbol names; calling
  again updates in place (the Library icon follows the media mode, badges, the Search tab toggle).
- `NativeTabBar.select(i)`, `NativeTabBar.setHidden(bool, animated:)` (reader, player), `NativeTabBar.onSelect`
  (every tap, the selected tab included), `NativeTabBar.insets` / `bottomInset` (bar top to screen bottom, 0 when
  hidden).
- `NativeTabBarScaffold`: drives the bar from widget state and adds the bar's inset to `MediaQuery.padding.bottom`,
  so scroll views pad for it while their content still goes under the glass. With `fallbackInset:` the fallback
  bar floats over the content the same way (the app's Flutter glass bar); without it, it sits under the content.
- `NativeTabBarCover`: hides the bar while mounted, for full-screen flows drawn over the shell instead of pushed
  (onboarding, the app lock, the launch animation): the UIKit bar sits above all of Flutter.
- `NativeTabBar.debugForceFallback` / `NativeMenu.debugForceFallback`: draw the Flutter versions in tests that run
  as iOS.

## Menus

`NativeMenu.show(anchor:, items:)` opens a system pull-down menu (SwiftUI `Menu`) from a rectangle of the Flutter
view (global logical coordinates = UIKit points); `NativeMenu.showContextMenu(anchor:, items:, preview:)` a context
menu (SwiftUI `.contextMenu`) that lifts `preview` (PNG bytes of the pressed widget). Items: `NativeMenuAction`
(title, subtitle, SF Symbol, `checked`, `destructive`, `disabled`, `onSelected`), `NativeMenuSection` (an inline group
with an optional title) and `NativeSubmenu`. Both complete when the menu is gone, true once shown; false means the
platform could not show it (off iOS, or no way to present), and the caller draws its own menu.

iOS side (`NativeMenu.swift`): a transparent `UIButton` (menu as primary action) or a snapshot view with a
`UIContextMenuInteraction` is laid over the anchor and presented at once, then removed when the menu ends. UIKit
has no public call to open a menu without a touch, so it uses `UIContextMenuInteraction`'s `_presentMenuAtLocation:`
when the running iOS has it, else `performPrimaryAction()` (iOS 17.4+); a menu that never appears is cleaned up
after 0.8 s.

The app wraps this in `lib/design/widgets/yorin_menu.dart` (`YorinMenuButton`, `YorinContextMenu`,
`showYorinMenu`, `showYorinPicker`), which falls back to a Flutter copy of the iOS 26 menu elsewhere.

`example/` is a long grid of coloured tiles under the bar. `--dart-define=BAR=flutter` shows Flutter's
`CupertinoTabBar` instead, `OFFSET=700` starts scrolled, `DEMO=true` drives select/hide/show from Dart.
Screenshots: `doc/`.
