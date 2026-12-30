// The player's subtitle menu > Translate… on a device: a local demo clip with an external SRT, a translation engine
// that fails part way (partial banner with Retry), then completes (a "(translated)" track, selected).
//
//   flutter test integration_test/translation_player_ui_test.dart -d <emulator> --flavor plain
// The host takes the screenshots on each `SHOT <name>` line.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:yorin/app/router.dart';
import 'package:yorin/app/routes.dart';
import 'package:yorin/data/translation/player_translation_host.dart';
import 'package:yorin/data/translation/subtitle_translation.dart';
import 'package:yorin/data/translation/translation_cache.dart';
import 'package:yorin/data/translation/translation_settings.dart';
import 'package:yorin/data/translation/translator.dart';
import 'package:yorin/features/translation/translation_service.dart';
import 'package:yorin/player/player_args.dart';

import 'support/demo_clip.dart';
import 'support/translation_ui_support.dart';

String _srt() {
  const lines = [
    'Good morning, everyone.',
    'Did you sleep well?',
    'The train leaves at nine.',
    'We should hurry.',
    'Look, the sea is beautiful today.',
    'Let us have breakfast first.',
    'I will buy the tickets.',
    'Wait for me at the gate.',
    'This is going to be a long trip.',
    'Do not forget your umbrella.',
    'It might rain in the evening.',
    'See you at the station.',
  ];
  String t(int s) => '00:00:${s.toString().padLeft(2, '0')},000';
  return [for (var i = 0; i < lines.length; i++) '${i + 1}\n${t(i)} --> 00:00:${(i).toString().padLeft(2, '0')},900\n${lines[i]}\n'].join('\n');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Translate… in the subtitle menu: partial banner, Retry, translated track', (tester) async {
    final dir = (await tester.runAsync(() async {
      final d = await Directory.systemTemp.createTemp('yorin-player-ui');
      await File('${d.path}/clip.mp4').writeAsBytes(base64Decode(demoClipBase64));
      await File('${d.path}/english.srt').writeAsString(_srt());
      return d;
    }))!;
    final out = (await tester.runAsync(() async => Directory('${(await getTemporaryDirectory()).path}/translated-ui')))!;
    final engine = DictEngine(
      dictionary: {
        'Good morning': 'Buenos dias a todos.',
        'sleep well': 'Dormiste bien?',
        'train leaves': 'El tren sale a las nueve.',
        'hurry': 'Deberiamos darnos prisa.',
        'sea is': 'Mira, el mar esta hermoso hoy.',
        'breakfast': 'Primero desayunemos.',
        'tickets': 'Yo comprare los billetes.',
        'Wait for me': 'Esperame en la puerta.',
        'long trip': 'Va a ser un viaje largo.',
        'umbrella': 'No olvides tu paraguas.',
        'rain': 'Podria llover por la tarde.',
        'station': 'Nos vemos en la estacion.',
      },
      failAfter: 1,
      maxSegments: 3,
    );
    final app = await bootApp(tester, prepare: (s) async => s.set(TranslationKeys.target, 'es'), overrides: [
      playerTranslationHostProvider.overrideWithValue(PlayerTranslationHost(
        subtitles: SubtitleTranslator(Translator(cache: MemoryTranslationCache())),
        engineFor: (_) async => engine,
        selectWhenReady: () => true,
        saveWithDownloads: () => false,
        directory: () async => out,
      )),
    ]);
    unawaited(app.container.read(routerProvider).push(
      Routes.player,
      extra: PlayerArgs(
        url: '${dir.path}/clip.mp4',
        title: 'Demo clip',
        subtitle: 'Colour bars',
        subtitles: [PlayerSubtitle(url: Uri.file('${dir.path}/english.srt').toString(), title: 'English', language: 'en')],
      ),
    ));
    await pumpFor(tester, const Duration(seconds: 6));
    await shot(tester, 'player-1-playing');

    // Audio and subtitles sheet, then Translate…
    await tapText(tester, 'Audio & Subs');
    await shot(tester, 'player-2-subtitle-menu');
    await tapText(tester, 'Translate…');
    await shot(tester, 'player-3-translate-sheet');
    await tapText(tester, 'Translate');
    await pumpUntil(tester, () => find.textContaining('Retry').evaluate().isNotEmpty, timeout: const Duration(seconds: 30));
    // The sheet's list scrolls: bring the banner into view.
    await tester.drag(find.text('Custom'), const Offset(0, -700));
    await pumpFor(tester, const Duration(seconds: 1));
    await shot(tester, 'player-4-partial-banner');

    // The service recovers; Retry finishes it and the translated track is selected.
    engine.failAfter = null;
    await tapText(tester, 'Retry');
    await pumpUntil(tester, () => find.textContaining('(translated)').evaluate().isNotEmpty, timeout: const Duration(seconds: 30));
    await tester.drag(find.text('Custom'), const Offset(0, -700));
    await pumpFor(tester, const Duration(seconds: 1));
    await shot(tester, 'player-5-translated-track');
    expect(find.textContaining('(translated)'), findsWidgets);

    // Close the sheet, play the clip again: the translated cues show on the video.
    await tapText(tester, 'Done');
    final dpr = tester.view.devicePixelRatio;
    await tester.tapAt(Offset(540 / dpr, 447 / dpr));
    await pumpFor(tester, const Duration(seconds: 4));
    await shot(tester, 'player-6-translated-on-video');
  }, timeout: const Timeout(Duration(minutes: 8)));
}
