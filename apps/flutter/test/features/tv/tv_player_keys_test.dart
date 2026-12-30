import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show KeyEventResult;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/tv/tv_player_keys.dart';

class FakeHost implements TvPlayerHost {
  @override
  bool controlsVisible = false;
  @override
  int positionMs = 100000;
  @override
  int durationMs = 600000;
  final calls = <String>[];

  @override
  void togglePlay() => calls.add('toggle');
  @override
  void play() => calls.add('play');
  @override
  void pause() => calls.add('pause');
  @override
  void seekTo(int ms) => calls.add('seek:$ms');
  @override
  void showControls() => calls.add('show');
  @override
  void next() => calls.add('next');
  @override
  void previous() => calls.add('previous');
}

KeyDownEvent down(LogicalKeyboardKey key) =>
    KeyDownEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: key, timeStamp: Duration.zero);
KeyRepeatEvent repeat(LogicalKeyboardKey key) =>
    KeyRepeatEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: key, timeStamp: Duration.zero);
KeyUpEvent up(LogicalKeyboardKey key) =>
    KeyUpEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: key, timeStamp: Duration.zero);

void main() {
  testWidgets('Left and Right scrub, then seek once the keys rest', (tester) async {
    {
      final host = FakeHost();
      final keys = TvPlayerKeyController(host);
      expect(keys.handle(down(LogicalKeyboardKey.arrowRight)), KeyEventResult.handled);
      expect(keys.scrubber.target, 110000);
      expect(keys.handle(down(LogicalKeyboardKey.arrowRight)), KeyEventResult.handled);
      expect(keys.scrubber.target, 120000);
      expect(host.calls.where((c) => c.startsWith('seek')), isEmpty);
      await tester.pump(const Duration(milliseconds: 800));
      expect(host.calls.where((c) => c.startsWith('seek')), ['seek:120000']);
      expect(keys.scrubber.scrubbing, isFalse);
      keys.dispose();
    }
  });

  testWidgets('a held key grows the step and OK commits at once', (tester) async {
    {
      final host = FakeHost();
      final keys = TvPlayerKeyController(host);
      keys.handle(down(LogicalKeyboardKey.arrowRight));
      for (var i = 0; i < 9; i++) {
        keys.handle(repeat(LogicalKeyboardKey.arrowRight));
      }
      // 10 s for the press and the repeats up to the eighth, then 30 s a repeat.
      expect(keys.scrubber.target, 100000 + 8 * 10000 + 2 * 30000);
      keys.handle(down(LogicalKeyboardKey.select));
      expect(host.calls.last, startsWith('seek:'));
      expect(keys.scrubber.scrubbing, isFalse);
      keys.dispose();
    }
  });

  testWidgets('Left never goes below the start and nothing scrubs without a duration', (tester) async {
    {
      final host = FakeHost()..positionMs = 4000;
      final keys = TvPlayerKeyController(host);
      keys.handle(down(LogicalKeyboardKey.arrowLeft));
      expect(keys.scrubber.target, 0);
      keys.scrubber.commit();
      host.durationMs = 0;
      keys.handle(down(LogicalKeyboardKey.arrowRight));
      expect(keys.scrubber.scrubbing, isFalse);
      keys.dispose();
    }
  });

  test('Up and Down show the controls; OK toggles play', () {
    final host = FakeHost();
    final keys = TvPlayerKeyController(host);
    expect(keys.handle(down(LogicalKeyboardKey.arrowUp)), KeyEventResult.handled);
    expect(host.calls, ['show']);
    host.calls.clear();
    keys.handle(down(LogicalKeyboardKey.select));
    expect(host.calls, ['toggle', 'show']);
    keys.dispose();
  });

  test('the controls a scrub brings up do not take the held arrow from it', () {
    final host = FakeHost();
    final keys = TvPlayerKeyController(host);
    keys.handle(down(LogicalKeyboardKey.arrowRight));
    host.controlsVisible = true; // What showControls does in the player.
    expect(keys.handle(repeat(LogicalKeyboardKey.arrowRight)), KeyEventResult.handled);
    expect(keys.scrubber.target, 120000);
    expect(keys.handle(down(LogicalKeyboardKey.select)), KeyEventResult.handled);
    expect(host.calls.last, 'seek:120000');
    keys.dispose();
  });

  test('with the controls shown the arrows are left to their buttons', () {
    final host = FakeHost()..controlsVisible = true;
    final keys = TvPlayerKeyController(host);
    expect(keys.handle(down(LogicalKeyboardKey.arrowLeft)), KeyEventResult.ignored);
    expect(keys.handle(down(LogicalKeyboardKey.select)), KeyEventResult.ignored);
    expect(host.calls, isEmpty);
    keys.dispose();
  });

  test('media keys work either way and do not wake the controls for play and pause', () {
    final host = FakeHost()..controlsVisible = true;
    final keys = TvPlayerKeyController(host);
    keys.handle(down(LogicalKeyboardKey.mediaPause));
    keys.handle(down(LogicalKeyboardKey.mediaPlay));
    keys.handle(down(LogicalKeyboardKey.mediaTrackNext));
    expect(host.calls, ['pause', 'play', 'next', 'show']);
    keys.dispose();
  });

  testWidgets('a key release is ignored unless it ends a scrub on OK', (tester) async {
    {
      final host = FakeHost();
      final keys = TvPlayerKeyController(host);
      expect(keys.handle(up(LogicalKeyboardKey.arrowLeft)), KeyEventResult.ignored);
      keys.handle(down(LogicalKeyboardKey.arrowLeft));
      expect(keys.handle(up(LogicalKeyboardKey.select)), KeyEventResult.handled);
      expect(host.calls.where((c) => c.startsWith('seek')), hasLength(1));
      keys.dispose();
    }
  });
}
