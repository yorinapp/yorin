import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/translation/player_translation_host.dart';
import 'package:yorin/data/translation/subtitle_translation.dart';
import 'package:yorin/data/translation/translation_cache.dart';
import 'package:yorin/data/translation/translation_engines.dart';
import 'package:yorin/data/translation/translator.dart';
import 'package:yorin/domain/media/media.dart';
import 'package:yorin/domain/translation/batch.dart';
import 'package:yorin/player/playback_session.dart';
import 'package:yorin/player/player_model.dart';
import 'package:yorin/player/player_platform.dart';
import 'package:yorin/player/player_settings.dart';

import 'fake_engine.dart';

class _Engine extends TranslationEngine {
  _Engine({this.failAfter});
  int? failAfter;
  int calls = 0;

  @override
  String get engineId => 'fake';
  @override
  String get model => '';
  @override
  TranslationBatchOptions get batchOptions =>
      const TranslationBatchOptions(maxChars: 40, maxSegments: 2, contextLines: 0, separatorCost: 0);
  @override
  int get concurrency => 1;

  @override
  Future<List<String>> translate(TranslationRequest r) async {
    calls++;
    if (failAfter != null && calls > failAfter!) throw const TranslationException(TranslationErrorKind.rateLimited, 'slow down');
    return [for (final t in r.texts) 'ES $t'];
  }
}

String _srt(int n) => [
  for (var i = 0; i < n; i++)
    '${i + 1}\n00:${(i ~/ 60).toString().padLeft(2, '0')}:${(i % 60).toString().padLeft(2, '0')},000 --> 00:${(i ~/ 60).toString().padLeft(2, '0')}:${(i % 60).toString().padLeft(2, '0')},900\nline $i\n',
].join('\n');

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('yorin-trans-'));
  tearDown(() => tmp.deleteSync(recursive: true));

  PlayerModel model(_Engine engine, {bool select = true}) {
    final host = PlayerTranslationHost(
      subtitles: SubtitleTranslator(Translator(cache: MemoryTranslationCache())),
      engineFor: (_) async => engine,
      selectWhenReady: () => select,
      saveWithDownloads: () => true,
      directory: () async => Directory('${tmp.path}/out'),
    );
    final files = {'https://x/en.srt': _srt(12)};
    return PlayerModel(
      session: PlaybackSession(
        title: 'Demo',
        kind: PlayerMediaKind.anime,
        episodes: const [PlayerEpisode(id: 1, number: 1)],
        startEpisodeId: 1,
        resolve: (_) async => [
          MediaStream(
            url: 'https://x/v.mkv',
            label: 'A',
            container: StreamContainer.mkv,
            subtitles: const [SubtitleRef(url: 'https://x/en.srt', label: 'English', lang: 'en')],
          ),
        ],
      ),
      engine: FakeEngine(startsOnOpen: false),
      settings: PlayerSettings()..onlineSubtitlesAuto = false,
      platform: PlayerPlatform.basic(),
      deps: PlayerDeps(
        fetch: (url, _) async =>
            url.startsWith('file:') ? File(Uri.parse(url).toFilePath()).readAsBytes() : utf8.encode(files[url] ?? ''),
        translation: host,
      ),
      autoTimers: false,
    );
  }

  Future<void> settle() async {
    for (var i = 0; i < 30; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  test('translating adds a "(translated)" track, selects it and writes the file in its format', () async {
    final m = model(_Engine());
    await m.start();
    await settle();
    final source = m.translatableSubtitle!;
    await m.translateSubtitle(source, from: 'en', to: 'es', mode: 'online');
    await settle();
    final st = m.subtitleTranslation;
    expect(st.status, SubtitleTranslationStatus.done);
    expect(m.customSubtitles.single.label, 'Spanish (translated)');
    expect(m.selectedSubtitle, m.customSubtitles.single);
    final file = File(Uri.parse(m.customSubtitles.single.url).toFilePath());
    final text = file.readAsStringSync();
    expect(text, contains('00:00:01,000 --> 00:00:01,900'));
    expect(text, contains('ES line 1'));
    expect(m.cues?.active(1200).single.text, 'ES line 1');
    // The translated track is not offered as the next thing to translate.
    expect(m.translatableSubtitle, source);
  });

  test('a failing engine leaves a partial track with the place it stopped and Retry continues', () async {
    final engine = _Engine(failAfter: 2);
    final m = model(engine);
    await m.start();
    await settle();
    await m.translateSubtitle(m.translatableSubtitle!, from: 'en', to: 'es', mode: 'online', startAtMs: 0);
    await settle();
    final st = m.subtitleTranslation;
    expect(st.status, SubtitleTranslationStatus.partial);
    expect(st.error?.kind, TranslationErrorKind.rateLimited);
    expect(st.upToMs, isNotNull);
    expect(st.upToMs, greaterThan(0));
    final partial = File(Uri.parse(m.customSubtitles.single.url).toFilePath()).readAsStringSync();
    expect(partial, contains('ES line 0'));
    expect(partial, contains('line 11'));
    expect(partial, isNot(contains('ES line 11')));
    // The service recovered: Retry finishes the rest.
    engine.failAfter = null;
    await m.retrySubtitleTranslation();
    await settle();
    expect(m.subtitleTranslation.status, SubtitleTranslationStatus.done);
    final done = File(Uri.parse(m.customSubtitles.single.url).toFilePath()).readAsStringSync();
    expect(done, contains('ES line 11'));
  });
}
