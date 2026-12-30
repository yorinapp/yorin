// The AI model download: resumable with Range, counted only after size and sha256 match, partial files deleted on
// cancel and failure. A fake transport stands in for HTTP.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/translation/device_model_store.dart';
import 'package:yorin/domain/translation/device_models.dart';

final _bytes = utf8.encode('a tiny stand-in for a GGUF model file, 64 bytes long, give or ta');

DeviceModel _model({List<int>? bytes, String? sha}) => DeviceModel(
  id: 'tiny',
  name: 'Tiny · 1B',
  blurb: 'Test',
  url: 'https://example.invalid/tiny.gguf',
  bytes: (bytes ?? _bytes).length,
  sha256: sha ?? sha256.convert(bytes ?? _bytes).toString(),
  licence: 'Test',
  minMemoryGB: 6,
  context: 4096,
  noThink: false,
);

/// Serves [data] in [chunk]-byte pieces; [dropAfter] ends the first response early (a dropped connection);
/// [status] overrides the reply; [ignoreRange] answers 200 to a Range request.
class FakeTransport implements ModelTransport {
  FakeTransport(this.data, {this.chunk = 8, this.dropAfter, this.status, this.ignoreRange = false, this.gate, this.statusOnce});

  final List<int> data;
  final int chunk;
  int? dropAfter;
  final int? status;
  final bool ignoreRange;
  final Completer<void>? gate;

  /// The first reply's status only (then the file is served).
  int? statusOnce;
  final offsets = <int>[];
  bool closed = false;

  @override
  void close() => closed = true;

  @override
  Future<ModelResponse> get(String url, {int offset = 0, required ModelCancel cancel}) async {
    offsets.add(offset);
    if (status != null) return ModelResponse(status!, const Stream.empty());
    if (statusOnce case final once?) {
      statusOnce = null;
      return ModelResponse(once, const Stream.empty());
    }
    final from = ignoreRange ? 0 : offset;
    final end = dropAfter ?? data.length;
    dropAfter = null;
    Stream<List<int>> body() async* {
      for (var i = from; i < end; i += chunk) {
        if (gate != null && i > from) await gate!.future;
        if (cancel.isCancelled) throw StateError('cancelled');
        yield data.sublist(i, i + chunk > end ? end : i + chunk);
      }
      if (end < data.length) throw const SocketException('reset');
    }

    return ModelResponse(offset > 0 && !ignoreRange ? 206 : 200, body());
  }
}

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('yorin-models'));
  tearDown(() => dir.deleteSync(recursive: true));

  DeviceModelStore store(ModelTransport t, DeviceModel m) => DeviceModelStore(
    directory: Future.value(dir),
    transport: t,
    models: [m],
    retryDelay: Duration.zero,
    hash: (path) async => sha256.convert(File(path).readAsBytesSync()).toString(),
  );

  test('the first load deletes the files of models no longer in the catalogue', () async {
    final m = _model();
    for (final name in ['gemma-3-270m.gguf', 'qwen3-0.6b.gguf.part', 'tiny.gguf', 'notes.txt']) {
      File('${dir.path}/$name').writeAsBytesSync(_bytes);
    }
    final s = store(FakeTransport(_bytes), m);
    await s.load();
    expect(dir.listSync().map((f) => f.uri.pathSegments.last).toSet(), {'tiny.gguf', 'notes.txt'});
    expect(s.isDownloaded('tiny'), isTrue);
  });

  test('downloads, checks the sha256 and counts the model', () async {
    final m = _model();
    final s = store(FakeTransport(_bytes), m);
    final seen = <Type>{};
    s.addListener(() => seen.add(s.stateOf(m.id).runtimeType));
    expect(await s.download(m), isA<ModelDownloaded>());
    expect(seen, containsAll([ModelDownloading, ModelVerifying, ModelDownloaded]));
    expect(File('${dir.path}/tiny.gguf').readAsBytesSync(), _bytes);
    expect(File('${dir.path}/tiny.gguf.part').existsSync(), isFalse);
    expect(s.downloaded, [m]);
    expect(s.downloadedBytes, _bytes.length);
  });

  test('resumes a dropped connection with Range', () async {
    final m = _model();
    final t = FakeTransport(_bytes, dropAfter: 24);
    final s = store(t, m);
    expect(await s.download(m), isA<ModelDownloaded>());
    expect(t.offsets, [0, 24]);
    expect(File('${dir.path}/tiny.gguf').readAsBytesSync(), _bytes);
  });

  test('resumes a .part file left by an earlier run', () async {
    final m = _model();
    File('${dir.path}/tiny.gguf.part').writeAsBytesSync(_bytes.sublist(0, 40));
    final t = FakeTransport(_bytes);
    expect(await store(t, m).download(m), isA<ModelDownloaded>());
    expect(t.offsets, [40]);
  });

  test('starts over when the server ignores Range', () async {
    final m = _model();
    File('${dir.path}/tiny.gguf.part').writeAsBytesSync(_bytes.sublist(0, 40));
    final t = FakeTransport(_bytes, ignoreRange: true);
    expect(await store(t, m).download(m), isA<ModelDownloaded>());
    expect(File('${dir.path}/tiny.gguf').readAsBytesSync(), _bytes);
  });

  test('a wrong sha256 fails and deletes the file', () async {
    final m = _model(sha: '0' * 64);
    final s = store(FakeTransport(_bytes), m);
    final state = await s.download(m);
    expect(state, isA<ModelFailed>().having((f) => f.reason, 'reason', ModelFailure.checksum));
    expect(dir.listSync(), isEmpty);
    expect(s.isDownloaded(m.id), isFalse);
  });

  test('a connection that keeps closing early fails but keeps the part, and the next try resumes it', () async {
    final m = _model();
    final t = FakeTransport(_bytes.sublist(0, 32));
    final state = await store(t, m).download(m);
    expect(state, isA<ModelFailed>().having((f) => f.reason, 'reason', ModelFailure.network));
    expect(File('${dir.path}/tiny.gguf.part').lengthSync(), 32);
    final again = FakeTransport(_bytes);
    expect(await store(again, m).download(m), isA<ModelDownloaded>());
    expect(again.offsets, [32]);
  });

  test('a file longer than the model fails the size check and is deleted', () async {
    final m = _model();
    final t = FakeTransport([..._bytes, ..._bytes]);
    final state = await store(t, m).download(m);
    expect(state, isA<ModelFailed>().having((f) => f.reason, 'reason', ModelFailure.size));
    expect(dir.listSync(), isEmpty);
  });

  test('a full-size part is checked without a request', () async {
    final m = _model();
    File('${dir.path}/tiny.gguf.part').writeAsBytesSync(_bytes);
    final t = FakeTransport(_bytes, status: 416);
    expect(await store(t, m).download(m), isA<ModelDownloaded>());
    expect(t.offsets, isEmpty);
  });

  test('416 deletes the part and starts over', () async {
    final m = _model();
    File('${dir.path}/tiny.gguf.part').writeAsBytesSync(_bytes.sublist(0, 40));
    final t = FakeTransport(_bytes, statusOnce: 416);
    expect(await store(t, m).download(m), isA<ModelDownloaded>());
    expect(t.offsets, [40, 0]);
    expect(File('${dir.path}/tiny.gguf').readAsBytesSync(), _bytes);
  });

  test('delete during the check ends as not downloaded, not as a failed check', () async {
    final m = _model();
    final hashing = Completer<void>();
    final release = Completer<void>();
    final s = DeviceModelStore(
      directory: Future.value(dir),
      transport: FakeTransport(_bytes),
      models: [m],
      retryDelay: Duration.zero,
      hash: (path) async {
        hashing.complete();
        await release.future;
        // The file is gone: reading it would throw.
        return File(path).existsSync() ? sha256.convert(File(path).readAsBytesSync()).toString() : throw const FileSystemException('gone');
      },
    );
    final done = s.download(m);
    await hashing.future;
    expect(s.stateOf(m.id), isA<ModelVerifying>());
    await s.delete(m.id);
    release.complete();
    expect(await done, isA<ModelNotDownloaded>());
    expect(dir.listSync(), isEmpty);
  });

  test('a write that fails (a full disk) deletes the part and says there is no space', () async {
    final m = _model();
    final ro = Directory('${dir.path}/ro')..createSync();
    Process.runSync('chmod', ['555', ro.path]);
    addTearDown(() => Process.runSync('chmod', ['755', ro.path]));
    final s = DeviceModelStore(
      directory: Future.value(ro),
      transport: FakeTransport(_bytes),
      models: [m],
      retryDelay: Duration.zero,
    );
    final state = await s.download(m);
    expect(state, isA<ModelFailed>().having((f) => f.reason, 'reason', ModelFailure.storage));
    expect(ro.listSync(), isEmpty);
  });

  test('dispose closes the HTTP client', () {
    final t = FakeTransport(_bytes);
    store(t, _model()).dispose();
    expect(t.closed, isTrue);
  });

  test('a server error fails without retrying forever', () async {
    final m = _model();
    final t = FakeTransport(_bytes, status: 404);
    final state = await store(t, m).download(m);
    expect(state, isA<ModelFailed>().having((f) => f.reason, 'reason', ModelFailure.server));
    expect(t.offsets, [0]);
  });

  test('cancel stops the download and deletes the partial file', () async {
    final m = _model();
    final gate = Completer<void>();
    final s = store(FakeTransport(_bytes, gate: gate), m);
    final done = s.download(m);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(s.stateOf(m.id), isA<ModelDownloading>());
    s.cancel(m.id);
    gate.complete();
    expect(await done, isA<ModelNotDownloaded>());
    expect(dir.listSync(), isEmpty);
  });

  test('load finds a downloaded model; delete removes it', () async {
    final m = _model();
    File('${dir.path}/tiny.gguf').writeAsBytesSync(_bytes);
    final s = store(FakeTransport(_bytes), m);
    await s.load();
    expect(s.isDownloaded(m.id), isTrue);
    await s.delete(m.id);
    expect(s.isDownloaded(m.id), isFalse);
    expect(dir.listSync(), isEmpty);
  });

  test('a file of the wrong size does not count', () async {
    final m = _model();
    File('${dir.path}/tiny.gguf').writeAsBytesSync(_bytes.sublist(1));
    final s = store(FakeTransport(_bytes), m);
    await s.load();
    expect(s.isDownloaded(m.id), isFalse);
  });

  test('sha256OfFile hashes in a helper isolate', () async {
    final f = File('${dir.path}/x')..writeAsBytesSync(_bytes);
    expect(await sha256OfFile(f.path), sha256.convert(_bytes).toString());
  });
}
