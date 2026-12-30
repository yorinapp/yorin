/// The files of video downloads (port of `MediaDownloadEngine.swift`). The engine is an interface so a plugin that
/// keeps going while the app is suspended (wiring: `background_downloader`) can replace [DioMediaDownloadEngine],
/// which downloads while the app runs. Every request carries the stream's headers (Referer, Origin, User-Agent,
/// cookies): the segments of an HLS stream are fetched one by one. A single file resumes from its `.part` file with a
/// `Range` request after a pause, a failure or a restart. `file:` sources (debug fixtures) are copied.
library;

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import '../../domain/resilience/rate_pause.dart' show RequestKind;
import '../../domain/resilience/resilient_call.dart';
import 'media_download_models.dart';
import '../../l10n/l10n.dart';

/// What the engine reports.
sealed class MediaDownloadEvent {
  const MediaDownloadEvent(this.item, this.path);
  final String item;
  final String path;
}

class MediaFileFinished extends MediaDownloadEvent {
  const MediaFileFinished(super.item, super.path, this.bytes);
  final int bytes;
}

class MediaFileFailed extends MediaDownloadEvent {
  const MediaFileFailed(super.item, super.path, this.message, this.attempts);
  final String message;
  final int attempts;
}

class MediaFileProgress extends MediaDownloadEvent {
  const MediaFileProgress(super.item, super.path, this.written, this.expected);
  final int written;
  final int expected;
}

abstract interface class MediaDownloadEngine {
  Directory get root;

  /// The folder of one item's files.
  Directory folder(String itemId);

  Stream<MediaDownloadEvent> get events;

  /// Starts every file of [item] not yet on disk.
  void start(MediaDownloadItem item, {required bool wifiOnly});

  /// Stops the item's transfers; a single file keeps its partial data when [keepResumeData] so Resume continues.
  void stop(String itemId, {bool keepResumeData = true});

  /// Cancels the item's transfers and deletes its folder.
  Future<void> remove(String itemId);

  void dispose();
}

class DioMediaDownloadEngine implements MediaDownloadEngine {
  DioMediaDownloadEngine({
    required this.root,
    Dio? dio,
    this.resilient = const UnguardedCaller(),
    this.connectionsPerItem = 4,
    this.retryDelay = const Duration(seconds: 2),
  })
    : _dio = dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 30), receiveTimeout: const Duration(seconds: 60)));

  @override
  final Directory root;
  final Dio _dio;

  /// The host's rate-limit pause and challenge gate around each file request.
  final ResilientCaller resilient;
  final int connectionsPerItem;

  /// Multiplied by the attempt number (transient failures are retried three times, as Media3 does).
  final Duration retryDelay;

  final _events = StreamController<MediaDownloadEvent>.broadcast();
  final _runs = <String, _Run>{};

  @override
  Stream<MediaDownloadEvent> get events => _events.stream;

  @override
  Directory folder(String itemId) => Directory(p.join(root.path, itemId));

  @override
  void start(MediaDownloadItem item, {required bool wifiOnly}) {
    if (_runs.containsKey(item.id)) return;
    final run = _Run(item);
    _runs[item.id] = run;
    unawaited(_drain(run));
  }

  @override
  void stop(String itemId, {bool keepResumeData = true}) {
    final run = _runs.remove(itemId);
    if (run == null) return;
    run.stopped = true;
    run.keepPartial = keepResumeData;
    for (final token in run.tokens) {
      token.cancel('stopped');
    }
  }

  @override
  Future<void> remove(String itemId) async {
    stop(itemId, keepResumeData: false);
    final directory = folder(itemId);
    try {
      if (await directory.exists()) await directory.delete(recursive: true);
    } on FileSystemException {
      // Still open: the app removes it on the next start.
    }
  }

  Future<void> _drain(_Run run) async {
    final pending = [
      for (final r in run.item.resources)
        if (!run.item.done.contains(r.path)) r,
    ]..sort((a, b) => (b.path.endsWith('.m3u8') ? 1 : 0).compareTo(a.path.endsWith('.m3u8') ? 1 : 0));
    await folder(run.item.id).create(recursive: true);
    var next = 0;
    Future<void> worker() async {
      while (!run.stopped && next < pending.length) {
        final resource = pending[next++];
        await _fetchWithRetries(run, resource.url, resource.path);
      }
    }

    await Future.wait([for (var i = 0; i < connectionsPerItem; i++) worker()]);
    if (_runs[run.item.id] == run) _runs.remove(run.item.id);
  }

  Future<void> _fetchWithRetries(_Run run, String url, String path) async {
    var attempts = 0;
    while (!run.stopped) {
      try {
        final bytes = await _fetch(run, url, path);
        if (run.stopped) return;
        _events.add(MediaFileFinished(run.item.id, path, bytes));
        return;
      } on DioException catch (error) {
        if (run.stopped || CancelToken.isCancel(error)) return;
        attempts++;
        final status = error.response?.statusCode;
        final transient = status == null || status >= 500 || status == 429;
        if (transient && attempts <= 3) {
          await Future<void>.delayed(retryDelay * attempts);
          continue;
        }
        _events.add(
          MediaFileFailed(
            run.item.id,
            path,
            status == null ? (error.message ?? currentL10n().coreDownloadFailed) : currentL10n().coreServerAnswered(status),
            attempts,
          ),
        );
        return;
      } on Object catch (error) {
        if (run.stopped) return;
        attempts++;
        if (attempts <= 3) {
          await Future<void>.delayed(retryDelay * attempts);
          continue;
        }
        _events.add(MediaFileFailed(run.item.id, path, '$error', attempts));
        return;
      }
    }
  }

  /// Downloads one file to `<folder>/<path>`; returns its size.
  Future<int> _fetch(_Run run, String url, String path) async {
    final target = File(p.join(folder(run.item.id).path, path));
    await target.parent.create(recursive: true);
    final uri = Uri.parse(url);
    if (uri.scheme == 'file') {
      if (await target.exists()) await target.delete();
      await File.fromUri(uri).copy(target.path);
      return target.length();
    }
    final partial = File('${target.path}.part');
    var offset = await partial.exists() ? await partial.length() : 0;
    final token = CancelToken();
    run.tokens.add(token);
    try {
      final response = await resilient.call<Response<ResponseBody>>(
        uri,
        RequestKind.download,
        (browserUserAgent) => _dio.getUri<ResponseBody>(
          uri,
          cancelToken: token,
          options: Options(
            responseType: ResponseType.stream,
            headers: {
              for (final e in run.item.headers.entries)
                if (browserUserAgent == null || e.key.toLowerCase() != 'user-agent') e.key: e.value,
              'User-Agent': ?browserUserAgent,
              if (offset > 0) 'Range': 'bytes=$offset-',
            },
            validateStatus: (_) => true,
          ),
        ),
        (r) => ResponseView(
          status: r.statusCode ?? 0,
          headers: {for (final e in r.headers.map.entries) e.key: e.value.join(', ')},
        ),
        userAgent: run.item.headers['User-Agent'] ?? '',
      );
      final answered = response.statusCode ?? 0;
      if (answered != 416 && (answered < 200 || answered >= 300)) {
        await response.data?.stream.drain<void>();
        throw DioException.badResponse(statusCode: answered, requestOptions: response.requestOptions, response: response);
      }
      final status = response.statusCode ?? 200;
      if (status == 416) {
        // The partial file is the whole file (or stale): start over if it is not complete.
        await partial.rename(target.path);
        return await target.length();
      }
      final append = status == 206 && offset > 0;
      if (!append) offset = 0;
      final total = _total(response.headers, offset, status);
      final sink = partial.openWrite(mode: append ? FileMode.append : FileMode.write);
      var written = offset;
      var lastReport = DateTime.fromMillisecondsSinceEpoch(0);
      try {
        await for (final chunk in response.data!.stream) {
          sink.add(chunk);
          written += chunk.length;
          final now = DateTime.now();
          if (now.difference(lastReport) > const Duration(milliseconds: 500)) {
            lastReport = now;
            _events.add(MediaFileProgress(run.item.id, path, written, total));
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (token.isCancelled) throw DioException.requestCancelled(requestOptions: response.requestOptions, reason: 'stopped');
      _events.add(MediaFileProgress(run.item.id, path, written, total));
      if (await target.exists()) await target.delete();
      await partial.rename(target.path);
      return written;
    } on DioException {
      if (!run.keepPartial && await partial.exists()) await partial.delete();
      rethrow;
    } finally {
      run.tokens.remove(token);
    }
  }

  static int _total(Headers headers, int offset, int status) {
    final range = headers.value('content-range');
    if (range != null) {
      final total = int.tryParse(range.split('/').last.trim());
      if (total != null) return total;
    }
    final length = int.tryParse(headers.value('content-length') ?? '');
    if (length == null) return 0;
    return status == 206 ? offset + length : length;
  }

  @override
  void dispose() {
    for (final id in _runs.keys.toList()) {
      stop(id);
    }
    _events.close();
    _dio.close();
  }
}

class _Run {
  _Run(this.item);
  final MediaDownloadItem item;
  final tokens = <CancelToken>{};
  bool stopped = false;
  bool keepPartial = true;
}
