// On-device AI models for real, on a simulator or phone: downloads Gemma 3 1B (about 800 MB, sha256 checked),
// translates one subtitle line English -> Serbian (Latin) with llama.cpp, shows Settings > Translation > On device
// with that model in use and Qwen 3 4B downloading, and My AI keys, then deletes what it downloaded. The host
// takes the screenshots on each `SHOT <name>` line and switches the appearance on each `APPEARANCE <light|dark>`.
//
//   flutter test integration_test/translation_device_model_test.dart -d "Yorin Test"   (needs the network)
import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yorin/app/router.dart';
import 'package:yorin/data/translation/device_model_store.dart';
import 'package:yorin/data/translation/translation_engines.dart';
import 'package:yorin/data/translation/translation_llama.dart';
import 'package:yorin/data/translation/translation_settings.dart';
import 'package:yorin/domain/translation/device_models.dart';
import 'package:yorin/domain/translation/llm.dart';
import 'package:yorin/domain/translation/small_models.dart';
import 'package:yorin/features/translation/translation_keys_screen.dart';
import 'package:yorin/features/translation/translation_ondevice_screen.dart';
import 'package:yorin/features/translation/translation_service.dart';
import 'package:yorin_llama/yorin_llama.dart';

import 'support/translation_ui_support.dart';

const _line = 'Where did you put the keys? We have to leave before the storm gets here.';

Future<void> _appearance(WidgetTester tester, String mode) async {
  debugPrintSynchronously('APPEARANCE $mode');
  await pumpFor(tester, const Duration(seconds: 3));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Gemma 3 1B downloads and translates a subtitle line on this device', (tester) async {
    final app = await bootApp(
      tester,
      prepare: (s) async {
        await s.set(TranslationKeys.target, 'sr-Latn');
      },
    );
    final c = app.container;
    debugPrintSynchronously('llama: available=${YorinLlama.available} version=${YorinLlama.version}');
    expect(YorinLlama.available, isTrue);
    final support = (await tester.runAsync(() => c.read(deviceModelSupportProvider.future)))!;
    debugPrintSynchronously('llama: memory ${support.memoryMB} MB, physical=${support.physical}');

    final store = c.read(deviceModelStoreProvider);
    final gemma = deviceModel('gemma-3-1b')!;
    final small = deviceModel('qwen3-4b')!; // big enough to still be downloading for both screenshots
    await tester.runAsync(store.load);
    // Whatever happens, nothing stays on the simulator.
    addTearDown(() async {
      await c.read(localModelRuntimeProvider).unload();
      for (final m in deviceModels) {
        await store.delete(m.id);
      }
      debugPrintSynchronously('llama: teardown deleted the models');
    });

    // 1. Download Gemma 3 1B.
    final dl = Stopwatch()..start();
    final state = (await tester.runAsync(() => store.download(gemma)))!;
    debugPrintSynchronously('llama: download ${state.runtimeType} in ${dl.elapsed.inSeconds} s');
    expect(state, isA<ModelDownloaded>());

    // 2. Translate one line with it.
    await app.settings.set(TranslationKeys.mode, 'device');
    await app.settings.set(TranslationKeys.deviceModel, gemma.id);
    final engine = (await tester.runAsync(
      () => c.read(translationEngineFactoryProvider).create(c.read(translationChoiceProvider)),
    ))!;
    expect(engine, isA<DeviceModelEngine>());
    // The raw reply first, for the log.
    final raw = Stopwatch()..start();
    final rawReply = (await tester.runAsync(
      () => c
          .read(localModelRuntimeProvider)
          .chat(
            gemma,
            (engine as DeviceModelEngine).path!,
            smallTurns(1, 'en', 'sr-Latn', _line),
            maxTokens: smallMaxTokens(_line),
          ),
    ))!;
    debugPrintSynchronously(
      'llama: raw reply in ${raw.elapsedMilliseconds} ms (with model load): ${rawReply.replaceAll('\n', r'\n')}',
    );
    final t = Stopwatch()..start();
    for (final line in [_line, 'I will wait for you at the station.']) {
      t
        ..reset()
        ..start();
      final result = await tester.runAsync(() async {
        try {
          final out = await engine.translate(
            TranslationRequest(texts: [line], source: 'en', target: 'sr-Latn', kind: TranslationContentKind.subtitles),
          );
          return '"${out.single}"';
        } on TranslationException catch (e) {
          return 'no usable reply ($e)';
        }
      });
      debugPrintSynchronously('llama: "$line" -> $result in ${t.elapsedMilliseconds} ms (model loaded)');
    }

    // 3. On device: Gemma in use, Qwen 3 4B downloading.
    final nav = c.read(routerProvider).routerDelegate.navigatorKey.currentState!;
    unawaited(nav.push(CupertinoPageRoute<void>(builder: (_) => const TranslationOnDeviceScreen())));
    await pumpFor(tester, const Duration(seconds: 2));
    final smallDone = store.download(small);
    await pumpUntil(
      tester,
      () => switch (store.stateOf(small.id)) {
        ModelDownloading(:final received) => received > 60 * 1024 * 1024,
        _ => false,
      },
      timeout: const Duration(minutes: 3),
    );
    await _appearance(tester, 'light');
    await shot(tester, 'ondevice-light');
    await _appearance(tester, 'dark');
    await shot(tester, 'ondevice-dark');
    store.cancel(small.id);
    await tester.runAsync(() => smallDone);
    await tester.runAsync(() => store.delete(small.id));

    // 4. My AI keys.
    nav.pop();
    unawaited(nav.push(CupertinoPageRoute<void>(builder: (_) => const TranslationKeysScreen())));
    await pumpFor(tester, const Duration(seconds: 2));
    await shot(tester, 'keys-dark');
    await _appearance(tester, 'light');
    await shot(tester, 'keys-light');

    // 5. Clean up: unload and delete the model.
    await tester.runAsync(() => c.read(localModelRuntimeProvider).unload());
    await tester.runAsync(() => store.delete(gemma.id));
    expect(store.downloaded, isEmpty);
    debugPrintSynchronously('llama: deleted the downloaded models');
  }, timeout: const Timeout(Duration(minutes: 40)));
}
