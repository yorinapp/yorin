/// On-device AI models (contracts/fixtures/translation/device-models.json): downloads to app data (not the cache),
/// resumable with Range, counted only after the size and sha256 match. One model file per id, `<id>.gguf`; the
/// download goes to `<id>.gguf.part` and is renamed when it checks out.
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../domain/translation/device_models.dart';

/// One HTTP GET with an optional start offset; a fake in tests.
abstract interface class ModelTransport {
  /// [offset] > 0 asks for `Range: bytes=offset-`. The result says whether the server honoured it (206).
  Future<ModelResponse> get(String url, {int offset = 0, required ModelCancel cancel});

  /// Closes the HTTP client.
  void close();
}

class ModelResponse {
  const ModelResponse(this.status, this.body);

  /// 200 (whole file) or 206 (from the offset); anything else is an error.
  final int status;
  final Stream<List<int>> body;
}

/// Cancels a running transfer.
class ModelCancel {
  final _listeners = <void Function()>[];
  bool _cancelled = false;
  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final l in List.of(_listeners)) {
      l();
    }
  }

  void onCancel(void Function() f) => _cancelled ? f() : _listeners.add(f);
}

class DioModelTransport implements ModelTransport {
  DioModelTransport([Dio? dio]) : _dio = dio ?? Dio();
  final Dio _dio;

  @override
  Future<ModelResponse> get(String url, {int offset = 0, required ModelCancel cancel}) async {
    final token = CancelToken();
    cancel.onCancel(() => token.cancel());
    final r = await _dio.get<ResponseBody>(
      url,
      cancelToken: token,
      options: Options(
        responseType: ResponseType.stream,
        followRedirects: true,
        headers: {if (offset > 0) 'Range': 'bytes=$offset-'},
        receiveTimeout: const Duration(seconds: 60),
        validateStatus: (_) => true,
      ),
    );
    return ModelResponse(r.statusCode ?? 0, r.data?.stream ?? const Stream.empty());
  }

  @override
  void close() => _dio.close(force: true);
}

sealed class ModelState {
  const ModelState();
}

class ModelNotDownloaded extends ModelState {
  const ModelNotDownloaded();
}

class ModelDownloading extends ModelState {
  const ModelDownloading(this.received, this.total);
  final int received;
  final int total;
  double get fraction => total <= 0 ? 0 : (received / total).clamp(0, 1).toDouble();
}

class ModelVerifying extends ModelState {
  const ModelVerifying();
}

class ModelDownloaded extends ModelState {
  const ModelDownloaded();
}

enum ModelFailure { network, server, size, checksum, storage }

class ModelFailed extends ModelState {
  const ModelFailed(this.reason);
  final ModelFailure reason;
}

/// sha256 of a file, in a helper isolate (a model is about 1 GB).
Future<String> sha256OfFile(String path) => Isolate.run(() async {
  final digest = await sha256.bind(File(path).openRead()).first;
  return digest.toString();
});

class DeviceModelStore extends ChangeNotifier {
  DeviceModelStore({
    required this.directory,
    ModelTransport? transport,
    this.models = deviceModels,
    this.retries = 3,
    Future<String> Function(String path)? hash,
    this.retryDelay = const Duration(seconds: 2),
  }) : _transport = transport ?? DioModelTransport(),
       _hash = hash ?? sha256OfFile;

  final Future<Directory> directory;
  final ModelTransport _transport;
  final List<DeviceModel> models;

  /// How many times a dropped connection resumes (Range) before the download fails.
  final int retries;
  final Duration retryDelay;
  final Future<String> Function(String path) _hash;

  final _states = <String, ModelState>{};
  final _cancels = <String, ModelCancel>{};
  bool _loaded = false;

  ModelState stateOf(String id) => _states[id] ?? const ModelNotDownloaded();

  bool isDownloaded(String id) => stateOf(id) is ModelDownloaded;

  /// The models on this device, in catalogue order.
  List<DeviceModel> get downloaded => [for (final m in models) if (isDownloaded(m.id)) m];

  Future<Directory> _dir() async {
    final d = await directory;
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  @override
  void dispose() {
    for (final c in _cancels.values) {
      c.cancel();
    }
    _transport.close();
    super.dispose();
  }

  Future<String> pathOf(String id) async => p.join((await _dir()).path, '$id.gguf');

  /// Reads what is on disk: a `<id>.gguf` of the right size counts as downloaded. The files of models no longer in
  /// the catalogue (device-models.json v3 dropped two) are deleted.
  Future<void> load() async {
    final d = await _dir();
    final ids = {for (final m in models) m.id};
    for (final f in d.listSync().whereType<File>()) {
      final name = p.basename(f.path);
      final id = name.endsWith('.gguf.part')
          ? name.substring(0, name.length - '.gguf.part'.length)
          : name.endsWith('.gguf')
          ? name.substring(0, name.length - '.gguf'.length)
          : null;
      if (id != null && !ids.contains(id)) _deleteQuietly(f);
    }
    for (final m in models) {
      if (_cancels.containsKey(m.id)) continue;
      final f = File(p.join(d.path, '${m.id}.gguf'));
      _states[m.id] = f.existsSync() && f.lengthSync() == m.bytes ? const ModelDownloaded() : const ModelNotDownloaded();
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> ensureLoaded() async {
    if (!_loaded) await load();
  }

  void _set(String id, ModelState s) {
    _states[id] = s;
    notifyListeners();
  }

  /// Downloads [m]; resumes a `.part` file left by an earlier run. Returns the final state.
  Future<ModelState> download(DeviceModel m) async {
    if (_cancels.containsKey(m.id) || isDownloaded(m.id)) return stateOf(m.id);
    final cancel = ModelCancel();
    _cancels[m.id] = cancel;
    final dir = await _dir();
    final part = File(p.join(dir.path, '${m.id}.gguf.part'));
    final done = File(p.join(dir.path, '${m.id}.gguf'));
    try {
      var attempt = 0;
      while (true) {
        var have = part.existsSync() ? part.lengthSync() : 0;
        if (have > m.bytes) {
          // Longer than the model: not a part of it.
          part.deleteSync();
          have = 0;
        }
        _set(m.id, ModelDownloading(have, m.bytes));
        // A full-size part (an earlier run stopped before the check) needs no request: a Range from its end would
        // only get 416.
        if (have == m.bytes) break;
        try {
          await _transfer(m, part, have, cancel);
          break;
        } on _Retryable catch (e) {
          if (cancel.isCancelled) throw const _Cancelled();
          attempt++;
          if (attempt > retries) throw _Fail(e.reason);
          await Future<void>.delayed(retryDelay);
        }
      }
      if (cancel.isCancelled) throw const _Cancelled();
      if (part.lengthSync() != m.bytes) throw const _Fail(ModelFailure.size);
      _set(m.id, const ModelVerifying());
      final digest = await _hash(part.path);
      if (cancel.isCancelled) throw const _Cancelled();
      if (digest.toLowerCase() != m.sha256.toLowerCase()) throw const _Fail(ModelFailure.checksum);
      if (done.existsSync()) done.deleteSync();
      part.renameSync(done.path);
      _set(m.id, const ModelDownloaded());
    } on Object catch (e) {
      if (cancel.isCancelled || e is _Cancelled) {
        // Cancelled or deleted: it ends as not downloaded, whatever the transfer or check was doing (delete() may
        // already have removed the files under it).
        _deleteQuietly(part);
        _set(m.id, const ModelNotDownloaded());
      } else if (e is _Fail && e.reason == ModelFailure.network) {
        // The connection kept dropping: the part stays, so the next try resumes it.
        _set(m.id, ModelFailed(e.reason));
      } else if (e is _Fail) {
        _deleteQuietly(part);
        _set(m.id, ModelFailed(e.reason));
      } else if (e is FileSystemException) {
        // Usually a full disk: the part goes, to give the space back ("not enough space").
        _deleteQuietly(part);
        _set(m.id, const ModelFailed(ModelFailure.storage));
      } else {
        _set(m.id, const ModelFailed(ModelFailure.network));
      }
    } finally {
      _cancels.remove(m.id);
    }
    return stateOf(m.id);
  }

  Future<void> _transfer(DeviceModel m, File part, int have, ModelCancel cancel) async {
    final ModelResponse res;
    try {
      res = await _transport.get(m.url, offset: have, cancel: cancel);
    } on Object {
      if (cancel.isCancelled) throw const _Cancelled();
      throw const _Retryable(ModelFailure.network);
    }
    if (cancel.isCancelled) {
      _discard(res.body);
      throw const _Cancelled();
    }
    var received = have;
    final FileMode mode;
    if (res.status == 206 && have > 0) {
      mode = FileMode.append;
    } else if (res.status == 200) {
      // The server sent the whole file: start over.
      received = 0;
      mode = FileMode.write;
    } else if (res.status == 416) {
      // The part does not match the file on the server any more: start over.
      _discard(res.body);
      _deleteQuietly(part);
      throw const _Retryable(ModelFailure.server);
    } else {
      _discard(res.body);
      throw const _Fail(ModelFailure.server);
    }
    final sink = part.openWrite(mode: mode);
    var last = DateTime.now();
    try {
      await for (final chunk in res.body) {
        if (cancel.isCancelled) throw const _Cancelled();
        sink.add(chunk);
        received += chunk.length;
        if (received > m.bytes) throw const _Fail(ModelFailure.size);
        final now = DateTime.now();
        if (now.difference(last).inMilliseconds >= 200) {
          last = now;
          // Written out now and then: a full disk shows up here (FileSystemException), not only at the end, and
          // the buffer does not grow when the disk is slower than the network.
          await sink.flush();
          _set(m.id, ModelDownloading(received, m.bytes));
        }
      }
    } on _Cancelled {
      rethrow;
    } on _Fail {
      rethrow;
    } on FileSystemException {
      rethrow;
    } on Object {
      if (cancel.isCancelled) throw const _Cancelled();
      await sink.flush();
      throw const _Retryable(ModelFailure.network);
    } finally {
      await sink.close();
    }
    _set(m.id, ModelDownloading(received, m.bytes));
    if (received < m.bytes) throw const _Retryable(ModelFailure.network);
  }

  /// Closes a response whose body is not read, so its connection is not left open.
  static void _discard(Stream<List<int>> body) {
    unawaited(body.listen(null, onError: (Object _) {}, cancelOnError: true).cancel());
  }

  /// Stops a download and deletes its partial file.
  void cancel(String id) => _cancels[id]?.cancel();

  bool isBusy(String id) => _cancels.containsKey(id);

  Future<void> delete(String id) async {
    cancel(id);
    final dir = await _dir();
    _deleteQuietly(File(p.join(dir.path, '$id.gguf')));
    _deleteQuietly(File(p.join(dir.path, '$id.gguf.part')));
    _set(id, const ModelNotDownloaded());
  }

  /// Bytes the downloaded models take.
  int get downloadedBytes => downloaded.fold(0, (s, m) => s + m.bytes);

  static void _deleteQuietly(File f) {
    try {
      if (f.existsSync()) f.deleteSync();
    } on FileSystemException {
      // Gone already.
    }
  }

  @visibleForTesting
  void debugSetState(String id, ModelState s) => _set(id, s);
}

class _Cancelled implements Exception {
  const _Cancelled();
}

class _Fail implements Exception {
  const _Fail(this.reason);
  final ModelFailure reason;
}

class _Retryable implements Exception {
  const _Retryable(this.reason);
  final ModelFailure reason;
}
