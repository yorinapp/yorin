// contracts/fixtures/translation against its answer keys (iOS, Android and desktop check the same).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/translation/batch.dart';
import 'package:yorin/domain/translation/languages.dart';
import 'package:yorin/domain/translation/layout.dart';
import 'package:yorin/domain/translation/llm.dart';
import 'package:yorin/domain/translation/providers.dart';
import 'package:yorin/domain/translation/segments.dart';
import 'package:yorin/domain/translation/subtitle_file.dart';

/// `contracts/fixtures/translation`, from `apps/flutter` (where `flutter test` runs).
Map<String, dynamic> fixture(String name) =>
    jsonDecode(File('../../contracts/fixtures/translation/$name').readAsStringSync()) as Map<String, dynamic>;

List<Map<String, dynamic>> objs(Object? v) => (v as List).cast<Map<String, dynamic>>();
List<String> strs(Object? v) => (v as List).cast<String>();
List<int> ints(Object? v) => (v as List).cast<int>();
double dbl(Object? v) => (v as num).toDouble();
bool close(double a, double b) => (a - b).abs() <= 1e-9;

TranslationSegment seg(Map<String, dynamic> o) => TranslationSegment(
  text: o['text'] as String,
  prefix: o['prefix'] as String,
  suffix: o['suffix'] as String,
  tags: strs(o['tags']),
);

void main() {
  test('languages match the table', () {
    final f = fixture('languages.json');
    final rows = objs(f['languages']);
    expect(rows.length, translationLanguages.length);
    for (var i = 0; i < rows.length; i++) {
      final j = rows[i];
      final l = translationLanguages[i];
      expect(
        [l.code, l.name, l.google, l.deeplSource, l.deeplTarget, l.rtl, l.promptName, l.script],
        [j['code'], j['name'], j['google'], j['deeplSource'], j['deeplTarget'], j['rtl'], j['promptName'], j['script']],
      );
    }
    expect((f['auto'] as Map)['promptName'], translationAutoSourceName);
    for (final c in objs((f['appLanguage'] as Map)['cases'])) {
      expect(translationAppTarget(c['locale'] as String), c['target'], reason: '$c');
    }
  });

  test('serbian latin', () {
    final f = fixture('serbian-latin.json');
    final cases = objs(f['cases']);
    expect(cases, isNotEmpty);
    for (final c in cases) {
      expect(serbianLatin(c['text'] as String), c['latin'], reason: '$c');
    }
    for (final c in objs(f['scriptOutput'])) {
      expect(translationScriptOutput(c['text'] as String, c['target'] as String), c['result'], reason: '$c');
    }
    expect(translationBaseCode('sr-Latn'), 'sr');
    expect(translationBaseCode('zh-Hans'), 'zh-Hans');
  });

  test('protect, restore and round trip', () {
    final f = fixture('segment.json');
    for (final c in objs(f['protect'])) {
      final fmt = TranslationFormat.of(c['format'] as String)!;
      final s = protectSegment(c['raw'] as String, fmt);
      expect(s, seg(c['segment'] as Map<String, dynamic>), reason: '$c');
      expect(restoreSegment(s, s.text, fmt), c['roundTrip'], reason: '$c');
    }
    for (final c in objs(f['restore'])) {
      final fmt = TranslationFormat.of(c['format'] as String)!;
      expect(
        restoreSegment(seg(c['segment'] as Map<String, dynamic>), c['translated'] as String, fmt),
        c['raw'],
        reason: '$c',
      );
    }
    (f['breaks'] as Map).forEach((k, v) => expect(TranslationFormat.of(k as String)!.lineBreak, v));
  });

  test('subtitle files', () {
    for (final c in objs(fixture('segment.json')['files'])) {
      final name = c['name'];
      final fmt = TranslationFormat.of(c['format'] as String)!;
      final file = TranslationSubtitleFile(c['input'] as String, fmt);
      expect(file.cues, strs(c['cues']), reason: '$name');
      final segs = file.cues.map((r) => protectSegment(r, fmt)).toList();
      expect(segs.map((s) => s.text).toList(), strs(c['segments']), reason: '$name');
      expect(file.write([for (final s in segs) restoreSegment(s, s.text, fmt)]), c['identityOutput'], reason: '$name');
      final tr = c['translations'] as Map;
      final out = [
        for (var i = 0; i < segs.length; i++) restoreSegment(segs[i], (tr['$i'] as String?) ?? segs[i].text, fmt),
      ];
      expect(file.write(out), c['output'], reason: '$name');
    }
  });

  List<TranslationSegmentText> segTexts(Object? v) => [
    for (final o in objs(v)) TranslationSegmentText(o['id'] as int, o['text'] as String),
  ];

  TranslationBatchOptions options(Object? v) {
    if (v is String) return TranslationBatchOptions.preset(v)!;
    final o = v as Map;
    return TranslationBatchOptions(
      maxChars: o['maxChars'] as int,
      maxSegments: o['maxSegments'] as int,
      contextLines: o['contextLines'] as int,
      separatorCost: o['separatorCost'] as int,
    );
  }

  test('batches', () {
    final f = fixture('batch.json');
    (f['presets'] as Map).forEach((k, v) => expect(TranslationBatchOptions.preset(k as String), options(v)));
    for (final c in objs(f['cases'])) {
      final got = batchSegments(segTexts(c['segments']), options(c['options']));
      final want = objs(c['batches']);
      expect(got.length, want.length, reason: '${c['name']}');
      for (var i = 0; i < got.length; i++) {
        expect(
          [got[i].ids, got[i].chars, got[i].contextIds],
          [ints(want[i]['ids']), want[i]['chars'], ints(want[i]['contextIds'])],
          reason: '${c['name']}',
        );
      }
    }
    for (final c in objs(f['assemble'])) {
      final tr = {for (final e in (c['translated'] as Map).entries) int.parse(e.key as String): e.value as String};
      expect(assembleTranslations(segTexts(c['segments']), tr), strs(c['texts']));
    }
  });

  test('llm prompt and replies', () {
    final f = fixture('llm.json');
    expect(translationSystemTemplate, f['systemTemplate']);
    (f['kinds'] as Map).forEach(
      (k, v) => expect(TranslationContentKind.values.byName(k as String).promptDescription, v),
    );
    for (final c in objs(f['prompts'])) {
      final kind = TranslationContentKind.values.byName(c['kind'] as String);
      expect(translationSystemPrompt(kind, c['source'] as String, c['target'] as String), c['system']);
    }
    for (final c in objs(f['userMessages'])) {
      expect(translationUserMessage(strs(c['texts']), strs(c['context'])), c['user']);
    }
    for (final c in objs(f['parseReply'])) {
      final r = parseTranslationReply(c['reply'] as String, c['count'] as int);
      if (c['error'] != null) {
        expect(r.error?.name, c['error'], reason: '${c['name']}');
      } else {
        expect(r.texts, strs(c['texts']), reason: '${c['name']}');
      }
    }
  });

  test('google free', () {
    final f = fixture('google-free.json');
    expect(googleUrlTemplate, f['urlTemplate']);
    expect(googleSeparator, f['separator']);
    for (final c in objs(f['requests'])) {
      final r = googleTranslateRequest(strs(c['texts']), c['sl'] as String, c['tl'] as String);
      final w = c['request'] as Map;
      expect([r.method, r.url, r.contentType, r.body], [w['method'], w['url'], w['contentType'], w['body']]);
    }
    for (final c in objs(f['parse'])) {
      final r = parseGoogleTranslate(c['body'] as String, c['count'] as int);
      if (c['error'] != null) {
        expect(r.error, c['error'], reason: '${c['name']}');
      } else {
        expect(r.texts, strs(c['texts']), reason: '${c['name']}');
        expect(r.detected, c['detected'], reason: '${c['name']}');
      }
    }
    for (final c in objs(f['split'])) {
      expect(splitGoogleSeparated(c['text'] as String), strs(c['parts']), reason: '$c');
    }
  });

  test('cache keys', () {
    for (final c in objs(fixture('cache-key.json')['cases'])) {
      expect(
        translationCacheKey(
          c['text'] as String,
          c['source'] as String,
          c['target'] as String,
          c['engine'] as String,
          c['model'] as String,
        ),
        c['key'],
        reason: '$c',
      );
    }
  });

  test('books', () {
    final f = fixture('books.json');
    final blocks = [
      for (final b in objs(f['blocks']))
        TranslationBookBlock(b['index'] as int, b['tag'] as String, b['text'] as String, b['html'] as String),
    ];
    final got = bookSegments(blocks);
    final want = objs(f['segments']);
    expect(got.length, want.length);
    for (var i = 0; i < got.length; i++) {
      expect(got[i].index, want[i]['index']);
      expect(got[i].segment, want[i]['skip'] == true ? isNull : seg(want[i]), reason: '${want[i]}');
    }
    for (final r in objs(f['restore'])) {
      final s = got.firstWhere((g) => g.index == r['index']).segment!;
      expect(restoreSegment(s, r['translated'] as String, TranslationFormat.html), r['html']);
    }
    for (final w in objs(f['window'])) {
      expect(
        bookAheadWindow(blocks, w['position'] as int, ints(w['done']).toSet(), w['k'] as int),
        ints(w['translate']),
        reason: '$w',
      );
    }
  });

  test('manga', () {
    final f = fixture('manga.json');
    for (final c in objs(f['pages'])) {
      final p = c['page'] as Map;
      final page = TranslationPage(dbl(p['width']), dbl(p['height']), [
        for (final l in objs(p['lines']))
          TranslationOcrLine(
            dbl(l['x']),
            dbl(l['y']),
            dbl(l['w']),
            dbl(l['h']),
            l['text'] as String,
            dbl(l['confidence']),
          ),
      ]);
      final got = mangaBalloons(
        page,
        TranslationReadingMode.values.byName(c['mode'] as String),
        minConfidence: dbl(c['minConfidence']),
        gapFactor: dbl(c['gapFactor']),
      );
      final want = objs(c['balloons']);
      expect(got.length, want.length, reason: '${c['name']}');
      for (var i = 0; i < got.length; i++) {
        final g = got[i];
        final w = want[i];
        expect(
          [g.id, g.text, g.vertical, g.lines],
          [w['id'], w['text'], w['vertical'], ints(w['lines'])],
          reason: '${c['name']}',
        );
        expect(
          close(g.x, dbl(w['x'])) && close(g.y, dbl(w['y'])) && close(g.w, dbl(w['w'])) && close(g.h, dbl(w['h'])),
          isTrue,
          reason: '${c['name']}',
        );
      }
    }
    for (final c in objs(f['fit'])) {
      final r = fitLettering(
        TranslationFitInput(
          width: dbl(c['width']),
          height: dbl(c['height']),
          text: c['text'] as String,
          charWidthRatio: dbl(c['charWidthRatio']),
          lineHeight: dbl(c['lineHeight']),
          padding: dbl(c['padding']),
          minSize: c['minSize'] as int,
          maxSize: c['maxSize'] as int,
        ),
      );
      final w = c['result'] as Map;
      expect(
        [r.fontSize, r.lines, r.overflow, r.rtl],
        [w['fontSize'], strs(w['lines']), w['overflow'], w['rtl']],
        reason: '$c',
      );
    }
  });

  test('providers', () {
    final f = fixture('providers.json');
    expect(deeplFreeBaseUrl, f['deeplFreeBaseUrl']);
    final rows = objs(f['providers']);
    expect(rows.length, translationProviders.length);
    for (var i = 0; i < rows.length; i++) {
      final j = rows[i];
      final p = translationProviders[i];
      expect(
        [
          p.id,
          p.name,
          p.mode,
          p.family,
          p.baseUrl,
          p.baseUrlEditable,
          p.key,
          p.defaultModel,
          p.modelsPath,
          p.jsonMode,
          p.freeTier,
          p.keyUrl,
          p.batch,
        ],
        [
          j['id'],
          j['name'],
          j['mode'],
          j['family'],
          j['baseUrl'],
          j['baseUrlEditable'],
          j['key'],
          j['defaultModel'],
          j['modelsPath'],
          j['jsonMode'],
          j['freeTier'],
          j['keyUrl'],
          j['batch'],
        ],
      );
    }
    for (final c in objs(f['requests'])) {
      final r = llmTranslationRequest(
        translationProvider(c['provider'] as String)!,
        baseUrl: c['baseUrl'] as String,
        model: c['model'] as String,
        key: c['key'] as String,
        system: c['system'] as String,
        user: c['user'] as String,
      )!;
      final w = c['request'] as Map;
      expect(r.url, w['url'], reason: '$c');
      expect(r.headers, w['headers'], reason: '$c');
      expect(jsonDecode(jsonEncode(r.body)), w['body'], reason: '$c');
    }
    for (final c in objs(f['deeplRequests'])) {
      final r = deeplTranslationRequest(
        c['key'] as String,
        strs(c['texts']),
        c['source'] as String,
        c['target'] as String,
      )!;
      final w = c['request'] as Map;
      expect(r.url, w['url'], reason: '$c');
      expect(r.headers, w['headers'], reason: '$c');
      expect(jsonDecode(jsonEncode(r.body)), w['body'], reason: '$c');
    }
    for (final c in objs(f['extract'])) {
      expect(extractTranslationReply(c['family'] as String, c['response']), c['result'], reason: '$c');
    }
  });

  test('backup settings', () {
    final f = fixture('backup-keys.json');
    final rows = objs(f['keys']);
    expect(rows.length, translationSettingKeys.length);
    for (var i = 0; i < rows.length; i++) {
      final j = rows[i];
      final k = translationSettingKeys[i];
      expect(
        [k.key, k.type, k.defaultValue, k.min, k.max, k.step, k.values],
        [j['key'], j['type'], j['default'], j['min'], j['max'], j['step'], j['values'] is List ? j['values'] : null],
      );
    }
    for (final c in objs(f['normalize'])) {
      final r = normalizeTranslationSetting(c['key'] as String, c['value'], c['current']);
      if (c['skip'] == true) {
        expect(r.skip, isTrue, reason: '$c');
        continue;
      }
      final want = c['result'];
      if (want is double) {
        expect(close((r.value as num).toDouble(), want), isTrue, reason: '$c');
      } else {
        expect(r.value, want, reason: '$c');
      }
    }
  });
}
