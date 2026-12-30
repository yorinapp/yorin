import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';

// `ffi` is a pubspec dependency the wiring adds (it is already resolved as a transitive one).
// ignore: depend_on_referenced_packages
import 'package:ffi/ffi.dart';
import '../../../l10n/l10n.dart';

/// A torrent's state for the player's P2P chip.
enum TorrentPhase {
  findingPeers,
  streaming,
  complete,
  paused,
  failed;

  static TorrentPhase? fromRaw(int raw) => raw >= 0 && raw < values.length ? values[raw] : null;
}

class TorrentStreamStatus {
  const TorrentStreamStatus({
    required this.phase,
    this.peers = 0,
    this.seeders = 0,
    this.downBps = 0,
    this.have = 0,
    this.length = 0,
    this.error,
    this.vpnLost = false,
  });

  final TorrentPhase phase;
  final int peers;
  final int seeders;
  final int downBps;
  final int have;
  final int length;
  final String? error;

  /// Paused because the VPN went away.
  final bool vpnLost;

  TorrentStreamStatus withVpnLost(bool lost) => TorrentStreamStatus(
    phase: phase,
    peers: peers,
    seeders: seeders,
    downBps: downBps,
    have: have,
    length: length,
    error: error,
    vpnLost: lost,
  );

  /// "Finding peers…", "12 peers · 3.4 MB/s", "VPN lost: paused".
  String get line {
    final t = currentL10n();
    if (vpnLost) return t.mediaVpnLostPaused;
    switch (phase) {
      case TorrentPhase.findingPeers:
        return t.mediaFindingPeers;
      case TorrentPhase.complete:
        return t.mediaDownloaded;
      case TorrentPhase.paused:
        return t.mediaDownloadPaused;
      case TorrentPhase.failed:
        return error ?? t.mediaFailed;
      case TorrentPhase.streaming:
        return t.mediaPeersRate(peers, _rate(downBps));
    }
  }

  static String _rate(int bytes) {
    if (bytes < 1000) return '$bytes bytes';
    var value = bytes / 1000;
    var unit = 'KB';
    for (final next in ['MB', 'GB']) {
      if (value < 1000) break;
      value /= 1000;
      unit = next;
    }
    return '${value >= 100 ? value.toStringAsFixed(0) : value.toStringAsFixed(1)} $unit';
  }
}

class TorrentEngineException implements Exception {
  const TorrentEngineException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// A started torrent: its engine id and the loopback URL the player opens (`http://127.0.0.1:<port>/t/<token>/<name>`
/// with ranges).
class TorrentOpened {
  const TorrentOpened({required this.id, required this.url});
  final int id;
  final String url;
}

/// The torrent engine (TorrentCore, Rust, `apps/ios/TorrentCore/include/YorinTorrentFFI/yorin_torrent.h`): a C API
/// that blocks, so every call is made off the UI isolate. It is native on iOS; this Dart interface is what the app
/// talks to, with [FfiTorrentEngine] over the same C ABI on every platform that bundles the library, and
/// [UnavailableTorrentEngine] where it isn't bundled.
abstract interface class TorrentEngine {
  /// Whether the native library is there.
  bool get isAvailable;

  /// Sets the cache folder and empties it (call at launch). Nothing starts.
  Future<void> init(String cacheDir);

  /// Upload cap in KB/s (0: no upload) and cache cap in GB, for the next engine start.
  Future<void> configure({required int uploadKbps, required int cacheGb});

  /// Starts a torrent. [sources] are newline-joined for the engine. Throws [TorrentEngineException] with the reason.
  Future<TorrentOpened> open({
    required String infoHash,
    int? fileIdx,
    List<String> sources = const [],
    String? filename,
    int season = 0,
    int episode = 0,
    String? name,
  });

  /// Ends a stream: the torrent and its data are removed.
  Future<void> close(int id);

  /// Ends every stream (the player closed); the engine stops a minute later unless another one opens.
  Future<void> closeAll();

  /// Stops everything now and empties the cache.
  Future<void> stop();
  Future<TorrentStreamStatus?> status(int id);
  Future<void> pauseAll();
  Future<void> resumeAll();
  Future<int> cacheBytes();

  /// Deletes the cache (everything but what is playing); the bytes freed.
  Future<int> clearCache();
}

/// Where the library is not bundled: every start fails with a plain reason, the cache reads empty.
class UnavailableTorrentEngine implements TorrentEngine {
  const UnavailableTorrentEngine();

  static String get reason => currentL10n().mediaTorrentUnavailableBuild;

  @override
  bool get isAvailable => false;
  @override
  Future<void> init(String cacheDir) async {}
  @override
  Future<void> configure({required int uploadKbps, required int cacheGb}) async {}
  @override
  Future<TorrentOpened> open({
    required String infoHash,
    int? fileIdx,
    List<String> sources = const [],
    String? filename,
    int season = 0,
    int episode = 0,
    String? name,
  }) => Future.error(TorrentEngineException(reason));
  @override
  Future<void> close(int id) async {}
  @override
  Future<void> closeAll() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<TorrentStreamStatus?> status(int id) async => null;
  @override
  Future<void> pauseAll() async {}
  @override
  Future<void> resumeAll() async {}
  @override
  Future<int> cacheBytes() async => 0;
  @override
  Future<int> clearCache() async => 0;
}

final class _CStatus extends ffi.Struct {
  @ffi.Int32()
  external int phase;
  @ffi.Uint32()
  external int peers;
  @ffi.Uint32()
  external int seeders;
  @ffi.Uint64()
  external int downBps;
  @ffi.Uint64()
  external int upBps;
  @ffi.Uint64()
  external int have;
  @ffi.Uint64()
  external int len;
  @ffi.Uint64()
  external int uploaded;
}

/// [TorrentEngine] over the C ABI of `yorin_torrent.h` with `dart:ffi`. Each call runs in a short-lived isolate (the
/// library blocks and holds its state process-wide). The library is `libyorin_torrent` (`.so`, `.dylib`, `.dll`), or
/// the app's own symbols on iOS and macOS where it is linked statically.
class FfiTorrentEngine implements TorrentEngine {
  FfiTorrentEngine._(this._libraryName);

  /// Opens the library, or returns null when it isn't bundled.
  static FfiTorrentEngine? tryOpen({String? libraryName}) {
    final name = libraryName ?? defaultLibraryName;
    try {
      _load(name);
      // Prove the symbols are there before offering torrents.
      _load(name).lookup<ffi.NativeFunction<ffi.Void Function()>>('yorin_torrent_close_all');
      return FfiTorrentEngine._(name);
    } catch (_) {
      return null;
    }
  }

  static String get defaultLibraryName {
    if (Platform.isIOS) return '';
    if (Platform.isAndroid || Platform.isLinux) return 'libyorin_torrent.so';
    if (Platform.isMacOS) return 'libyorin_torrent.dylib';
    return 'yorin_torrent.dll';
  }

  final String _libraryName;

  static ffi.DynamicLibrary _load(String name) {
    if (name.isEmpty) return ffi.DynamicLibrary.process();
    try {
      return ffi.DynamicLibrary.open(name);
    } catch (_) {
      if (Platform.isMacOS) return ffi.DynamicLibrary.process();
      rethrow;
    }
  }

  @override
  bool get isAvailable => true;

  Future<T> _run<T>(T Function(ffi.DynamicLibrary lib) body) {
    final name = _libraryName;
    return Isolate.run(() => body(_load(name)));
  }

  @override
  Future<void> init(String cacheDir) => _run((lib) {
    final path = cacheDir.toNativeUtf8();
    try {
      lib.lookupFunction<ffi.Void Function(ffi.Pointer<Utf8>), void Function(ffi.Pointer<Utf8>)>('yorin_torrent_init')(path);
    } finally {
      malloc.free(path);
    }
  });

  @override
  Future<void> configure({required int uploadKbps, required int cacheGb}) => _run((lib) {
    lib.lookupFunction<ffi.Void Function(ffi.Uint32, ffi.Uint32), void Function(int, int)>('yorin_torrent_configure')(
      uploadKbps,
      cacheGb,
    );
  });

  @override
  Future<TorrentOpened> open({
    required String infoHash,
    int? fileIdx,
    List<String> sources = const [],
    String? filename,
    int season = 0,
    int episode = 0,
    String? name,
  }) async {
    final joined = sources.join('\n');
    final (id, text) = await _run((lib) {
      const capacity = 4096;
      final out = calloc<ffi.Uint8>(capacity);
      final hash = infoHash.toNativeUtf8();
      final src = joined.toNativeUtf8();
      final file = filename?.toNativeUtf8();
      final label = name?.toNativeUtf8();
      try {
        final open = lib.lookupFunction<
          ffi.Uint64 Function(
            ffi.Pointer<Utf8>,
            ffi.Int64,
            ffi.Pointer<Utf8>,
            ffi.Pointer<Utf8>,
            ffi.Uint32,
            ffi.Uint32,
            ffi.Pointer<Utf8>,
            ffi.Pointer<ffi.Uint8>,
            ffi.Size,
          ),
          int Function(
            ffi.Pointer<Utf8>,
            int,
            ffi.Pointer<Utf8>,
            ffi.Pointer<Utf8>,
            int,
            int,
            ffi.Pointer<Utf8>,
            ffi.Pointer<ffi.Uint8>,
            int,
          )
        >('yorin_torrent_open');
        final id = open(hash, fileIdx ?? -1, src, file ?? ffi.nullptr, season < 0 ? 0 : season, episode < 0 ? 0 : episode, label ?? ffi.nullptr, out, capacity);
        return (id, _cString(out, capacity));
      } finally {
        malloc.free(hash);
        malloc.free(src);
        if (file != null) malloc.free(file);
        if (label != null) malloc.free(label);
        calloc.free(out);
      }
    });
    if (id <= 0) throw TorrentEngineException(text.isEmpty ? currentL10n().mediaTorrentCouldNotStart : text);
    return TorrentOpened(id: id, url: text);
  }

  static String _cString(ffi.Pointer<ffi.Uint8> buffer, int capacity) {
    final bytes = buffer.asTypedList(capacity);
    final end = bytes.indexOf(0);
    return String.fromCharCodes(bytes.sublist(0, end < 0 ? capacity : end));
  }

  @override
  Future<void> close(int id) => _run((lib) {
    lib.lookupFunction<ffi.Void Function(ffi.Uint64), void Function(int)>('yorin_torrent_close')(id);
  });

  @override
  Future<void> closeAll() => _run((lib) {
    lib.lookupFunction<ffi.Void Function(), void Function()>('yorin_torrent_close_all')();
  });

  @override
  Future<void> stop() => _run((lib) {
    lib.lookupFunction<ffi.Void Function(), void Function()>('yorin_torrent_stop')();
  });

  @override
  Future<void> pauseAll() => _run((lib) {
    lib.lookupFunction<ffi.Void Function(), void Function()>('yorin_torrent_pause_all')();
  });

  @override
  Future<void> resumeAll() => _run((lib) {
    lib.lookupFunction<ffi.Void Function(), void Function()>('yorin_torrent_resume_all')();
  });

  @override
  Future<TorrentStreamStatus?> status(int id) => _run((lib) {
    final raw = calloc<_CStatus>();
    const capacity = 512;
    final error = calloc<ffi.Uint8>(capacity);
    try {
      final call = lib.lookupFunction<
        ffi.Bool Function(ffi.Uint64, ffi.Pointer<_CStatus>, ffi.Pointer<ffi.Uint8>, ffi.Size),
        bool Function(int, ffi.Pointer<_CStatus>, ffi.Pointer<ffi.Uint8>, int)
      >('yorin_torrent_status');
      if (!call(id, raw, error, capacity)) return null;
      final phase = TorrentPhase.fromRaw(raw.ref.phase);
      if (phase == null) return null;
      final message = _cString(error, capacity);
      return TorrentStreamStatus(
        phase: phase,
        peers: raw.ref.peers,
        seeders: raw.ref.seeders,
        downBps: raw.ref.downBps,
        have: raw.ref.have,
        length: raw.ref.len,
        error: message.isEmpty ? null : message,
      );
    } finally {
      calloc.free(raw);
      calloc.free(error);
    }
  });

  @override
  Future<int> cacheBytes() => _run((lib) {
    return lib.lookupFunction<ffi.Uint64 Function(), int Function()>('yorin_torrent_cache_bytes')();
  });

  @override
  Future<int> clearCache() => _run((lib) {
    return lib.lookupFunction<ffi.Uint64 Function(), int Function()>('yorin_torrent_clear_cache')();
  });
}
