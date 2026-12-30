import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/player/player_chrome.dart';

// testWidgets for its fake clock: tester.pump(duration) runs the hide timer.
void main() {
  testWidgets('hides after the delay only while playing and not scrubbing', (tester) async {
    var playing = false;
    final chrome = PlayerChrome(isPlaying: () => playing);
    addTearDown(chrome.dispose);
    chrome.scheduleHide();
    await tester.pump(const Duration(seconds: 5));
    expect(chrome.visible, isTrue, reason: 'paused');

    playing = true;
    chrome.scheduleHide();
    chrome.scrubbing = true;
    await tester.pump(const Duration(seconds: 5));
    expect(chrome.visible, isTrue, reason: 'scrubbing');

    chrome.scrubbing = false;
    await tester.pump(const Duration(seconds: 4));
    expect(chrome.visible, isFalse);

    chrome.toggle();
    expect(chrome.visible, isTrue);
  });

  testWidgets('a countdown started after dispose does nothing (the stream opened after the screen closed)',
      (tester) async {
    final chrome = PlayerChrome(isPlaying: () => true);
    var notified = 0;
    chrome.addListener(() => notified++);
    chrome.dispose();
    chrome.scheduleHide();
    await tester.pump(const Duration(seconds: 5));
    expect(notified, 0);
    expect(chrome.visible, isTrue);
  });
}
