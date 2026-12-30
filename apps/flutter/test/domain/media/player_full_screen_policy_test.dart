// Port of MediaCoreTests/BatchETests.swift `startInFullScreenTurnsAPhoneAndFillsAnIPadWindow` (iOS 0.22.23).
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/player_policies.dart';
import 'package:yorin/player/player_settings.dart';

void main() {
  test('start in full screen turns a phone and fills an iPad window', () {
    expect(PlayerFullScreenPolicy.opening(startInFullScreen: true, phone: true, windowIsLandscape: false), PlayerOpening.rotate);
    expect(PlayerFullScreenPolicy.opening(startInFullScreen: true, phone: false, windowIsLandscape: false), PlayerOpening.fillWindow);
    // Already wide: nothing to do, the player lays out full screen.
    expect(PlayerFullScreenPolicy.opening(startInFullScreen: true, phone: true, windowIsLandscape: true), PlayerOpening.watchPage);
    expect(PlayerFullScreenPolicy.opening(startInFullScreen: true, phone: false, windowIsLandscape: true), PlayerOpening.watchPage);
  });

  test('off, it always opens on the watch page', () {
    for (final phone in [true, false]) {
      expect(PlayerFullScreenPolicy.opening(startInFullScreen: false, phone: phone, windowIsLandscape: false), PlayerOpening.watchPage);
    }
  });

  test('the setting is off by default and stored under the iOS key', () {
    expect(PlayerSettingKeys.startInFullScreen.name, 'player_start_fullscreen');
    final settings = PlayerSettings();
    expect(settings.startInFullScreen, isFalse);
    settings.startInFullScreen = true;
    expect(settings.startInFullScreen, isTrue);
  });
}
