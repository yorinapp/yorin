/// Downloads a plugin's book file natively (MangaKit `NovelBookFileDownloader`): the entry's headers, the shared
/// cookies for each hop's host, a `Referer` of the site the file belongs to, the browser's User-Agent for the host,
/// the network guard on the URL and on every redirect hop (followed by hand, at most 5), `authorization` dropped on a
/// hop to another origin, a 500 MiB cap and the format detection. A browser check becomes
/// [BookFileDownloadError.challenge] with the file's address, so the sheet can run the check and download again.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../domain/novels/book_file_detector.dart';
import '../../../sources/js/network_guard.dart';
import '../../../sources/novel/novel_models.dart';
import '../../../sources/runtime/cloudflare.dart';
import '../../../sources/runtime/cookie_store.dart';
import '../../../sources/runtime/http_client.dart';
import '../../../sources/runtime/browser_state.dart' show WebViewUserAgents;
import '../../../sources/runtime/challenge.dart' show BrowserFailure, BrowserRequest, BrowserResponse, BrowserRoute, BrowserTransport, BrowserTransportException;
import '../../../l10n/l10n.dart';

enum BookFileFailure { refused, http, challenge, tooLarge, webPage, archive, unknownFormat, cancelled }

/// iOS `NovelBookFileError`, with the same texts.
class BookFileDownloadError implements Exception {
  const BookFileDownloadError(this.kind, {this.status, this.host = '', this.reason = '', this.url});

  final BookFileFailure kind;
  final int? status;
  final String host;
  final String reason;

  /// For a check: the address that showed it (the file's own, the resolved one when the plugin resolved it).
  final Uri? url;

  BookFileDownloadError withUrl(Uri? url) =>
      BookFileDownloadError(kind, status: status, host: host, reason: reason, url: url);

  String get message => switch (kind) {
        BookFileFailure.refused => currentL10n().novelsFileRefused(reason),
        BookFileFailure.http => currentL10n().novelsFileHttp('$status'),
        BookFileFailure.challenge => currentL10n().novelsFileChallenge,
        BookFileFailure.tooLarge => currentL10n().novelsFileTooLarge,
        BookFileFailure.webPage => currentL10n().novelsFileWebPage(host, '$status'),
        BookFileFailure.archive => currentL10n().novelsFileArchive,
        BookFileFailure.unknownFormat => currentL10n().novelsFileUnknownFormat,
        BookFileFailure.cancelled => currentL10n().novelsFileCancelled,
      };

  @override
  String toString() => message;
}

/// The verified file and its format.
class DownloadedBookFile {
  const DownloadedBookFile(this.file, this.format);
  final File file;
  final BookFormat format;
}

class BookFileDownloader {
  BookFileDownloader({
    Dio? dio,
    required this.cookies,
    this.userAgents,
    NetworkGuard? guard,
    this.browser,
    this.browserRoutes,
  })  : _dio = dio ?? SourceHttpClient.sharedDio,
        _guard = guard ?? NetworkGuard();

  static const maxBytes = 524288000;
  static const maxRedirects = 5;

  final Dio _dio;
  final CookieStore cookies;
  final WebViewUserAgents? userAgents;
  final NetworkGuard _guard;

  /// For a host whose "Load through browser" switch is on ([browserRoutes]): the file is fetched from the host's
  /// hidden page, with the browser's cookies and User-Agent, as a book file behind a check or a waiting page needs
  /// (iOS `NovelBrowserDownloading`). Files over the transport's size limit, and a page that cannot be loaded, go the
  /// direct way.
  final BrowserTransport? browser;
  final bool Function(String host)? browserRoutes;

  /// The `Referer` for [site]: with a trailing slash, none for an empty site.
  static String? referer(String site) => site.isEmpty ? null : (site.endsWith('/') ? site : '$site/');

  /// One hop's headers: the entry's, `authorization` only on the start origin, the site's `Referer`, the cookies for
  /// the hop's host and a User-Agent.
  Map<String, String> headersFor(NovelBookFile file, Uri url, {required Uri start, required String site}) {
    final out = <String, String>{...?file.headers};
    bool has(String name) => out.keys.any((k) => k.toLowerCase() == name.toLowerCase());
    if (_origin(url) != _origin(start)) out.removeWhere((k, _) => k.toLowerCase() == 'authorization');
    final ref = referer(site);
    if (!has('Referer') && ref != null) out['Referer'] = ref;
    if (!has('User-Agent')) out['User-Agent'] = userAgents?.userAgent(url.host) ?? SourceHttpClient.defaultUserAgent;
    final cookie = cookies.header(url);
    if (cookie.isNotEmpty) out['Cookie'] = cookie;
    return out;
  }

  static String _origin(Uri url) {
    final scheme = url.scheme.toLowerCase();
    final port = url.hasPort ? url.port : (scheme == 'https' ? 443 : 80);
    return '$scheme://${url.host.toLowerCase()}:$port';
  }

  Future<void> _check(Uri url) async {
    try {
      await _guard.check(url);
    } catch (e) {
      throw BookFileDownloadError(BookFileFailure.refused, reason: '$e');
    }
  }

  /// Downloads [file] into [destination] and checks what it is. Every failure, a cancel included, removes the file.
  Future<DownloadedBookFile> download(
    NovelBookFile file, {
    required File destination,
    required String site,
    CancelToken? cancel,
    void Function(int received, int? total)? progress,
  }) async {
    final start = Uri.tryParse(file.url);
    if (start == null || !start.hasScheme || start.host.isEmpty) {
      throw BookFileDownloadError(BookFileFailure.refused, reason: currentL10n().novelsFileReasonNotWeb);
    }
    var url = start;
    try {
      for (var hop = 0;; hop++) {
        await _check(url);
        final viaBrowser = await _fetchInBrowser(file, url, site: site, destination: destination);
        if (viaBrowser != null) return viaBrowser;
        final Response<ResponseBody> response;
        try {
          response = await _dio.requestUri<ResponseBody>(
            url,
            cancelToken: cancel,
            options: Options(
              method: 'GET',
              headers: headersFor(file, url, start: start, site: site),
              followRedirects: false,
              validateStatus: (_) => true,
              responseType: ResponseType.stream,
            ),
          );
        } on DioException catch (e) {
          if (CancelToken.isCancel(e)) throw const BookFileDownloadError(BookFileFailure.cancelled);
          rethrow;
        }
        final status = response.statusCode ?? 0;
        cookies.saveFromResponse(url, response.headers.map['set-cookie'] ?? const []);
        final headers = <String, String>{
          for (final MapEntry(:key, :value) in response.headers.map.entries)
            if (value.isNotEmpty && key.toLowerCase() != 'set-cookie') key.toLowerCase(): value.join(', '),
        };
        final location = headers['location'];
        if (const {301, 302, 303, 307, 308}.contains(status) && location != null) {
          await response.data?.stream.drain<void>();
          if (hop >= maxRedirects) throw BookFileDownloadError(BookFileFailure.refused, reason: currentL10n().novelsFileReasonRedirects);
          url = url.resolve(location);
          continue;
        }
        final length = int.tryParse(headers['content-length'] ?? '');
        final total = length ?? file.size;
        if (length != null && length > maxBytes) throw const BookFileDownloadError(BookFileFailure.tooLarge);
        final sink = destination.openWrite();
        var received = 0;
        try {
          await for (final chunk in response.data?.stream ?? const Stream<Uint8List>.empty()) {
            received += chunk.length;
            if (received > maxBytes) throw const BookFileDownloadError(BookFileFailure.tooLarge);
            sink.add(chunk);
            progress?.call(received, total);
          }
        } on DioException catch (e) {
          if (CancelToken.isCancel(e)) throw const BookFileDownloadError(BookFileFailure.cancelled);
          rethrow;
        } finally {
          await sink.close();
        }
        if (cancel?.isCancelled ?? false) throw const BookFileDownloadError(BookFileFailure.cancelled);
        if (status < 200 || status > 299) {
          throw failure(status: status, headers: headers, head: await _head(destination)).withUrl(url);
        }
        final detection = BookFileDetector.detectFile(destination.path);
        final format = detection.format;
        if (format != null) return DownloadedBookFile(destination, format);
        throw switch (detection.rejection) {
          BookFileRejection.html => BookFileDownloadError(BookFileFailure.webPage, host: url.host, status: status),
          BookFileRejection.archive => const BookFileDownloadError(BookFileFailure.archive),
          _ => const BookFileDownloadError(BookFileFailure.unknownFormat),
        };
      }
    } catch (_) {
      try {
        if (await destination.exists()) await destination.delete();
      } catch (_) {}
      rethrow;
    }
  }

  /// The file fetched from the host's hidden page; null when the host is not routed or the page could not fetch it.
  Future<DownloadedBookFile?> _fetchInBrowser(
    NovelBookFile file,
    Uri url, {
    required String site,
    required File destination,
  }) async {
    final transport = browser;
    if (transport == null || !(browserRoutes?.call(url.host) ?? false)) return null;
    final BrowserResponse response;
    try {
      response = await transport.send(BrowserRequest(
        url: url,
        headers: BrowserRoute.browserHeaders({...?file.headers}),
        origins: BrowserRoute.origins(url, Uri.tryParse(site)),
        referrer: referer(site),
        userAgent: userAgents?.userAgent(url.host),
        timeout: const Duration(seconds: 90),
      ));
    } on BrowserTransportException catch (error) {
      if (error.kind == BrowserFailure.challenge) {
        throw BookFileDownloadError(BookFileFailure.challenge, url: url);
      }
      return null;
    }
    if (response.body.length > maxBytes) throw const BookFileDownloadError(BookFileFailure.tooLarge);
    await destination.writeAsBytes(response.body, flush: true);
    final status = response.status;
    if (status < 200 || status > 299) {
      throw failure(status: status, headers: response.headers, head: response.body.take(4096).toList()).withUrl(url);
    }
    final detection = BookFileDetector.detectFile(destination.path);
    final format = detection.format;
    if (format != null) return DownloadedBookFile(destination, format);
    throw switch (detection.rejection) {
      BookFileRejection.html => BookFileDownloadError(BookFileFailure.webPage, host: url.host, status: status),
      BookFileRejection.archive => const BookFileDownloadError(BookFileFailure.archive),
      _ => const BookFileDownloadError(BookFileFailure.unknownFormat),
    };
  }

  static Future<List<int>> _head(File file) async {
    try {
      final handle = await file.open();
      try {
        return await handle.read(4096);
      } finally {
        await handle.close();
      }
    } catch (_) {
      return const [];
    }
  }

  /// What a non-2xx answer means: a browser check (its header, a check page, or any 403/503 web page such as a
  /// waiting page), else a plain status.
  static BookFileDownloadError failure({required int status, required Map<String, String> headers, required List<int> head}) {
    if (CloudflareChallenge.isChallenge(status, headers, head) || _isWaitingPage(status, headers)) {
      return const BookFileDownloadError(BookFileFailure.challenge);
    }
    return BookFileDownloadError(BookFileFailure.http, status: status);
  }

  static bool _isWaitingPage(int status, Map<String, String> headers) =>
      (status == 403 || status == 503) && (headers['content-type'] ?? '').toLowerCase().contains('text/html');
}

/// A step of [NovelDownloadFlow] the row shows (iOS `NovelDownloadFlow.Step`).
enum NovelDownloadStep {
  running,
  checking,
  confirming,
  restarting;

  String? get text => switch (this) {
        running => null,
        checking => currentL10n().novelsFileChecking,
        confirming => currentL10n().novelsFileConfirming,
        restarting => currentL10n().novelsFileRestarting,
      };
}

/// An error as the flow needs it: the text, the address of the check it asks for, whether it is a cancel.
class NovelDownloadReading {
  const NovelDownloadReading({required this.text, this.challenge, this.cancelled = false});
  final String text;
  final Uri? challenge;
  final bool cancelled;
}

sealed class NovelDownloadOutcome<T> {
  const NovelDownloadOutcome();
}

class NovelDownloadDone<T> extends NovelDownloadOutcome<T> {
  const NovelDownloadDone(this.value);
  final T value;
}

class NovelDownloadFailed<T> extends NovelDownloadOutcome<T> {
  const NovelDownloadFailed(this.text, this.challenge);
  final String text;
  final Uri? challenge;
}

class NovelDownloadCancelled<T> extends NovelDownloadOutcome<T> {
  const NovelDownloadCancelled();
}

/// iOS `NovelDownloadFlow`: one press of Download. A browser check keeps the row: a hidden check at the address that
/// showed it, then (when that fails) the visible window there, then the same download again; at most one of each per
/// press. A cancel ends it and nothing restarts.
class NovelDownloadFlow<T> {
  NovelDownloadFlow({
    required this.run,
    required this.hiddenCheck,
    required this.visibleCheck,
    required this.describe,
    this.onStep,
  });

  final Future<T> Function() run;
  final Future<bool> Function(Uri url) hiddenCheck;
  final Future<bool> Function(Uri url) visibleCheck;
  final NovelDownloadReading Function(Object error) describe;
  final void Function(NovelDownloadStep step)? onStep;

  static const maxHidden = 1;
  static const maxVisible = 1;

  bool _cancelled = false;
  int _started = 0;

  /// Runs started so far (1 + automatic restarts).
  int get runs => _started;

  void cancel() => _cancelled = true;

  Future<NovelDownloadOutcome<T>> start() async {
    var hidden = 0;
    var visible = 0;
    while (true) {
      if (_cancelled) return NovelDownloadCancelled<T>();
      _started++;
      onStep?.call(_started == 1 ? NovelDownloadStep.running : NovelDownloadStep.restarting);
      final Object failure;
      try {
        final value = await run();
        return _cancelled ? NovelDownloadCancelled<T>() : NovelDownloadDone<T>(value);
      } catch (e) {
        failure = e;
      }
      final info = describe(failure);
      if (_cancelled || info.cancelled) return NovelDownloadCancelled<T>();
      final target = info.challenge;
      if (target == null) return NovelDownloadFailed<T>(info.text, null);
      var confirmed = false;
      if (hidden < maxHidden) {
        hidden++;
        onStep?.call(NovelDownloadStep.checking);
        confirmed = await hiddenCheck(target);
        if (_cancelled) return NovelDownloadCancelled<T>();
      }
      if (!confirmed && visible < maxVisible) {
        visible++;
        onStep?.call(NovelDownloadStep.confirming);
        confirmed = await visibleCheck(target);
        if (_cancelled) return NovelDownloadCancelled<T>();
      }
      if (!confirmed) return NovelDownloadFailed<T>(info.text, target);
    }
  }
}
