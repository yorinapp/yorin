/// The tablet Settings (the approved redesign): the grouped list in the middle pane and the picked page on the right,
/// in a navigator of its own. A tap in the list replaces the right pane; pages opened from inside it stack there.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/widgets.dart';

import '../../design/adaptive_layout.dart';
import '../../design/theme.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';
import 'general_settings_screen.dart';
import 'settings_screen.dart';
import 'settings_split.dart';

class TabletSettings extends StatefulWidget {
  const TabletSettings({super.key});

  @override
  State<TabletSettings> createState() => _TabletSettingsState();
}

class _TabletSettingsState extends State<TabletSettings> {
  final _detail = GlobalKey<NavigatorState>();
  /// General is the page the right pane opens on.
  late final _selected = ValueNotifier<String?>(context.l10n.settingsSectionGeneral);

  @override
  void dispose() {
    _selected.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SettingsSplitScope(
      detail: _detail,
      selected: _selected,
      child: Row(
        children: [
          SizedBox(width: AdaptiveLayout.settingsListWidth, child: const SettingsListPane(child: SettingsScreen())),
          Container(width: 0.5, color: palette.separator),
          Expanded(
            child: ColoredBox(
              color: palette.background,
              child: Navigator(
                key: _detail,
                onGenerateRoute: (_) => YorinPageRoute<void>(title: context.l10n.settingsSectionGeneral, builder: (_) => const GeneralSettingsScreen()),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The Settings tab's root: the split on a tablet, the list alone elsewhere.
class SettingsRoot extends StatelessWidget {
  const SettingsRoot({super.key});

  @override
  Widget build(BuildContext context) => AdaptiveLayout.isPadRegular(context) ? const TabletSettings() : const SettingsScreen();
}
