/// On-device AI models through llama.cpp (src/yorin_llama.h): load a GGUF file, run one chat turn, cancel, unload.
///
/// ```dart
/// if (!YorinLlama.available) return;           // no library on this platform or ABI
/// final m = await YorinLlama.load(path, contextTokens: 4096, gpuLayers: -1);
/// final reply = await m.chat(system: '...', user: '...', temperature: 0.2);
/// final line = await m.chatTurns([('system', '...'), ('user', '...')], maxTokens: 40); // greedy
/// m.cancel();                                   // from anywhere; chat() then throws LlamaCancelled
/// await m.chat(system: '', user: '...', isCancelled: () => left); // stops itself once [isCancelled] says so
/// await m.dispose();
/// ```
///
/// Every native call blocks, so load and chat run in short-lived isolates; the model lives in the process.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

typedef _LoadC =
    ffi.Pointer<ffi.Void> Function(
      ffi.Pointer<Utf8> path,
      ffi.Int32 nCtx,
      ffi.Int32 gpuLayers,
      ffi.Int32 threads,
      ffi.Pointer<Utf8> err,
      ffi.Int32 errLen,
    );
typedef _LoadDart =
    ffi.Pointer<ffi.Void> Function(ffi.Pointer<Utf8> path, int nCtx, int gpuLayers, int threads, ffi.Pointer<Utf8> err, int errLen);
typedef _TurnsC =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<ffi.Void> model,
      ffi.Pointer<ffi.Pointer<Utf8>> roles,
      ffi.Pointer<ffi.Pointer<Utf8>> texts,
      ffi.Int32 n,
      ffi.Int32 maxTokens,
      ffi.Float temperature,
      ffi.Pointer<ffi.Int32> status,
    );
typedef _TurnsDart =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<ffi.Void> model,
      ffi.Pointer<ffi.Pointer<Utf8>> roles,
      ffi.Pointer<ffi.Pointer<Utf8>> texts,
      int n,
      int maxTokens,
      double temperature,
      ffi.Pointer<ffi.Int32> status,
    );
typedef _PtrC = ffi.Void Function(ffi.Pointer<ffi.Void>);
typedef _PtrDart = void Function(ffi.Pointer<ffi.Void>);
typedef _StrFreeC = ffi.Void Function(ffi.Pointer<Utf8>);
typedef _StrFreeDart = void Function(ffi.Pointer<Utf8>);
typedef _VersionC = ffi.Pointer<Utf8> Function();

class _Lib {
  _Lib(ffi.DynamicLibrary lib)
    : load = lib.lookupFunction<_LoadC, _LoadDart>('yl_load'),
      chatTurns = lib.lookupFunction<_TurnsC, _TurnsDart>('yl_chat_turns'),
      free = lib.lookupFunction<_PtrC, _PtrDart>('yl_free'),
      cancel = lib.lookupFunction<_PtrC, _PtrDart>('yl_cancel'),
      cancelReset = lib.lookupFunction<_PtrC, _PtrDart>('yl_cancel_reset'),
      stringFree = lib.lookupFunction<_StrFreeC, _StrFreeDart>('yl_string_free'),
      version = lib.lookupFunction<_VersionC, _VersionC>('yl_version');

  final _LoadDart load;
  final _TurnsDart chatTurns;
  final _PtrDart free;
  final _PtrDart cancel;
  final _PtrDart cancelReset;
  final _StrFreeDart stringFree;
  final _VersionC version;

  static _Lib? _instance;
  static bool _tried = false;

  static _Lib? get instance {
    if (_tried) return _instance;
    _tried = true;
    try {
      final lib = Platform.isIOS || Platform.isMacOS
          ? ffi.DynamicLibrary.open('yorin_llama.framework/yorin_llama')
          : ffi.DynamicLibrary.open('libyorin_llama.so');
      _instance = _Lib(lib);
    } on Object {
      _instance = null;
    }
    return _instance;
  }
}

class LlamaException implements Exception {
  const LlamaException(this.message);
  final String message;
  @override
  String toString() => 'LlamaException($message)';
}

/// chat() was stopped by [LlamaModel.cancel] or [LlamaModel.dispose].
class LlamaCancelled extends LlamaException {
  const LlamaCancelled() : super('cancelled');
}

/// The prompt is longer than the model's context.
class LlamaTooLong extends LlamaException {
  const LlamaTooLong() : super('The text does not fit the model\'s context');
}

abstract final class YorinLlama {
  /// Whether the native library is in this build (Android arm64-v8a, iOS).
  static bool get available => _Lib.instance != null;

  /// The llama.cpp release tag the library was built from, null without it.
  static String? get version => _Lib.instance?.version().toDartString();

  /// Loads [path]. [gpuLayers]: 0 = CPU only, -1 = every layer on the GPU (Metal on iOS).
  static Future<LlamaModel> load(String path, {int contextTokens = 4096, int gpuLayers = 0, int threads = 4}) async {
    if (!available) throw const LlamaException('llama.cpp is not in this build');
    final address = await Isolate.run(() => _loadIn(path, contextTokens, gpuLayers, threads));
    return LlamaModel._(address);
  }
}

class LlamaModel {
  LlamaModel._(this._address);

  final int _address;
  bool _disposed = false;
  Future<void> _queue = Future.value();

  bool get isDisposed => _disposed;

  /// One chat turn; calls on one model run one after another. [maxTokens] <= 0: about twice the user message.
  Future<String> chat({
    required String system,
    required String user,
    int maxTokens = 0,
    double temperature = 0.2,
    bool Function()? isCancelled,
  }) => chatTurns(
    [if (system.isNotEmpty) ('system', system), ('user', user)],
    maxTokens: maxTokens,
    temperature: temperature,
    isCancelled: isCancelled,
  );

  /// One chat over [turns] (`(role, text)`, roles `system`, `user`, `assistant`; a first `system` turn is the system
  /// prompt, earlier user/assistant pairs are examples, the last is `user`). [temperature] 0 = greedy (the default);
  /// [maxTokens] <= 0: about twice the last user turn. A 1.1 penalty on tokens among the last 64 generated applies.
  /// [isCancelled] is asked before the chat starts and every 100 ms while it runs; once true, generation stops and
  /// this throws [LlamaCancelled] (only this chat: one queued after it still runs).
  Future<String> chatTurns(
    List<(String, String)> turns, {
    int maxTokens = 0,
    double temperature = 0,
    bool Function()? isCancelled,
  }) {
    final result = _queue.then((_) => _chatTurns(turns, maxTokens, temperature, isCancelled));
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<String> _chatTurns(
    List<(String, String)> turns,
    int maxTokens,
    double temperature,
    bool Function()? isCancelled,
  ) async {
    if (_disposed || (isCancelled?.call() ?? false)) throw const LlamaCancelled();
    final address = _address;
    // Cleared here, on this isolate, before the helper isolate starts: a cancel() from now on reaches this chat even
    // when it lands before the native call takes the model's lock (the native call does not clear the flag).
    _Lib.instance!.cancelReset(ffi.Pointer<ffi.Void>.fromAddress(address));
    final poll = isCancelled == null
        ? null
        : Timer.periodic(const Duration(milliseconds: 100), (_) {
            if (isCancelled()) cancel();
          });
    final String? text;
    final int status;
    try {
      (text, status) = await Isolate.run(() => _chatIn(address, turns, maxTokens, temperature));
    } finally {
      poll?.cancel();
    }
    if (text != null) return text;
    throw switch (status) {
      1 => const LlamaCancelled(),
      2 => const LlamaTooLong(),
      _ => const LlamaException('The model could not translate this'),
    };
  }

  /// Stops the chat that is running, or the one about to start (the queued ones still run).
  void cancel() {
    if (!_disposed) _Lib.instance?.cancel(ffi.Pointer<ffi.Void>.fromAddress(_address));
  }

  /// Cancels what runs, waits for it, and frees the model.
  Future<void> dispose() async {
    if (_disposed) return;
    cancel();
    _disposed = true;
    await _queue;
    final address = _address;
    await Isolate.run(() => _freeIn(address));
  }
}

void _freeIn(int address) => _Lib.instance!.free(ffi.Pointer<ffi.Void>.fromAddress(address));

/// Runs in a helper isolate: only plain values cross.
(String?, int) _chatIn(int address, List<(String, String)> turns, int maxTokens, double temperature) {
  final lib = _Lib.instance!;
  final n = turns.length;
  final roles = calloc<ffi.Pointer<Utf8>>(n);
  final texts = calloc<ffi.Pointer<Utf8>>(n);
  final st = calloc<ffi.Int32>();
  try {
    for (var i = 0; i < n; i++) {
      roles[i] = turns[i].$1.toNativeUtf8();
      texts[i] = turns[i].$2.toNativeUtf8();
    }
    final out = lib.chatTurns(ffi.Pointer<ffi.Void>.fromAddress(address), roles, texts, n, maxTokens, temperature, st);
    if (out == ffi.nullptr) return (null, st.value);
    try {
      return (decodeModelUtf8(out.cast<ffi.Uint8>().asTypedList(out.length)), 0);
    } finally {
      lib.stringFree(out);
    }
  } finally {
    for (var i = 0; i < n; i++) {
      if (roles[i] != ffi.nullptr) calloc.free(roles[i]);
      if (texts[i] != ffi.nullptr) calloc.free(texts[i]);
    }
    calloc.free(roles);
    calloc.free(texts);
    calloc.free(st);
  }
}

/// The model's reply bytes as text. A byte sequence that is not UTF-8 becomes U+FFFD there, so the rest of the reply
/// still comes through (a strict decode would throw and lose all of it).
String decodeModelUtf8(List<int> bytes) => utf8.decode(bytes, allowMalformed: true);

int _loadIn(String path, int contextTokens, int gpuLayers, int threads) {
  final lib = _Lib.instance!;
  final p = path.toNativeUtf8();
  final err = calloc<ffi.Uint8>(256).cast<Utf8>();
  try {
    final m = lib.load(p, contextTokens, gpuLayers, threads, err, 256);
    if (m == ffi.nullptr) throw LlamaException(err.toDartString());
    return m.address;
  } finally {
    calloc.free(p);
    calloc.free(err);
  }
}
