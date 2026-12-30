import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import 'magnet.dart';

/// phase: 0 finding peers, 1 streaming, 2 complete, 3 paused, 4 failed.
enum TorrentPhase { findingPeers, streaming, complete, paused, failed }

class TorrentStatus {
  const TorrentStatus({
    required this.phase,
    required this.peers,
    required this.seeders,
    required this.downBps,
    required this.upBps,
    required this.have,
    required this.length,
    required this.uploaded,
    this.error,
  });

  final TorrentPhase phase;
  final int peers;
  final int seeders;
  final int downBps;
  final int upBps;

  /// Bytes of the chosen file on disk, and its length (0 until resolved).
  final int have;
  final int length;
  final int uploaded;
  final String? error;

  double get fraction => length <= 0 ? 0 : (have / length).clamp(0, 1).toDouble();
}

class TorrentException implements Exception {
  const TorrentException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// A started stream: [url] is `http://127.0.0.1:<port>/...` with range support, for any player.
class TorrentStream {
  const TorrentStream({required this.id, required this.url});
  final int id;
  final String url;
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

/// The engine, over the C ABI in `apps/ios/TorrentCore/include/YorinTorrentFFI/yorin_torrent.h`.
///
/// Every native call blocks, so each runs in a short-lived isolate; the library keeps its state process-wide.
/// Android loads `libyorin_torrent.so`; iOS links the static xcframework into the app, so symbols come from the
/// process.
class YorinTorrent {
  YorinTorrent._(this._libraryName);

  /// The library, or null where it is not bundled (desktop builds without it, tests).
  static YorinTorrent? tryOpen({String? libraryName}) {
    final name = libraryName ?? defaultLibraryName;
    try {
      _load(name).lookup<ffi.NativeFunction<ffi.Void Function()>>('yorin_torrent_close_all');
      return YorinTorrent._(name);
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

  Future<T> _run<T>(T Function(ffi.DynamicLibrary lib) body) {
    final name = _libraryName;
    return Isolate.run(() => body(_load(name)));
  }

  /// Sets the cache folder and empties it (call at launch). Nothing starts.
  Future<void> init(String cacheDir) => _run((lib) {
    final path = cacheDir.toNativeUtf8();
    try {
      lib.lookupFunction<ffi.Void Function(ffi.Pointer<Utf8>), void Function(ffi.Pointer<Utf8>)>('yorin_torrent_init')(path);
    } finally {
      malloc.free(path);
    }
  });

  /// Upload cap in KB/s (0: no upload) and cache cap in GB, for the next engine start.
  Future<void> configure({required int uploadKbps, required int cacheGb}) => _run((lib) {
    lib.lookupFunction<ffi.Void Function(ffi.Uint32, ffi.Uint32), void Function(int, int)>('yorin_torrent_configure')(
      uploadKbps,
      cacheGb,
    );
  });

  /// Starts a magnet link (its trackers are passed along). Pick a file with [fileIdx], or let the engine choose by
  /// [filename], or [season] and [episode], or the largest video.
  Future<TorrentStream> openMagnet(
    String magnet, {
    int? fileIdx,
    String? filename,
    int season = 0,
    int episode = 0,
    List<String> extraSources = const [],
  }) {
    final link = MagnetLink.tryParse(magnet);
    if (link == null) throw const TorrentException('That is not a magnet link.');
    return open(
      infoHash: link.infoHash,
      fileIdx: fileIdx,
      sources: [...link.trackers, ...extraSources],
      filename: filename,
      season: season,
      episode: episode,
      name: link.name,
    );
  }

  /// Starts a torrent by info hash. [sources] are tracker URLs or Stremio `sources`.
  Future<TorrentStream> open({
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
        final call = lib.lookupFunction<
          ffi.Uint64 Function(ffi.Pointer<Utf8>, ffi.Int64, ffi.Pointer<Utf8>, ffi.Pointer<Utf8>, ffi.Uint32,
              ffi.Uint32, ffi.Pointer<Utf8>, ffi.Pointer<ffi.Uint8>, ffi.Size),
          int Function(ffi.Pointer<Utf8>, int, ffi.Pointer<Utf8>, ffi.Pointer<Utf8>, int, int, ffi.Pointer<Utf8>,
              ffi.Pointer<ffi.Uint8>, int)
        >('yorin_torrent_open');
        final id = call(
          hash,
          fileIdx ?? -1,
          src,
          file ?? ffi.nullptr,
          season < 0 ? 0 : season,
          episode < 0 ? 0 : episode,
          label ?? ffi.nullptr,
          out,
          capacity,
        );
        return (id, _cString(out, capacity));
      } finally {
        malloc.free(hash);
        malloc.free(src);
        if (file != null) malloc.free(file);
        if (label != null) malloc.free(label);
        calloc.free(out);
      }
    });
    if (id <= 0) throw TorrentException(text.isEmpty ? 'The torrent could not be started.' : text);
    return TorrentStream(id: id, url: text);
  }

  static String _cString(ffi.Pointer<ffi.Uint8> buffer, int capacity) {
    final bytes = buffer.asTypedList(capacity);
    final end = bytes.indexOf(0);
    return String.fromCharCodes(bytes.sublist(0, end < 0 ? capacity : end));
  }

  /// Ends a stream: the torrent and its data are removed.
  Future<void> close(int id) => _run((lib) {
    lib.lookupFunction<ffi.Void Function(ffi.Uint64), void Function(int)>('yorin_torrent_close')(id);
  });

  /// Ends every stream; the engine stops a minute later unless another one opens.
  Future<void> closeAll() => _simple('yorin_torrent_close_all');

  /// Stops everything now and empties the cache.
  Future<void> stop() => _simple('yorin_torrent_stop');
  Future<void> pauseAll() => _simple('yorin_torrent_pause_all');
  Future<void> resumeAll() => _simple('yorin_torrent_resume_all');

  Future<void> _simple(String symbol) => _run((lib) {
    lib.lookupFunction<ffi.Void Function(), void Function()>(symbol)();
  });

  /// A stream's status, or null when it isn't open.
  Future<TorrentStatus?> status(int id) => _run((lib) {
    final raw = calloc<_CStatus>();
    const capacity = 512;
    final error = calloc<ffi.Uint8>(capacity);
    try {
      final call = lib.lookupFunction<
        ffi.Bool Function(ffi.Uint64, ffi.Pointer<_CStatus>, ffi.Pointer<ffi.Uint8>, ffi.Size),
        bool Function(int, ffi.Pointer<_CStatus>, ffi.Pointer<ffi.Uint8>, int)
      >('yorin_torrent_status');
      if (!call(id, raw, error, capacity)) return null;
      final phase = raw.ref.phase;
      if (phase < 0 || phase >= TorrentPhase.values.length) return null;
      final message = _cString(error, capacity);
      return TorrentStatus(
        phase: TorrentPhase.values[phase],
        peers: raw.ref.peers,
        seeders: raw.ref.seeders,
        downBps: raw.ref.downBps,
        upBps: raw.ref.upBps,
        have: raw.ref.have,
        length: raw.ref.len,
        uploaded: raw.ref.uploaded,
        error: message.isEmpty ? null : message,
      );
    } finally {
      calloc.free(raw);
      calloc.free(error);
    }
  });

  Future<int> active() => _run((lib) => lib.lookupFunction<ffi.Uint32 Function(), int Function()>('yorin_torrent_active')());
  Future<int> cacheBytes() =>
      _run((lib) => lib.lookupFunction<ffi.Uint64 Function(), int Function()>('yorin_torrent_cache_bytes')());

  /// Deletes the cache (everything but what is playing); the bytes freed.
  Future<int> clearCache() =>
      _run((lib) => lib.lookupFunction<ffi.Uint64 Function(), int Function()>('yorin_torrent_clear_cache')());
}
