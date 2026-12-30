import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/translation/book_translation.dart';
import 'package:yorin/data/translation/translation_cache.dart';
import 'package:yorin/data/translation/translation_engines.dart';
import 'package:yorin/data/translation/translator.dart';
import 'package:yorin/domain/translation/layout.dart';

import 'mock_ai_server.dart';

void main() {
  late MockAiServer server;
  setUp(() async => server = await MockAiServer.start());
  tearDown(() => server.close());

  final blocks = [
    const TranslationBookBlock(0, 'h1', 'Chapter 1', 'Chapter 1'),
    const TranslationBookBlock(1, 'p', 'First <b>paragraph</b>.', 'First <b>paragraph</b>.'),
    const TranslationBookBlock(2, 'img', '', ''),
    const TranslationBookBlock(3, 'p', 'Second one &amp; more.', 'Second one &amp; more.'),
    const TranslationBookBlock(4, 'hr', '', ''),
    const TranslationBookBlock(5, 'p', 'Third', 'Third'),
  ];

  test('the window around the position goes first, images and rules are untouched, tags survive', () async {
    final seen = <List<int>>[];
    final out = await BookTranslator(Translator(cache: MemoryTranslationCache())).translate(
      engine: GoogleFreeEngine(RewritingTransport(server)),
      blocks: blocks,
      source: 'en',
      target: 'es',
      position: 3,
      ahead: 1,
      onBlocks: (d) => seen.add(d.keys.toList()),
    );
    expect(out.complete, isTrue);
    expect(out.html.keys.toSet(), {0, 1, 3, 5});
    expect(seen.first, [3, 5]);
    expect(out.html[1], contains('<b>'));
    expect(out.html[3], contains('&amp;'));
    // Two requests: the window, then the rest.
    expect(server.requests.length, 2);
  });

  test('a failed rest says where it stopped', () async {
    server.failNext = 1000;
    final out = await BookTranslator(Translator(cache: MemoryTranslationCache())).translate(
      engine: GoogleFreeEngine(RewritingTransport(server)),
      blocks: blocks,
      source: 'en',
      target: 'es',
    );
    expect(out.complete, isFalse);
    expect(out.error, isNotNull);
    expect(out.upToBlock, 0);
  });
}
