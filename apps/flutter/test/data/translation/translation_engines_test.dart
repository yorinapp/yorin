import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/translation/translation_cache.dart';
import 'package:yorin/data/translation/translation_engines.dart';
import 'package:yorin/data/translation/translation_secrets.dart';
import 'package:yorin/data/translation/translator.dart';
import 'package:yorin/domain/translation/llm.dart';
import 'package:yorin/domain/translation/providers.dart';

import 'mock_ai_server.dart';

void main() {
  late MockAiServer server;
  late RewritingTransport http;

  setUp(() async {
    server = await MockAiServer.start();
    http = RewritingTransport(server);
  });
  tearDown(() => server.close());

  const kind = TranslationContentKind.subtitles;
  final texts = ['こんにちは', '元気ですか?\nはい', 'ありがとう'];

  test('Google free: POST form body, parts split back in order', () async {
    final out = await GoogleFreeEngine(http).translate(
      TranslationRequest(texts: texts, source: 'ja', target: 'es', kind: kind),
    );
    expect(out, [for (final t in texts) '[XX] $t']);
    final r = server.requests.single;
    expect(r.method, 'POST');
    expect(r.path, startsWith('/translate_a/single?client=gtx&sl=ja&tl=es'));
    expect(r.headers['content-type'], startsWith('application/x-www-form-urlencoded'));
    expect(Uri.splitQueryString(r.body)['q'], texts.join('\n|||\n'));
  });

  test('Google free: a reply that loses the separators falls back to one request per segment', () async {
    server.googleDropsSeparators = true;
    final out = await GoogleFreeEngine(http).translate(
      TranslationRequest(texts: texts, source: 'auto', target: 'es', kind: kind),
    );
    expect(out, [for (final t in texts) '[XX] $t']);
    expect(server.requests.length, 1 + texts.length);
  });

  for (final id in ['openai', 'anthropic', 'gemini', 'groq', 'openrouter', 'deepseek']) {
    test('$id: request shape and reply parsing', () async {
      final p = translationProvider(id)!;
      final engine = LlmEngine(http, p, key: 'KEY1234');
      final out = await engine.translate(
        TranslationRequest(texts: texts, context: const ['before'], source: 'ja', target: 'es', kind: kind),
      );
      expect(out, [for (final t in texts) '[XX] $t']);
      final r = server.requests.single;
      final body = jsonDecode(r.body) as Map;
      switch (p.family) {
        case 'openai-chat':
          expect(r.headers['authorization'], 'Bearer KEY1234');
          expect(body['model'], p.defaultModel);
          expect((body['messages'] as List).length, 2);
        case 'anthropic-messages':
          expect(r.headers['x-api-key'], 'KEY1234');
          expect(r.headers['anthropic-version'], '2023-06-01');
          expect(body['max_tokens'], 8192);
          expect(body['system'], translationSystemPrompt(kind, 'ja', 'es'));
        case 'gemini':
          expect(r.headers['x-goog-api-key'], 'KEY1234');
          expect(r.path, contains(':generateContent'));
          expect(body['systemInstruction'], isNotNull);
      }
      expect(r.body, isNot(contains('KEY1234')));
    });
  }

  test('Other (OpenAI-compatible): the user base URL, no key header without a key', () async {
    final p = translationProvider('custom')!;
    final engine = LlmEngine(http, p, key: '', baseUrl: '${server.base}/v1/', model: 'my-model');
    final out = await engine.translate(TranslationRequest(texts: texts, source: 'auto', target: 'en', kind: kind));
    expect(out.length, 3);
    final r = server.requests.single;
    expect(r.path, '/v1/chat/completions');
    expect(r.headers.containsKey('authorization'), isFalse);
    expect((jsonDecode(r.body) as Map)['model'], 'my-model');
  });

  test('DeepL: free key host, source omitted for Detect, language check', () async {
    final engine = DeepLEngine(http, key: 'abc:fx');
    final out = await engine.translate(TranslationRequest(texts: texts, source: 'auto', target: 'es', kind: kind));
    expect(out.first, '[XX] こんにちは');
    expect(http.urls.single, startsWith('https://api-free.deepl.com/v2/translate'));
    expect(server.requests.single.headers['authorization'], 'DeepL-Auth-Key abc:fx');
    expect((jsonDecode(server.requests.single.body) as Map).containsKey('source_lang'), isFalse);
    await expectLater(
      DeepLEngine(http, key: 'k').translate(TranslationRequest(texts: texts, source: 'auto', target: 'th', kind: kind)),
      throwsA(isA<TranslationException>().having((e) => e.kind, 'kind', TranslationErrorKind.unsupported)),
    );
  });

  test('model list', () async {
    final p = translationProvider('openai')!;
    expect(await listProviderModels(http, p, baseUrl: '', key: 'k'), ['model-a', 'model-b']);
  });

  test('HTTP errors carry the provider message; 429 is rate limited', () async {
    final p = translationProvider('openai')!;
    server.failNext = 1;
    server.failStatus = 429;
    await expectLater(
      LlmEngine(http, p, key: 'k').translate(TranslationRequest(texts: texts, source: 'ja', target: 'en', kind: kind)),
      throwsA(
        isA<TranslationException>()
            .having((e) => e.kind, 'kind', TranslationErrorKind.rateLimited)
            .having((e) => e.message, 'message', 'mock failure 429'),
      ),
    );
  });

  group('Translator', () {
    test('caches, batches, retries a failed batch once', () async {
      final cache = MemoryTranslationCache();
      final tr = Translator(cache: cache);
      final engine = LlmEngine(http, translationProvider('openai')!, key: 'k');
      final many = [for (var i = 0; i < 90; i++) 'line $i'];
      server.failNext = 1;
      server.failStatus = 503;
      final seen = <int>[];
      final out = await tr.translate(
        engine: engine,
        texts: many,
        source: 'en',
        target: 'es',
        kind: kind,
        onTexts: (d) => seen.addAll(d.map((e) => e.$1)),
      );
      expect(out.complete, isTrue);
      expect(out.texts, [for (final t in many) '[XX] $t']);
      expect(seen.toSet().length, 90);
      // 90 lines at 40 a batch is 3 batches, plus the one retried.
      expect(server.requests.length, 4);
      // A second run costs nothing.
      server.requests.clear();
      final again = await tr.translate(engine: engine, texts: many, source: 'en', target: 'es', kind: kind);
      expect(again.complete, isTrue);
      expect(server.requests, isEmpty);
    });

    test('two failures leave a partial result that is not complete', () async {
      final tr = Translator(cache: MemoryTranslationCache());
      final engine = LlmEngine(http, translationProvider('openai')!, key: 'k');
      engine;
      final many = [for (var i = 0; i < 90; i++) 'line $i'];
      server.failNext = 1000;
      final out = await tr.translate(engine: engine, texts: many, source: 'en', target: 'es', kind: kind);
      expect(out.complete, isFalse);
      expect(out.error, isNotNull);
      expect(out.contiguous, lessThan(90));
    });

    test('Serbian (Latin) asks Google for Serbian and writes the answer in Latin', () async {
      final tr = Translator(cache: MemoryTranslationCache());
      final out = await tr.translate(
        engine: GoogleFreeEngine(http),
        texts: ['Здраво, Љубо!'],
        source: 'en',
        target: 'sr-Latn',
        kind: kind,
      );
      expect(out.texts, ['[XX] Zdravo, Ljubo!']);
      expect(server.requests.single.path, startsWith('/translate_a/single?client=gtx&sl=en&tl=sr&'));
    });

    test('empty segments come back untouched and are not sent', () async {
      final tr = Translator(cache: MemoryTranslationCache());
      final out = await tr.translate(
        engine: GoogleFreeEngine(http),
        texts: ['', 'hola', '  '],
        source: 'es',
        target: 'en',
        kind: kind,
      );
      expect(out.texts, ['', '[XX] hola', '  ']);
    });
  });

  test('the key store shows only the last four characters', () async {
    final s = MemoryTranslationKeyStore();
    await s.write('openai', 'sk-abcdef1234');
    expect(translationKeyLastFour((await s.read('openai'))!), '••••1234');
  });
}
