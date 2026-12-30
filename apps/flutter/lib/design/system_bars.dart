/// The system bars' style. On iOS only the status bar's icons change; on Android the app draws edge to edge behind
/// both bars (MainActivity), so the bars stay transparent with no contrast scrim, as the iPhone's status bar, and
/// only the icons follow the page: light icons over dark content, dark icons over light.
library;

import 'package:flutter/services.dart';

/// Light icons (over dark content) when [lightIcons], dark icons otherwise; both bars transparent.
SystemUiOverlayStyle systemBarStyle({required bool lightIcons}) {
  const clear = Color(0x00000000);
  final icons = lightIcons ? Brightness.light : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: clear,
    statusBarIconBrightness: icons,
    // iOS: the brightness of what is under the bar, the opposite of the icons'.
    statusBarBrightness: lightIcons ? Brightness.dark : Brightness.light,
    systemStatusBarContrastEnforced: false,
    systemNavigationBarColor: clear,
    systemNavigationBarDividerColor: clear,
    systemNavigationBarIconBrightness: icons,
    systemNavigationBarContrastEnforced: false,
  );
}
