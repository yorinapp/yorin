import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/translation/book_translation.dart';
import 'package:yorin/data/translation/translation_cache.dart';
import 'package:yorin/data/translation/translation_engines.dart';
import 'package:yorin/data/translation/translator.dart';
import 'package:yorin/features/novels/reader/novel_reader_translation.dart';
import 'package:yorin/features/novels/reader/novel_reader_web.dart';

import '../../data/translation/mock_ai_server.dart';

void main() {
  late MockAiServer server;
  setUp(() async => server = await MockAiServer.start());
  tearDown(() => server.close());

  test('translates the chapter from the reader page and applies it, then toggles the view', () async {
    final scripts = <String>[];
    final bridge = NovelReaderBridge()
      ..debugScript = scripts.add
      ..debugEvaluate = (js) async {
        if (js == NovelTranslationScripts.position) return '2';
        return jsonEncode([
          {'i': 0, 'tag': 'h1', 'text': 'Chapter 1', 'html': 'Chapter 1'},
          {'i': 1, 'tag': 'p', 'text': 'First para.', 'html': 'First <b>para</b>.'},
          {'i': 2, 'tag': 'p', 'text': 'Second', 'html': 'Second'},
          {'i': 3, 'tag': 'img', 'text': '', 'html': ''},
        ]);
      };
    var show = 'translated';
    final host = NovelTranslationHost(
      books: BookTranslator(Translator(cache: MemoryTranslationCache())),
      engineFor: (_) async => GoogleFreeEngine(RewritingTransport(server)),
      ahead: () => 1,
      show: () => show,
      setShow: (v) => show = v,
      rtl: (code) => code == 'ar',
    );
    final t = NovelReaderTranslation(host: host, bridge: bridge);
    await t.translateChapter(from: 'en', to: 'ar', mode: 'online');
    expect(t.status, NovelTranslationStatus.done);
    expect(t.translated, 3);
    expect(t.replacesText, isTrue);
    final applied = scripts.join('\n');
    expect(applied, contains('[XX] First <b>para</b>.'));
    expect(applied, contains('true);'), reason: 'rtl target');
    scripts.clear();
    t.setShow('both');
    expect(scripts.single, contains('"both"'));
    // Side by side: the translation first, then the original smaller and dimmed (iOS `NovelTranslationScript`).
    expect(scripts.single, contains('e._yt)+\'<span style="display:block;opacity:.55;font-size:.88em;margin-top:.35em">\'+e._yo'));
    expect(show, 'both');
    t.setShow('original');
    expect(t.replacesText, isFalse);
  });

  test('a failing service leaves a partial banner state with the paragraph it stopped at', () async {
    server.failNext = 100;
    final bridge = NovelReaderBridge()
      ..debugScript = (_) {}
      ..debugEvaluate = (js) async => js == NovelTranslationScripts.position
          ? '0'
          : jsonEncode([
              {'i': 0, 'tag': 'p', 'text': 'One', 'html': 'One'},
              {'i': 1, 'tag': 'p', 'text': 'Two', 'html': 'Two'},
            ]);
    final host = NovelTranslationHost(
      books: BookTranslator(Translator(cache: MemoryTranslationCache())),
      engineFor: (_) async => GoogleFreeEngine(RewritingTransport(server)),
      ahead: () => 1,
      show: () => 'translated',
      setShow: (_) {},
      rtl: (_) => false,
    );
    final t = NovelReaderTranslation(host: host, bridge: bridge);
    await t.translateChapter(from: 'en', to: 'es', mode: 'online');
    expect(t.status, NovelTranslationStatus.partial);
    expect(t.error?.kind, TranslationErrorKind.other);
    expect(t.upToBlock, 0);
  });
}
