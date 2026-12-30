// Hits the real Google free endpoint. Off by default: `YORIN_LIVE_TRANSLATE=1 flutter test <this file>`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/translation/subtitle_translation.dart';
import 'package:yorin/data/translation/translation_cache.dart';
import 'package:yorin/data/translation/translation_engines.dart';
import 'package:yorin/data/translation/translation_http.dart';
import 'package:yorin/data/translation/translator.dart';
import 'package:yorin/domain/translation/segments.dart';

void main() {
  final live = Platform.environment['YORIN_LIVE_TRANSLATE'] == '1';

  test('a Japanese SRT through Google, tags and timings survive', () async {
    final text = File('test/data/translation/samples/sample_ja.srt').readAsStringSync();
    final out = await SubtitleTranslator(Translator(cache: MemoryTranslationCache())).translate(
      engine: GoogleFreeEngine(DioTranslationTransport()),
      text: text,
      format: TranslationFormat.srt,
      source: 'ja',
      target: 'en',
    );
    stdout.writeln(out.file);
    expect(out.complete, isTrue, reason: '${out.error}');
    expect(out.file, isNot(contains('おはよう')));
    expect(out.file, contains('00:01:05,250 --> 00:01:08,000'));
    expect(out.file, contains('{\\an8}'));
    expect(RegExp(r'-->').allMatches(out.file).length, 6);
  }, skip: !live);

  test('a Spanish VTT with Detect, a book paragraph with markup', () async {
    final tr = Translator(cache: MemoryTranslationCache());
    final e = GoogleFreeEngine(DioTranslationTransport());
    final vtt = File('test/data/translation/samples/sample_es.vtt').readAsStringSync();
    final out = await SubtitleTranslator(tr).translate(
      engine: e, text: vtt, format: TranslationFormat.vtt, source: 'auto', target: 'en');
    stdout.writeln(out.file);
    expect(out.complete, isTrue, reason: '${out.error}');
    expect(out.file, contains('<v Ana>'));
    expect(out.file, contains('line:90%'));
  }, skip: !live);
}
