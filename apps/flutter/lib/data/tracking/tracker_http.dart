/// The network session the trackers share, ported from iOS `TrackerHTTP`: short timeouts, no cookies, one place
/// where a network failure becomes a message naming the step and what went wrong.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'tracker_models.dart';
import '../../l10n/l10n.dart';

/// A response: the status, the body as text and a lazily decoded JSON view.
class TrackerResponse {
  TrackerResponse(this.status, this.body, this.headers);

  final int status;
  final String body;
  final Map<String, String> headers;

  bool get ok => status >= 200 && status < 300;

  /// The body decoded as JSON, or null when it is empty or not JSON.
  Object? get json {
    if (body.isEmpty) return null;
    try {
      return jsonDecode(body);
    } on FormatException {
      return null;
    }
  }

  Map<String, dynamic> get map => json is Map ? Map<String, dynamic>.from(json! as Map) : const {};

  /// A 429's `Retry-After` in seconds, when it is a number.
  double? get retryAfter => double.tryParse((headers['retry-after'] ?? '').trim());
}

class TrackerHttp {
  TrackerHttp({Dio? dio, String userAgent = defaultUserAgent}) : _dio = dio ?? _make(userAgent);

  static const defaultUserAgent = 'Yorin (https://yorin.app)';

  /// Seconds without any data before a request gives up.
  static const requestTimeout = Duration(seconds: 20);

  final Dio _dio;

  static Dio _make(String userAgent) => Dio(BaseOptions(
        connectTimeout: requestTimeout,
        receiveTimeout: requestTimeout,
        sendTimeout: requestTimeout,
        responseType: ResponseType.plain,
        validateStatus: (_) => true,
        headers: {'User-Agent': userAgent},
      ));

  /// Sends a request. [json] is a JSON body, [form] a form-encoded one. A network failure becomes a
  /// [TrackerException] naming [step]; with [retries], a timeout or dropped connection is tried again that many times.
  Future<TrackerResponse> send(
    String method,
    String url, {
    required String step,
    Map<String, String>? headers,
    Map<String, String>? query,
    Object? json,
    Map<String, String>? form,
    String? contentType,
    int retries = 0,
  }) async {
    final options = Options(method: method, headers: {...?headers}, contentType: contentType);
    Object? data;
    if (json != null) {
      data = jsonEncode(json);
      options.contentType ??= Headers.jsonContentType;
    } else if (form != null) {
      data = form.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&');
      options.contentType ??= Headers.formUrlEncodedContentType;
    }
    try {
      final response = await _dio.request<String>(url, data: data, queryParameters: query, options: options);
      final out = <String, String>{
        for (final e in response.headers.map.entries) e.key.toLowerCase(): e.value.join(','),
      };
      return TrackerResponse(response.statusCode ?? 0, response.data ?? '', out);
    } on DioException catch (error) {
      if (retries > 0 && _isTransient(error)) {
        return send(method, url,
            step: step, headers: headers, query: query, json: json, form: form, contentType: contentType, retries: retries - 1);
      }
      throw describe(error, step: step, host: Uri.tryParse(url)?.host);
    }
  }

  Future<TrackerResponse> get(String url, {required String step, Map<String, String>? headers, Map<String, String>? query, int retries = 1}) =>
      send('GET', url, step: step, headers: headers, query: query, retries: retries);

  static bool _isTransient(DioException error) =>
      error.type == DioExceptionType.connectionTimeout ||
      error.type == DioExceptionType.receiveTimeout ||
      error.type == DioExceptionType.sendTimeout;

  /// The user-facing reason for a network failure in [step].
  static TrackerException describe(DioException error, {required String step, String? host}) {
    final l10n = currentL10n();
    final server = (host == null || host.isEmpty) ? l10n.coreHttpTheServer : host;
    switch (error.type) {
      case DioExceptionType.cancel:
        return TrackerException.api(l10n.coreHttpCancelled);
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return TrackerException.api(l10n.coreHttpTimedOut(step, server, requestTimeout.inSeconds));
      case DioExceptionType.badCertificate:
        return TrackerException.api(l10n.coreHttpCertRefused(step, server));
      case DioExceptionType.connectionError:
        final text = '${error.error}'.toLowerCase();
        if (text.contains('failed host lookup') || text.contains('nodename')) {
          return TrackerException.api(l10n.coreHttpLookupFailed(step, server));
        }
        return TrackerException.api(l10n.coreHttpOffline(step, server));
      default:
        return TrackerException.api(l10n.coreHttpFailed(step, '${error.message ?? error.error ?? l10n.coreUnknownError}'));
    }
  }
}

final trackerHttpProvider = Provider<TrackerHttp>((ref) => TrackerHttp());
