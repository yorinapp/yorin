import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/novels/reader/flutter_tts_engine.dart';
import 'package:yorin/features/novels/reader/novel_reader_host.dart';

void main() {
  group('NovelFontNames (iOS NovelCustomFont.importFont)', () {
    test('accepts TTF, OTF, WOFF and WOFF2', () {
      expect(NovelFontNames.extensions, ['ttf', 'otf', 'woff', 'woff2']);
      expect(NovelFontNames.mime('WOFF2'), 'font/woff2');
      expect(NovelFontNames.mime('otf'), 'font/otf');
    });

    test('cleans the family for CSS, defaults and caps it', () {
      expect(NovelFontNames.family(' My "Font"; {x} <y> \\\\ ok '), 'My Font x y  ok');
      expect(NovelFontNames.family("'\"<>"), 'Custom font');
      expect(NovelFontNames.family('a' * 150), 'a' * 100);
    });
  });

  group('FlutterTtsNovelEngine voice ids', () {
    test('the AVSpeechSynthesisVoice identifier when there is one, as native stores it', () {
      expect(
        FlutterTtsNovelEngine.voiceIdOf({'name': 'Samantha', 'locale': 'en-US', 'identifier': 'com.apple.voice.compact.en-US.Samantha'}),
        'com.apple.voice.compact.en-US.Samantha',
      );
      expect(FlutterTtsNovelEngine.voiceIdOf({'name': 'en-us-x-sfg', 'locale': 'en-US'}), 'en-us-x-sfg|en-US');
    });

    test('maps a stored id back to the plugin voice', () {
      expect(FlutterTtsNovelEngine.voiceMapOf(''), isNull);
      expect(FlutterTtsNovelEngine.voiceMapOf('com.apple.voice.x'), {'identifier': 'com.apple.voice.x'});
      expect(FlutterTtsNovelEngine.voiceMapOf('n|en-GB'), {'name': 'n', 'locale': 'en-GB'});
    });
  });
}
