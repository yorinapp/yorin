// Needs `quick_actions: ^1.1.0` in pubspec.yaml. Rename to .dart when wired. Not compiled yet.
import 'package:quick_actions/quick_actions.dart';

import '../quick_actions.dart';

/// [QuickActionsPlatform] on `quick_actions`: UIApplicationShortcutItem on iOS, launcher shortcuts on Android.
/// The plugin's icons are native assets named like the item's `symbol` (add them to Runner / res/drawable).
class PluginQuickActionsPlatform implements QuickActionsPlatform {
  PluginQuickActionsPlatform([QuickActions? plugin]) : _plugin = plugin ?? const QuickActions();
  final QuickActions _plugin;

  @override
  Future<void> setItems(List<QuickActionItem> items) => _plugin.setShortcutItems([
        for (final item in items)
          ShortcutItem(type: item.type, localizedTitle: item.title, icon: item.symbol),
      ]);

  @override
  void listen(void Function(String type) onAction) => _plugin.initialize(onAction);
}
