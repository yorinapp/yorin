/// The tablet Settings split's plumbing: the marker around the list, the right pane's navigator and the selection.
library;

import 'package:flutter/widgets.dart';

/// Marks the settings list of the split: pushes made from inside it go to the detail pane.
class SettingsSplitScope extends InheritedNotifier<ValueNotifier<String?>> {
  const SettingsSplitScope({super.key, required this.detail, required ValueNotifier<String?> selected, required super.child})
      : super(notifier: selected);

  /// The right pane's navigator.
  final GlobalKey<NavigatorState> detail;

  static SettingsSplitScope? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SettingsSplitScope>();

  /// The title of the page the right pane shows, to highlight its row.
  String? get selected => notifier?.value;

  /// Replaces the right pane with [route], named [title].
  Future<void> show(String title, Route<void> route) {
    notifier?.value = title;
    return detail.currentState?.pushAndRemoveUntil(route, (_) => false) ?? Future.value();
  }
}

/// The marker around the list only: the detail pane's pages are not in it.
class SettingsListPane extends InheritedWidget {
  const SettingsListPane({super.key, required super.child});

  static bool of(BuildContext context) => context.getInheritedWidgetOfExactType<SettingsListPane>() != null;

  @override
  bool updateShouldNotify(SettingsListPane oldWidget) => false;
}

/// Pushes [route] onto the tablet split's right pane when [context] is in its list; false elsewhere (the caller then
/// pushes on the Settings stack as on a phone).
Future<void>? pushOnSettingsDetail(BuildContext context, String title, Route<void> route) {
  if (!SettingsListPane.of(context)) return null;
  return SettingsSplitScope.maybeOf(context)?.show(title, route);
}

/// Whether the row titled [title] is the page the right pane shows.
bool settingsRowSelected(BuildContext context, String title) {
  if (!SettingsListPane.of(context)) return false;
  return SettingsSplitScope.maybeOf(context)?.selected == title;
}
