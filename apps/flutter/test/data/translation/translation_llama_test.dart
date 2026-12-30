// "On device" with an AI model: one plain request per line, a failed line asked once more with examples, and a line
// that still fails kept as it was (a fake runtime here; the desktop app's tests/chat_device.rs has the same cases).
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/translation/device_model_store.dart';
import 'package:yorin/data/translation/translation_cache.dart';
import 'package:yorin/data/translation/translation_engines.dart';
import 'package:yorin/data/translation/translation_http.dart';
import 'package:yorin/data/translation/translation_llama.dart';
import 'package:yorin/data/translation/translation_ondevice.dart';
import 'package:yorin/data/translation/translation_secrets.dart';
import 'package:yorin/data/translation/translator.dart';
import 'package:yorin/domain/translation/device_models.dart';
import 'package:yorin/domain/translation/llm.dart';
import 'package:yorin/features/translation/translation_service.dart';
import 'package:yorin_llama/yorin_llama.dart';

typedef Turns = List<(String, String)>;

class FakeRuntime implements LocalModelRuntime {
  /// Answers in order; the last one repeats.
  FakeRuntime(List<String> replies) : replies = [...replies];

  final List<String> replies;
  final seen = <(String, Turns, int)>[];
  int unloads = 0;

  @override
  Future<String> chat(DeviceModel model, String path, Turns turns, {required int maxTokens, bool Function()? isCancelled}) async {
    seen.add((model.id, turns, maxTokens));
    return replies.length > 1 ? replies.removeAt(0) : replies.first;
  }

  @override
  Future<void> unload() async => unloads++;
}

class BrokenRuntime implements LocalModelRuntime {
  int calls = 0;
  @override
  Future<String> chat(DeviceModel model, String path, Turns turns, {required int maxTokens, bool Function()? isCancelled}) async {
    calls++;
    throw const LlamaException('The model failed');
  }

  @override
  Future<void> unload() async {}
}

final gemma = deviceModel('gemma-3-1b')!;

/// A loaded model whose chats finish when the test says so.
class FakeModel implements LlamaModel {
  final pending = <Completer<String>>[];
  bool disposed = false;
  int cancels = 0;

  @override
  bool get isDisposed => disposed;

  @override
  Future<String> chatTurns(Turns turns, {int maxTokens = 0, double temperature = 0, bool Function()? isCancelled}) {
    final c = Completer<String>();
    pending.add(c);
    if (isCancelled != null) {
      Timer.periodic(const Duration(milliseconds: 5), (t) {
        if (c.isCompleted) return t.cancel();
        if (isCancelled()) {
          t.cancel();
          cancels++;
          c.completeError(const LlamaCancelled());
        }
      });
    }
    return c.future;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    for (final c in pending) {
      if (!c.isCompleted) c.completeError(const LlamaCancelled());
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Future<TranslationOutcome> _translate(LocalModelRuntime rt, List<String> texts, {TranslationCache? cache}) =>
    Translator(cache: cache ?? MemoryTranslationCache()).translate(
      engine: DeviceModelEngine(rt, gemma, '/models/gemma.gguf'),
      texts: texts,
      source: 'en',
      target: 'sr-Latn',
      kind: TranslationContentKind.manga,
    );

class _Unused implements TranslationKeyStore, TranslationTransport, OnDeviceBackend {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every line is its own plain request', () async {
    final rt = FakeRuntime(['Dobro jutro.', 'Kako si?']);
    final out = await _translate(rt, ['Good morning.', 'How are you?']);
    expect(out.error, isNull);
    expect(out.texts, ['Dobro jutro.', 'Kako si?']);
    expect(rt.seen.length, 2);
    expect(rt.seen[0].$1, 'gemma-3-1b');
    expect(rt.seen[0].$2, [
      (
        'system',
        'You translate comic dialogue from English to Serbian (Latin script). Reply with the translation only.',
      ),
      ('user', 'Good morning.'),
    ]);
    expect(rt.seen[0].$3, 'Good morning.'.length + 32);
    expect(rt.seen[1].$2[1].$2, 'How are you?');
  });

  test('lines without letters are not sent', () async {
    final rt = FakeRuntime(['Čekaj!']);
    final out = await _translate(rt, ['...', 'Wait!', '?!']);
    expect(out.texts, ['...', 'Čekaj!', '?!']);
    expect(rt.seen.length, 1);
  });

  test('a failed line is asked again with examples', () async {
    // First a copy of the original, then a good answer.
    final rt = FakeRuntime(['Where are you going now?', 'Kuda sada ideš?']);
    final out = await _translate(rt, ['Where are you going now?']);
    expect(out.texts, ['Kuda sada ideš?']);
    expect(rt.seen.length, 2);
    expect(rt.seen[0].$2.length, 2);
    expect(rt.seen[1].$2.length, 8, reason: 'system, three example pairs, the line');
    expect(rt.seen[1].$2[0].$2, endsWith('Write in the Latin alphabet only, never in Cyrillic.'));
    expect(rt.seen[1].$2[1], ('user', 'Where are you going?'));
  });

  test('a line that fails twice stays as it was, is not cached, and the batch goes on', () async {
    final rt = FakeRuntime(['Sure! Here you go.', '', 'Čekaj!']);
    final cache = MemoryTranslationCache();
    final out = await _translate(rt, ['How could you?!', 'Wait!'], cache: cache);
    // "Sure! Here you go." is English, the retry is empty: the first line stays; the second is translated.
    expect(out.error, isNull);
    expect(out.texts, ['How could you?!', 'Čekaj!']);
    expect(cache.values.values, ['Čekaj!']);
  });

  test('a Cyrillic answer is the last resort, in Latin', () async {
    final rt = FakeRuntime(['Чекај!']);
    final out = await _translate(rt, ['Wait!']);
    expect(out.texts, ['Čekaj!']);
    expect(rt.seen.length, 2);
  });

  test('a chat error fails the batch', () async {
    final out = await _translate(BrokenRuntime(), ['Hello there']);
    expect(out.texts, [null]);
    expect(out.error?.kind, TranslationErrorKind.unavailable);
  });

  test('other device ids still use the system translator', () async {
    final dir = Directory.systemTemp.createTempSync('yorin-models');
    addTearDown(() => dir.deleteSync(recursive: true));
    final rt = FakeRuntime(['']);
    final unused = _Unused();
    final factory = TranslationEngineFactory(
      unused,
      unused,
      unused,
      models: DeviceModelStore(directory: Future.value(dir)),
      runtime: rt,
    );
    for (final id in ['', 'gemma-3-270m']) {
      final e = await factory.create(TranslationEngineChoice(mode: 'device', deviceModel: id));
      expect(e, isA<MlKitEngine>(), reason: id);
    }
    expect(
      await factory.create(const TranslationEngineChoice(mode: 'device', deviceModel: 'gemma-3-1b')),
      isA<DeviceModelEngine>(),
    );
    expect(rt.seen, isEmpty);
  });

  test('Qwen gets /no_think and its thinking is stripped', () async {
    final rt = FakeRuntime(['<think>\n\n</think>\nZdravo']);
    final e = DeviceModelEngine(rt, deviceModel('qwen3-1.7b')!, '/m');
    expect(
      await e.translate(
        const TranslationRequest(
          texts: ['Hello'],
          source: 'en',
          target: 'sr-Latn',
          kind: TranslationContentKind.subtitles,
        ),
      ),
      ['Zdravo'],
    );
    expect(rt.seen.single.$2.first.$2, endsWith('Reply with the translation only.\n/no_think'));
    expect(e.engineId, 'device');
    expect(e.concurrency, 1);
    expect(e.batchOptions.contextLines, 0);
  });

  test('needs the model on the device', () async {
    final e = DeviceModelEngine(FakeRuntime(['']), gemma, null);
    expect(
      () => e.prepare('en', 'sr-Latn'),
      throwsA(isA<TranslationException>().having((x) => x.kind, 'kind', TranslationErrorKind.unavailable)),
    );
  });

  group('LlamaRuntime', () {
    late List<FakeModel> loaded;
    late List<int> contexts;
    final original = LlamaRuntime.loader;

    setUp(() {
      loaded = [];
      contexts = [];
      LlamaRuntime.loader = (path, {required contextTokens, required gpuLayers, required threads}) async {
        contexts.add(contextTokens);
        final m = FakeModel();
        loaded.add(m);
        return m;
      };
    });
    tearDown(() => LlamaRuntime.loader = original);

    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

    test('a memory warning waits for the running chat, then unloads', () async {
      final rt = LlamaRuntime();
      final reply = rt.chat(gemma, '/m', [('user', 'Hi')], maxTokens: 8);
      await settle();
      rt.didHaveMemoryPressure();
      await settle();
      expect(loaded.single.disposed, isFalse, reason: 'no fake cancel under a running chat');
      loaded.single.pending.single.complete('Zdravo');
      expect(await reply, 'Zdravo');
      await settle();
      expect(loaded.single.disposed, isTrue);
      expect(rt.isLoaded, isFalse);
    });

    test('a memory warning with nothing running unloads at once', () async {
      final rt = LlamaRuntime();
      final reply = rt.chat(gemma, '/m', [('user', 'Hi')], maxTokens: 8);
      await settle();
      loaded.single.pending.single.complete('Zdravo');
      await reply;
      rt.didHaveMemoryPressure();
      await settle();
      expect(loaded.single.disposed, isTrue);
    });

    test('the idle unload waits until no chat runs', () async {
      final rt = LlamaRuntime(idle: const Duration(milliseconds: 30));
      final a = rt.chat(gemma, '/m', [('user', 'A')], maxTokens: 8);
      final b = rt.chat(gemma, '/m', [('user', 'B')], maxTokens: 8);
      await settle();
      final model = loaded.single;
      model.pending[0].complete('a');
      await a;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(model.disposed, isFalse, reason: 'B still runs');
      model.pending[1].complete('b');
      expect(await b, 'b');
      expect(model.disposed, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(model.disposed, isTrue);
      expect(loaded.length, 1, reason: 'both chats used one model');
    });

    test('isCancelled stops the running chat', () async {
      final rt = LlamaRuntime();
      var stop = false;
      final reply = rt.chat(gemma, '/m', [('user', 'Hi')], maxTokens: 8, isCancelled: () => stop);
      await settle();
      stop = true;
      await expectLater(reply, throwsA(isA<LlamaCancelled>()));
      expect(loaded.single.cancels, 1);
      expect(loaded.single.disposed, isFalse, reason: 'the model stays for the next page');
    });

    test('the context follows the catalogue on Android and is at most 2048 on iOS', () async {
      final rt = LlamaRuntime();
      final reply = rt.chat(gemma, '/m', [('user', 'Hi')], maxTokens: 8);
      await settle();
      loaded.single.pending.single.complete('x');
      await reply;
      expect(contexts, [deviceModelContextTokens(gemma, ios: Platform.isIOS)]);
      expect(deviceModelContextTokens(gemma, ios: false), 4096);
      expect(deviceModelContextTokens(gemma, ios: true), 2048);
      await rt.unload();
    });
  });

  test('a cancel mid-batch stops between lines and is not an error or retried', () async {
    var stop = false;
    final rt = _CancellingRuntime(() => stop = true);
    final out = await Translator(cache: MemoryTranslationCache()).translate(
      engine: DeviceModelEngine(rt, gemma, '/m'),
      texts: ['Good morning.', 'How are you?', 'Wait!'],
      source: 'en',
      target: 'sr-Latn',
      kind: TranslationContentKind.manga,
      isCancelled: () => stop,
    );
    expect(out.cancelled, isTrue);
    expect(out.error, isNull);
    expect(rt.calls, 1, reason: 'no second line, no retry');
  });

  test('iOS needs 8 GB for the 4B models; Android keeps the catalogue', () {
    for (final id in ['gemma-3-4b', 'qwen3-4b']) {
      final m = deviceModel(id)!;
      expect(deviceModelMinMemoryGB(m, ios: true), 8, reason: id);
      expect(deviceModelMinMemoryGB(m, ios: false), m.minMemoryGB, reason: id);
      const sixGB = 5600;
      expect(DeviceModelSupport(available: true, memoryMB: sixGB, physical: true, ios: true).supports(m), isFalse);
      expect(DeviceModelSupport(available: true, memoryMB: sixGB, physical: true).supports(m), isTrue);
      expect(DeviceModelSupport(available: true, memoryMB: 7500, physical: true, ios: true).supports(m), isTrue);
    }
    for (final id in ['gemma-3-1b', 'qwen3-1.7b']) {
      final m = deviceModel(id)!;
      expect(deviceModelMinMemoryGB(m, ios: true), m.minMemoryGB, reason: id);
    }
  });
}

/// The first chat sees the caller cancel while it runs (the reader left the page) and stops.
class _CancellingRuntime implements LocalModelRuntime {
  _CancellingRuntime(this.onFirst);
  final void Function() onFirst;
  int calls = 0;

  @override
  Future<String> chat(DeviceModel model, String path, Turns turns, {required int maxTokens, bool Function()? isCancelled}) async {
    calls++;
    onFirst();
    if (isCancelled?.call() ?? false) throw const LlamaCancelled();
    return 'Zdravo';
  }

  @override
  Future<void> unload() async {}
}
