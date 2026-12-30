// Android edge to edge, as the iPhone (maintainer feedback on a Xiaomi: the status bar was a shade darker than the
// app). Both system bars stay transparent with no contrast scrim on every page, the readers included, and the
// Android side (MainActivity, the window themes) asks for the same.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/app.dart' show appStatusBarStyle;
import 'package:yorin/design/system_bars.dart';

void main() {
  test('both bars are transparent with no contrast scrim; only the icons follow the page', () {
    for (final lightIcons in [true, false]) {
      final style = systemBarStyle(lightIcons: lightIcons);
      expect(style.statusBarColor, const Color(0x00000000));
      expect(style.systemNavigationBarColor, const Color(0x00000000));
      expect(style.systemNavigationBarDividerColor, const Color(0x00000000));
      expect(style.systemStatusBarContrastEnforced, isFalse);
      expect(style.systemNavigationBarContrastEnforced, isFalse);
      final icons = lightIcons ? Brightness.light : Brightness.dark;
      expect(style.statusBarIconBrightness, icons);
      expect(style.systemNavigationBarIconBrightness, icons);
    }
    expect(appStatusBarStyle(dark: true), systemBarStyle(lightIcons: true));
    expect(appStatusBarStyle(dark: false), systemBarStyle(lightIcons: false));
  });

  test('no page falls back to the stock styles, which paint the navigation bar black', () {
    final offenders = <String>[];
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final text = file.readAsStringSync();
      if (RegExp(r'SystemUiOverlayStyle\.(light|dark)\b').hasMatch(text)) offenders.add(file.path);
    }
    expect(offenders, isEmpty);
  });

  test('the Android window draws edge to edge behind transparent bars', () {
    final activity = File('android/app/src/main/kotlin/app/yorin/flutter/MainActivity.kt').readAsStringSync();
    expect(activity, contains('WindowCompat.setDecorFitsSystemWindows(window, false)'));
    expect(activity, contains('window.statusBarColor = Color.TRANSPARENT'));
    expect(activity, contains('window.navigationBarColor = Color.TRANSPARENT'));
    expect(activity, contains('window.isStatusBarContrastEnforced = false'));
    expect(activity, contains('window.isNavigationBarContrastEnforced = false'));
    for (final path in ['android/app/src/main/res/values/styles.xml', 'android/app/src/main/res/values-night/styles.xml']) {
      final styles = File(path).readAsStringSync();
      // Both the launch and the normal theme.
      expect('android:statusBarColor">@android:color/transparent'.allMatches(styles), hasLength(2), reason: path);
      expect('android:navigationBarColor">@android:color/transparent'.allMatches(styles), hasLength(2), reason: path);
      expect(RegExp(r'enforceStatusBarContrast"[^>]*>false').allMatches(styles), hasLength(2), reason: path);
      expect(RegExp(r'enforceNavigationBarContrast"[^>]*>false').allMatches(styles), hasLength(2), reason: path);
    }
    for (final entry in ['lib/main.dart', 'lib/main_friends.dart']) {
      expect(File(entry).readAsStringSync(), contains('setEnabledSystemUIMode(SystemUiMode.edgeToEdge)'), reason: entry);
    }
  });
}
