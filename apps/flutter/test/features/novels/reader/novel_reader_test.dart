import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/novels/reader/novel_annotations.dart';
import 'package:yorin/features/novels/reader/novel_reader_content.dart';
import 'package:yorin/features/novels/reader/novel_reader_settings.dart';
import 'package:yorin/features/novels/reader/novel_reader_turning.dart';
import 'package:yorin/features/novels/reader/novel_reader_web.dart';
import 'package:yorin/features/novels/reader/novel_speaker.dart';

class _FakeEngine implements NovelSpeechEngine {
  final spoken = <String>[];
  @override
  bool get available => true;
  @override
  Future<List<NovelVoice>> voices() async => const [];
  @override
  Future<void> prepare() async {}
  @override
  Future<bool> speak(String text, {required double rate, required String voiceId}) async {
    spoken.add(text);
    await Future<void>.delayed(Duration.zero);
    return true;
  }

  @override
  Future<void> stop() async {}
  @override
  Future<void> release() async {}
}

void main() {
  group('settings', () {
    test('defaults and clamping', () {
      final s = NovelReaderSettings().applying({'fontSize': 99, 'lineSpacing': 1.62, 'mode': 'bogus', 'maxWidth': 10});
      expect(s.fontSize, 40);
      expect(s.lineSpacing, 1.6);
      expect(s.mode, 'paged');
      expect(s.whole('maxWidth'), 40);
    });

    test('old keys and hex', () {
      final s = NovelReaderSettings().applying({'justify': true, 'margin': 'l', 'customBg': '#abc'});
      expect(s.str('align'), 'justify');
      expect(s.whole('marginH'), 56);
      expect(s.customBg, '#AABBCC');
    });

    test('custom colours keep 4.5:1', () {
      final s = NovelReaderSettings().applying({'theme': 'custom', 'customBg': '#FFFFFF', 'customFg': '#EEEEEE'});
      final colours = s.coloursOf('custom');
      expect(NovelReaderSettings.contrastRatio(colours.fg, colours.bg), greaterThanOrEqualTo(4.5));
      expect(s.customContrastIsLow, isTrue);
    });

    test('round trip and profiles', () {
      final s = NovelReaderSettings().applying({'fontSize': 22});
      expect(NovelReaderSettings.decode(s.encode()), s);
      final json = NovelReaderProfile.encodeAll([NovelReaderProfile(name: 'Night', settings: s), NovelReaderProfile(name: 'night', settings: s)]);
      expect(NovelReaderProfile.parse(json), hasLength(1));
    });

    test('follow system picks the day or night theme', () {
      final s = NovelReaderSettings().applying({'followSystem': true});
      expect(s.effectiveTheme(systemDark: true), 'night');
      expect(s.effectiveTheme(systemDark: false), 'paper');
      expect(s.isDark(systemDark: true), isTrue);
    });
  });

  test('tap presets and the cell cycle', () {
    expect(NovelReaderTurning.presetCells(zones: 'off', grid: ''), everyElement('menu'));
    final cells = NovelReaderTurning.presetCells(zones: 'edges', grid: '');
    expect(NovelReaderTurning.cycle(cells, cell: 0).split(',').first, 'next');
  });

  test('the page inlines the bundle', () {
    final page = NovelReaderAssets.compose(
      '<link rel="stylesheet" href="novel-reader.css"><script src="novel-reader.js"></script>',
      css: 'a{}',
      js: 'var x="</script>";',
    );
    expect(page, contains('<style>a{}</style>'));
    expect(page, contains('NovelHostChannel.postMessage'));
    expect(page, isNot(contains('src="novel-reader.js"')));
    expect(page.split('</script>').length, 3);
  });

  test('book urls parse back to a zip path', () {
    final url = NovelContentLoader.bookBase(7, 'OEBPS/ch 1.xhtml');
    expect(NovelContentLoader.parseBookUrl('$url#a'), (7, 'OEBPS/ch 1.xhtml'));
    expect(NovelContentLoader.parseBookUrl('https://example.com/'), isNull);
  });

  test('annotation locators sort their keys and cut the text', () {
    expect(NovelAnnotation.encodeLocator({'b': 1, 'a': {'d': 1, 'c': 2}}), '{"a":{"c":2,"d":1},"b":1}');
    expect(NovelAnnotation.clampedText('x' * 1200).length, 1000);
  });

  test('the speaker reads the chapter and reports its end', () async {
    final engine = _FakeEngine();
    final speaker = NovelSpeaker(engine);
    final highlights = <int?>[];
    var finished = 0;
    speaker
      ..onHighlight = highlights.add
      ..onChapterFinished = () => finished++;
    await speaker.begin();
    expect(speaker.waitingForSentences, isTrue);
    speaker.load(const [NovelSentence(id: 4, text: 'One.'), NovelSentence(id: 5, text: 'Two.')], start: 1);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(engine.spoken, ['Two.']);
    expect(highlights, containsAllInOrder([5, null]));
    expect(finished, 1);
    speaker.stop();
    expect(speaker.active, isFalse);
  });

  test('the speaker queues three utterances ahead and highlights each as it starts (iOS queueDepth)', () async {
    final engine = _QueueEngine();
    final speaker = NovelSpeaker(engine);
    final highlights = <int?>[];
    speaker.onHighlight = highlights.add;
    await speaker.begin();
    speaker.load([for (var i = 0; i < 5; i++) NovelSentence(id: i, text: 'S$i.')], start: 0);
    await Future<void>.delayed(Duration.zero);
    expect(engine.queued, ['S0.', 'S1.', 'S2.']);
    expect(highlights.last, 0);
    engine.finishNext(true);
    await Future<void>.delayed(Duration.zero);
    expect(engine.queued, ['S0.', 'S1.', 'S2.', 'S3.']);
    expect(highlights.last, 1);
    speaker.stop();
  });

  test('an audio interruption pauses Read aloud', () async {
    final engine = _QueueEngine();
    final speaker = NovelSpeaker(engine);
    await speaker.begin();
    speaker.load(const [NovelSentence(id: 1, text: 'One.'), NovelSentence(id: 2, text: 'Two.')], start: 0);
    await Future<void>.delayed(Duration.zero);
    expect(speaker.state, NovelSpeakerState.playing);
    engine.interrupt.add(null);
    await Future<void>.delayed(Duration.zero);
    expect(speaker.state, NovelSpeakerState.paused);
    speaker.dispose();
  });
}

class _QueueEngine implements NovelSpeechEngine, NovelSpeechInterruptions {
  final queued = <String>[];
  final _results = <Completer<bool>>[];
  final interrupt = StreamController<void>.broadcast();

  void finishNext(bool ok) => _results.removeAt(0).complete(ok);

  @override
  Stream<void> get interruptions => interrupt.stream;
  @override
  bool get available => true;
  @override
  Future<List<NovelVoice>> voices() async => const [];
  @override
  Future<void> prepare() async {}
  @override
  Future<bool> speak(String text, {required double rate, required String voiceId}) {
    queued.add(text);
    final c = Completer<bool>();
    _results.add(c);
    return c.future;
  }

  @override
  Future<void> stop() async {
    for (final c in _results) {
      if (!c.isCompleted) c.complete(false);
    }
    _results.clear();
  }

  @override
  Future<void> release() async {}
}
