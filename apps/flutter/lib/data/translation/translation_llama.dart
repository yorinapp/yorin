/// "On device" with an AI model (`translation.deviceModel`), run by llama.cpp on this device (packages/yorin_llama):
/// one plain request per line (domain/translation/small_models.dart), a failed line asked once more with examples, and
/// a line that still fails kept as it was. One model is loaded at a time; it is unloaded when the reader or player
/// closes, and on a memory warning or after a few idle minutes once no chat runs.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:yorin_llama/yorin_llama.dart';

import '../../domain/translation/batch.dart';
import '../../domain/translation/device_models.dart';
import '../../domain/translation/languages.dart';
import '../../domain/translation/small_models.dart';
import 'translation_engines.dart';

/// Runs one chat on a local model; a fake in tests.
abstract interface class LocalModelRuntime {
  /// [turns]: `(role, text)`, a `system` turn, then `user` / `assistant` example pairs, the last one `user`.
  /// Greedy, with a 1.1 penalty over the last 64 generated tokens, at most [maxTokens] new tokens. Once
  /// [isCancelled] says true the generation stops and this throws [LlamaCancelled].
  Future<String> chat(
    DeviceModel model,
    String path,
    List<(String, String)> turns, {
    required int maxTokens,
    bool Function()? isCancelled,
  });

  /// Frees the loaded model (a running chat is cancelled).
  Future<void> unload();
}

class LlamaRuntime with WidgetsBindingObserver implements LocalModelRuntime {
  LlamaRuntime({this.idle = const Duration(minutes: 3)}) {
    WidgetsBinding.instance.addObserver(this);
  }

  final Duration idle;
  LlamaModel? _model;
  String? _path;

  /// The load in progress; completes (never with an error) once it installed its model or gave up.
  Future<void>? _loading;
  Timer? _idleTimer;

  /// Chats running or waiting for the model: the idle and memory unloads wait until none is left.
  int _active = 0;
  bool _unloadWhenIdle = false;

  /// Metal on a real iPhone; the simulator and Android run on the CPU.
  static Future<int> Function() gpuLayers = () async => 0;

  /// Loads a model file; [YorinLlama.load] in the app, a fake in tests.
  @visibleForTesting
  static Future<LlamaModel> Function(String path, {required int contextTokens, required int gpuLayers, required int threads})
  loader = YorinLlama.load;

  static int get threads => Platform.numberOfProcessors >= 8 ? 4 : (Platform.numberOfProcessors > 2 ? 2 : 1);

  @visibleForTesting
  bool get isLoaded => _model != null;

  Future<LlamaModel> _ensure(DeviceModel m, String path) async {
    while (true) {
      final model = _model;
      if (model != null && _path == path && !model.isDisposed) return model;
      final loading = _loading;
      if (loading == null) break;
      await loading;
    }
    // Claimed before the first await, so a chat that comes in meanwhile waits for this load instead of starting its
    // own (two models in memory).
    final done = Completer<void>();
    _loading = done.future;
    try {
      await unload();
      _path = path;
      final model = await loader(
        path,
        contextTokens: deviceModelContextTokens(m, ios: Platform.isIOS),
        gpuLayers: await gpuLayers(),
        threads: threads,
      );
      if (_path != path) {
        // unload() ran while it loaded (the reader closed).
        await model.dispose();
        throw const LlamaCancelled();
      }
      return _model = model;
    } finally {
      _loading = null;
      done.complete();
    }
  }

  @override
  Future<String> chat(
    DeviceModel m,
    String path,
    List<(String, String)> turns, {
    required int maxTokens,
    bool Function()? isCancelled,
  }) async {
    _idleTimer?.cancel();
    _active++;
    try {
      final model = await _ensure(m, path);
      return await model.chatTurns(turns, maxTokens: maxTokens, temperature: 0, isCancelled: isCancelled);
    } finally {
      _active--;
      if (_active == 0) {
        if (_unloadWhenIdle) {
          _unloadWhenIdle = false;
          unawaited(unload());
        } else {
          _idleTimer?.cancel();
          _idleTimer = Timer(idle, () {
            if (_active == 0) unawaited(unload());
          });
        }
      }
    }
  }

  /// Frees the model now, cancelling a running chat: for the reader or player closing, not for memory or idle.
  @override
  Future<void> unload() async {
    _idleTimer?.cancel();
    _unloadWhenIdle = false;
    final m = _model;
    _model = null;
    _path = null;
    await m?.dispose();
  }

  /// A memory warning frees the model, but never under a running chat (that would look like a cancel): then it goes
  /// as soon as the last chat ends.
  @override
  void didHaveMemoryPressure() {
    if (_active == 0) {
      unawaited(unload());
    } else {
      _unloadWhenIdle = true;
    }
  }
}

class DeviceModelEngine extends TranslationEngine {
  DeviceModelEngine(this.runtime, this.deviceModel, this.path);

  final LocalModelRuntime runtime;
  final DeviceModel deviceModel;

  /// The downloaded model file, null when it is not on this device.
  final String? path;

  @override
  String get engineId => 'device';
  @override
  String get model => deviceModel.id;

  /// Each line is its own request, so a batch only groups them (no context lines).
  @override
  TranslationBatchOptions get batchOptions =>
      const TranslationBatchOptions(maxChars: 1200, maxSegments: 10, contextLines: 0, separatorCost: 0);
  @override
  int get concurrency => 1;

  /// A line the model could not translate comes back as it was: asked again next time, not cached.
  @override
  bool cacheable(String input, String output) => output != input;

  @override
  Future<void> prepare(String source, String target) async {
    if (path == null) {
      throw TranslationException(TranslationErrorKind.unavailable, 'Download ${deviceModel.name} first');
    }
  }

  @override
  Future<List<String>> translate(TranslationRequest r) async {
    await prepare(r.source, r.target);
    final out = <String>[];
    for (final t in r.texts) {
      if (r.isCancelled?.call() ?? false) throw const TranslationException(TranslationErrorKind.other, 'Stopped');
      out.add(await _line(t, r));
    }
    return out;
  }

  /// One line: a plain request, and when its answer fails [smallValidate] one more with the alphabet line and
  /// examples. A line that still fails stays as it was.
  Future<String> _line(String text, TranslationRequest r) async {
    if (!smallNeedsModel(text)) return text;
    String? transliterated;
    for (var attempt = 1; attempt <= 2; attempt++) {
      final turns = smallTurns(attempt, r.source, r.target, text);
      final (role, system) = turns.first;
      turns[0] = (role, deviceModelSystemPrompt(deviceModel, system));
      final reply = stripThinking(await _chat(turns, smallMaxTokens(text), r.isCancelled));
      final checked = smallValidate(text, reply, r.source, r.target);
      if (checked.isOk) return checked.text!;
      // A Cyrillic Serbian answer is still a translation: kept as the last resort.
      if (checked.reject == SmallReject.wrongScript && transliterated == null) {
        final t = translationScriptOutput(smallCleanLine(reply), r.target);
        if (smallValidate(text, t, r.source, r.target).isOk) transliterated = t;
      }
    }
    return transliterated ?? text;
  }

  Future<String> _chat(List<(String, String)> turns, int maxTokens, bool Function()? isCancelled) async {
    try {
      return await runtime.chat(deviceModel, path!, turns, maxTokens: maxTokens, isCancelled: isCancelled);
    } on LlamaCancelled {
      throw const TranslationException(TranslationErrorKind.other, 'Stopped');
    } on LlamaTooLong {
      throw const TranslationException(TranslationErrorKind.badReply, 'Too long for the model');
    } on LlamaException catch (e) {
      throw TranslationException(TranslationErrorKind.unavailable, e.message);
    }
  }
}
