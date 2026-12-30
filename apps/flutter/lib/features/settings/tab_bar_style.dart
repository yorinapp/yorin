/// Settings › Appearance › Tab bar: the system tab bar (the default, as the iPhone app has it) or the experimental
/// floating dock drawn by Flutter on every platform: glass tabs and a mode button ([FloatingTabBar]).
library;

import '../../l10n/l10n.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'settings_keys.dart';
import 'settings_providers.dart';

enum TabBarStyle {
  native,
  floating,
  dock;

  /// The picker's title.
  String titleIn(L10n l10n) => switch (this) {
    native => l10n.settingsTabBarNative,
    floating => l10n.settingsTabBarFloating,
    dock => l10n.settingsTabBarDock,
  };

  /// [titleIn] in the device's language.
  String get title => titleIn(currentL10n());

  /// The stored value; an unknown one is [native].
  static TabBarStyle fromRaw(String raw) => values.where((s) => s.name == raw).firstOrNull ?? native;
}

/// The tab bar style picked in Appearance; it switches live and is kept across launches.
final tabBarStyleProvider = Provider<TabBarStyle>(
  (ref) => TabBarStyle.fromRaw(ref.watch(stringSettingProvider(AppSettingKeys.tabBarStyle))),
);

/// Stores [style].
Future<void> setTabBarStyle(WidgetRef ref, TabBarStyle style) =>
    ref.read(stringSettingProvider(AppSettingKeys.tabBarStyle).notifier).set(style.name);

/// Settings › Appearance › Tab icons: [native] (the default) shows the iPhone app's SF Symbols, filled, as `RootView`
/// gives them to `UITabBar`; [outlined] shows outlines, the selected tab's filled. Every tab bar follows it: the system
/// bar with the symbols' outline variants, the Flutter-drawn bars (Floating, and the glass bar off iOS) with the
/// symbols where iOS can draw them and Cupertino icons elsewhere.
enum TabBarIcons {
  native,
  outlined;

  /// The picker's title ("iOS" is a name and stays as it is).
  String titleIn(L10n l10n) => switch (this) {
    native => 'iOS',
    outlined => l10n.settingsTabIconsOutlined,
  };

  /// [titleIn] in the device's language.
  String get title => titleIn(currentL10n());

  /// The stored value; an unknown one is [native].
  static TabBarIcons fromRaw(String raw) => values.where((s) => s.name == raw).firstOrNull ?? native;
}

/// The tab icon set picked in Appearance.
final tabBarIconsProvider = Provider<TabBarIcons>(
  (ref) => TabBarIcons.fromRaw(ref.watch(stringSettingProvider(AppSettingKeys.tabBarIcons))),
);

/// Stores [icons].
Future<void> setTabBarIcons(WidgetRef ref, TabBarIcons icons) =>
    ref.read(stringSettingProvider(AppSettingKeys.tabBarIcons).notifier).set(icons.name);
