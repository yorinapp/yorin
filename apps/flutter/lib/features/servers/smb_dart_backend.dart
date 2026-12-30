/// The pure-Dart [SmbBackend]: one [Smb2Connection] per account (browsing and playback share it) and a loopback HTTP
/// bridge that answers `Range` requests from the share, so the player opens `http://127.0.0.1:<port>/<token>/<name>`
/// (port of `SMBShares.swift` and its bridge). Override [smbBackendProvider] with [DartSmbBackend.new].
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'share_models.dart';
import 'smb2_client.dart';
import 'smb_backend.dart';

class _Session {
  _Session(this.connection, this.password);
  final Smb2Connection connection;
  final String password;
}

class DartSmbBackend implements SmbBackend {
  DartSmbBackend();

  final _sessions = <String, Future<_Session>>{};
  final _targets = <String, ({SmbAccount account, String path})>{};
  HttpServer? _server;
  Future<HttpServer>? _starting;

  @override
  bool get isAvailable => true;

  Future<_Session> _session(SmbAccount account) {
    final existing = _sessions[account.key];
    if (existing != null) {
      return existing.then((s) {
        if (s.connection.isOpen && s.password == account.password) return s;
        _sessions.remove(account.key);
        s.connection.close();
        return _session(account);
      });
    }
    final created = () async {
      final connection = await Smb2Connection.connect(
        host: account.host,
        port: account.port,
        user: account.user,
        password: account.password,
      );
      try {
        await connection.treeConnect(account.share);
      } on Object {
        await connection.close();
        rethrow;
      }
      return _Session(connection, account.password);
    }();
    _sessions[account.key] = created;
    created.then<void>((_) {}, onError: (Object _) {
      if (identical(_sessions[account.key], created)) _sessions.remove(account.key);
    });
    return created;
  }

  Never _fail(Object error) {
    if (error is ShareError) throw error;
    if (error is SmbException) {
      if (error.isAuth && error.status != SmbStatus.accessDenied) throw ShareError.unauthorized;
      if (error.isNotFound && error.status != SmbStatus.badNetworkName) throw ShareError.notFound;
      throw ShareMessage(error.message);
    }
    throw ShareMessage('$error');
  }

  /// Runs [action] on the account's connection; a dropped connection reconnects once before giving up.
  Future<T> _run<T>(SmbAccount account, Future<T> Function(Smb2Connection connection) action) async {
    for (var attempt = 0;; attempt++) {
      try {
        final session = await _session(account);
        return await action(session.connection);
      } on SmbException catch (error) {
        final dropped = error.status == 0 && attempt == 0;
        if (dropped) {
          final old = _sessions.remove(account.key);
          if (old != null) unawaited(old.then((s) => s.connection.close(), onError: (Object _) {}));
          continue;
        }
        _fail(error);
      } on ShareError {
        rethrow;
      } on SocketException catch (error) {
        _fail(SmbException(error.message));
      }
    }
  }

  @override
  Future<List<ShareEntry>> list(SmbAccount account, String path) {
    return _run(account, (connection) async {
      final entries = await connection.list(account.remote(path));
      final raw = [
        for (final e in entries)
          if (!(e.hidden && !e.folder)) ShareRawEntry(name: e.name, folder: e.folder, size: e.folder ? null : e.size),
      ];
      return ShareListing.build(path, raw);
    });
  }

  @override
  Future<String> streamUrl(SmbAccount account, String path) async {
    final server = await _bridge();
    final random = Random.secure();
    final token = List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    _targets[token] = (account: account, path: path);
    return 'http://127.0.0.1:${server.port}/$token/${ShareUrl.encodeSegment(ShareListing.lastSegment(path))}';
  }

  Future<HttpServer> _bridge() async {
    final ready = _server;
    if (ready != null) return ready;
    return _starting ??= HttpServer.bind(InternetAddress.loopbackIPv4, 0).then((server) {
      _server = server;
      server.listen(_serve, onError: (Object _) {});
      return server;
    });
  }

  /// Closes the bridge and every connection.
  Future<void> dispose() async {
    final server = _server;
    _server = null;
    _starting = null;
    await server?.close(force: true);
    for (final future in _sessions.values) {
      try {
        await (await future).connection.close();
      } on Object {
        // Already gone.
      }
    }
    _sessions.clear();
    _targets.clear();
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    try {
      final parts = request.uri.pathSegments;
      final target = parts.isEmpty ? null : _targets[parts.first];
      if (target == null || (request.method != 'GET' && request.method != 'HEAD')) {
        response.statusCode = target == null ? HttpStatus.notFound : HttpStatus.methodNotAllowed;
        await response.close();
        return;
      }
      await _run(target.account, (connection) async {
        final handle = await connection.open(target.account.remote(target.path));
        try {
          await _stream(request, handle, connection, target.path);
        } finally {
          await connection.closeFile(handle);
        }
      });
    } on Object {
      try {
        response.statusCode = HttpStatus.internalServerError;
        await response.close();
      } on Object {
        // The player already went away.
      }
    }
  }

  Future<void> _stream(HttpRequest request, SmbFileHandle handle, Smb2Connection connection, String path) async {
    final response = request.response;
    final size = handle.size;
    final range = parseRange(request.headers.value(HttpHeaders.rangeHeader), size);
    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    response.headers.set(HttpHeaders.contentTypeHeader, contentType(path));
    if (request.headers.value(HttpHeaders.rangeHeader) != null && range == null) {
      response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
      await response.close();
      return;
    }
    final start = range?.$1 ?? 0;
    final end = range?.$2 ?? size - 1;
    final length = size == 0 ? 0 : end - start + 1;
    if (range != null) {
      response.statusCode = HttpStatus.partialContent;
      response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$size');
    }
    response.contentLength = length;
    if (request.method == 'HEAD') {
      await response.close();
      return;
    }
    var offset = start;
    var left = length;
    while (left > 0) {
      final chunk = await connection.read(handle, offset, min(left, 65536));
      if (chunk.isEmpty) break;
      response.add(chunk);
      offset += chunk.length;
      left -= chunk.length;
      await response.flush();
    }
    await response.close();
  }

  /// `bytes=a-b`, `bytes=a-` and `bytes=-n` as inclusive (start, end), or null when unsatisfiable or absent.
  static (int, int)? parseRange(String? header, int size) {
    if (header == null || !header.startsWith('bytes=') || size <= 0) return null;
    final first = header.substring(6).split(',').first.trim().split('-');
    if (first.length != 2) return null;
    if (first[0].isEmpty) {
      final suffix = int.tryParse(first[1]);
      if (suffix == null || suffix <= 0) return null;
      return (size - min(suffix, size), size - 1);
    }
    final start = int.tryParse(first[0]);
    if (start == null || start >= size) return null;
    final end = first[1].isEmpty ? size - 1 : min(int.tryParse(first[1]) ?? size - 1, size - 1);
    return end >= start ? (start, end) : null;
  }

  static String contentType(String path) => switch (ShareListing.fileExtension(path) ?? '') {
        'mkv' => 'video/x-matroska',
        'mp4' || 'm4v' => 'video/mp4',
        'mov' => 'video/quicktime',
        'webm' => 'video/webm',
        'avi' => 'video/x-msvideo',
        'ts' => 'video/mp2t',
        'vtt' => 'text/vtt',
        'srt' => 'application/x-subrip',
        'ass' || 'ssa' => 'text/x-ssa',
        _ => 'application/octet-stream',
      };
}
