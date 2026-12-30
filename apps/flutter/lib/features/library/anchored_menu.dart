/// The pull-down menus of the Library, Browse and Novels bars (iOS `Menu`): now [showYorinMenu] — the system menu on
/// iOS, the Flutter copy of it elsewhere. These names stay for the screens that already use them.
library;

import 'package:flutter/widgets.dart';

import '../../design/widgets/yorin_menu.dart';

export '../../design/widgets/yorin_menu.dart';

typedef MenuEntry = YorinMenuEntry;
typedef MenuAction = YorinMenuAction;
typedef MenuDivider = YorinMenuDivider;
typedef MenuHeader = YorinMenuHeader;

/// Opens [entries] from [anchor]'s widget. [alignEnd] pins the Flutter menu to the anchor's trailing edge.
/// [width] is ignored: menus size to their rows, at least 250 points wide, as on iOS. [iconTint] colours the rows'
/// icons (SwiftUI's `.tint`: the Library's update and sort menus draw them in the accent colour). [rect] opens the
/// menu from that global rectangle instead of [anchor]'s widget.
Future<void> showAnchoredMenu(
  BuildContext anchor,
  List<MenuEntry> entries, {
  bool alignEnd = false,
  double width = 250,
  Color? iconTint,
  Rect? rect,
}) =>
    showYorinMenu(anchor, entries, anchor: rect, alignEnd: alignEnd ? true : null, iconTint: iconTint);
