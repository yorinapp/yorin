// The Android TV Translate side panel on a device set to a TV-sized screen (`adb shell wm size 1920x1080`, density
// 320), the app told it runs on a TV: opens from the player's action row, D-pad focus moves between the rows, Translate
// starts the subtitle translation, Back closes the panel.
//
//   flutter test integration_test/translation_tv_ui_test.dart -d <emulator> --flavor plain
// The host takes the screenshots on each `SHOT <name>` line.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrintSynchronously;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:yorin/app/router.dart';
import 'package:yorin/app/tv/is_television.dart';
import 'package:yorin/features/tv/tv_translate_panel.dart';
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
  return [
    for (var i = 0; i < lines.length; i++)
      '${i + 1}\n${t(i)} --> 00:00:${(i).toString().padLeft(2, '0')},900\n${lines[i]}\n',
  ].join('\n');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('TV Translate panel: open, D-pad focus, start, Back closes', (
    tester,
  ) async {
    final dir = (await tester.runAsync(() async {
      final d = await Directory.systemTemp.createTemp('yorin-player-ui');
      await File('${d.path}/clip.mp4')
          .writeAsBytes(base64Decode(demoClipBase64));
      await File('${d.path}/english.srt').writeAsString(_srt());
      return d;
    }))!;
    final out = (await tester.runAsync(
      () async =>
          Directory('${(await getTemporaryDirectory()).path}/translated-ui'),
    ))!;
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
    );
    // The platform channel says this is a TV (other calls fall through to nothing).
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(platformChannel, (call) async => call.method == 'isTelevision' ? true : null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(platformChannel, null));
    final app = await bootApp(
      tester,
      prepare: (s) async => s.set(TranslationKeys.target, 'es'),
      overrides: [
          playerTranslationHostProvider.overrideWithValue(
          PlayerTranslationHost(
            subtitles: SubtitleTranslator(
              Translator(cache: MemoryTranslationCache()),
            ),
            engineFor: (_) async => engine,
            selectWhenReady: () => true,
            saveWithDownloads: () => false,
            directory: () async => out,
          ),
        ),
      ],
    );
    unawaited(
      app.container
          .read(routerProvider)
          .push(
            Routes.player,
            extra: PlayerArgs(
              url: '${dir.path}/clip.mp4',
              title: 'Demo clip',
              subtitle: 'Colour bars',
              subtitles: [
                PlayerSubtitle(
                  url: Uri.file('${dir.path}/english.srt').toString(),
                  title: 'English',
                  language: 'en',
                ),
              ],
            ),
          ),
    );
    await pumpFor(tester, const Duration(seconds: 6));
    await shot(tester, 'tv-1-playing');

    // Wake the controls with the D-pad, then open the panel from the action row.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await pumpFor(tester, const Duration(seconds: 1));
    await shot(tester, 'tv-1b-controls');
    await tester.tap(find.byKey(const Key('player.translate')));
    await pumpFor(tester, const Duration(seconds: 1));
    expect(find.byType(TvTranslatePanel), findsOneWidget);
    await shot(tester, 'tv-2-panel');

    // D-pad: focus moves down the rows.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await pumpFor(tester, const Duration(milliseconds: 600));
    await shot(tester, 'tv-3-focus-on-to');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await pumpFor(tester, const Duration(milliseconds: 600));
    await shot(tester, 'tv-4-focus-on-translate');

    // Back closes it.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await pumpFor(tester, const Duration(seconds: 1));
    expect(find.byType(TvTranslatePanel), findsNothing);
    await shot(tester, 'tv-5-closed');

    // Open again and start: the player gets a translated track.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await pumpFor(tester, const Duration(seconds: 1));
    await tester.tap(find.byKey(const Key('player.translate')));
    await pumpFor(tester, const Duration(seconds: 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await pumpFor(tester, const Duration(seconds: 5));
    await shot(tester, 'tv-6-started');
    final done = engine.calls > 0;
    debugPrintSynchronously('engine called: $done');
    expect(done, isTrue);
  }, timeout: const Timeout(Duration(minutes: 6)));
}
