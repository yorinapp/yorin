import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/translation/subtitle_translation.dart';
import 'package:yorin/data/translation/translation_cache.dart';
import 'package:yorin/data/translation/translation_engines.dart';
import 'package:yorin/data/translation/translator.dart';
import 'package:yorin/domain/translation/segments.dart';

import 'mock_ai_server.dart';

void main() {
  test('cue start times from SRT, VTT and ASS heads', () {
    expect(subtitleCueStartMs('00:01:05,250 --> 00:01:08,000', TranslationFormat.srt), 65250);
    expect(subtitleCueStartMs('01:00.500 --> 01:02.000 line:90%', TranslationFormat.vtt), 60500);
    expect(subtitleCueStartMs('Dialogue: 0,1:02:03.25,1:02:05.00,Default,,0,0,0,,', TranslationFormat.ass), 3723250);
  });

  group('against the mock server', () {
    late MockAiServer server;
    setUp(() async => server = await MockAiServer.start());
    tearDown(() => server.close());

    test('an SRT keeps timings and tags, starts at the position, reports progress', () async {
      final text = File('test/data/translation/samples/sample_ja.srt').readAsStringSync();
      final progress = <SubtitleProgress>[];
      final out = await SubtitleTranslator(Translator(cache: MemoryTranslationCache())).translate(
        engine: GoogleFreeEngine(RewritingTransport(server)),
        text: text,
        format: TranslationFormat.srt,
        source: 'ja',
        target: 'es',
        startMs: 60000,
        onProgress: progress.add,
      );
      expect(out.complete, isTrue);
      expect(out.file, contains('00:01:05,250 --> 00:01:08,000'));
      expect(out.file, contains('{\\an8}'));
      expect(RegExp(r'\[XX\]').allMatches(out.file).length, 6);
      expect(out.file, contains('</i>'));
      expect(out.file, contains('<font color="#ffff00">'));
      expect(progress, isNotEmpty);
      expect(progress.last.translatedCues, progress.last.totalCues);
      // The request had the cues from 1:05 first.
      final q = Uri.splitQueryString(server.requests.first.body)['q']!;
      expect(q.startsWith('駅まで'), isTrue);
    });

    test('a failure leaves the file partial and says where it stops', () async {
      final text = File('test/data/translation/samples/sample_es.vtt').readAsStringSync();
      server.failNext = 100;
      final out = await SubtitleTranslator(Translator(cache: MemoryTranslationCache())).translate(
        engine: GoogleFreeEngine(RewritingTransport(server)),
        text: text,
        format: TranslationFormat.vtt,
        source: 'es',
        target: 'en',
      );
      expect(out.complete, isFalse);
      expect(out.error, isNotNull);
      expect(out.upToMs, 1000);
      expect(out.file, contains('Buenos días'));
    });
  });
}
