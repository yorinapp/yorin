/// The one HTTP call the tracker clients make, injectable so tests record requests and answer them, plus the small
/// JSON and date helpers they share. The live transport uses Dio, retries once on a dropped connection and maps
/// network failures to [TrackerNetworkError].
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/records.dart';
import 'tracker_models.dart';
import '../../l10n/l10n.dart';

class TrackerRequest {
  const TrackerRequest(this.method, this.url, {this.headers = const {}, this.json, this.form});

  factory TrackerRequest.get(String url, {Map<String, String> headers = const {}}) =>
      TrackerRequest('GET', Uri.parse(url), headers: headers);

  factory TrackerRequest.postJson(String url, Object? body, {Map<String, String> headers = const {}}) =>
      TrackerRequest('POST', Uri.parse(url), headers: headers, json: body);

  final String method;
  final Uri url;
  final Map<String, String> headers;

  /// A JSON body (sent as `application/json` unless [headers] says otherwise).
  final Object? json;

  /// A form body (`application/x-www-form-urlencoded`).
  final Map<String, String>? form;

  TrackerRequest copyWith({Uri? url, Map<String, String>? headers}) =>
      TrackerRequest(method, url ?? this.url, headers: headers ?? this.headers, json: json, form: form);
}

class TrackerResponse {
  const TrackerResponse(this.status, this.body, {this.headers = const {}});

  factory TrackerResponse.text(int status, String text, {Map<String, String> headers = const {}}) =>
      TrackerResponse(status, Uint8List.fromList(utf8.encode(text)), headers: headers);

  final int status;
  final Uint8List body;
  final Map<String, String> headers;

  bool get ok => status >= 200 && status < 300;

  String get text => utf8.decode(body, allowMalformed: true);

  /// The decoded JSON body, null when empty or not JSON.
  Object? get json {
    if (body.isEmpty) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  Map<String, Object?> get object => switch (json) {
        final Map<dynamic, dynamic> map => map.cast<String, Object?>(),
        _ => const {},
      };

  List<Map<String, Object?>> get array => switch (json) {
        final List<dynamic> list => [
            for (final item in list)
              if (item is Map) item.cast<String, Object?>(),
          ],
        _ => const [],
      };

  /// The server's `Retry-After` in seconds.
  double? get retryAfter => double.tryParse(headers['retry-after'] ?? '');
}

typedef TrackerTransport = Future<TrackerResponse> Function(TrackerRequest request);

/// The live transport.
TrackerTransport liveTrackerTransport([Dio? client]) {
  final dio = client ??
      Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 30),
        responseType: ResponseType.bytes,
        validateStatus: (_) => true,
        followRedirects: true,
      ));
  Future<TrackerResponse> once(TrackerRequest request) async {
    final headers = {'Accept': 'application/json', ...request.headers};
    Object? data;
    if (request.form != null) {
      data = request.form!.entries
          .map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
          .join('&');
      headers.putIfAbsent('Content-Type', () => 'application/x-www-form-urlencoded');
    } else if (request.json != null) {
      data = utf8.encode(jsonEncode(request.json));
      headers.putIfAbsent('Content-Type', () => 'application/json');
    }
    final response = await dio.requestUri<List<int>>(
      request.url,
      data: data,
      options: Options(method: request.method, headers: headers, responseType: ResponseType.bytes, validateStatus: (_) => true),
    );
    return TrackerResponse(
      response.statusCode ?? 0,
      Uint8List.fromList(response.data ?? const []),
      headers: {for (final e in response.headers.map.entries) e.key.toLowerCase(): e.value.join(', ')},
    );
  }

  return (request) async {
    for (var attempt = 0;; attempt++) {
      try {
        return await once(request);
      } on DioException catch (e) {
        if (attempt >= 1) {
          final reason = switch (e.type) {
            DioExceptionType.connectionTimeout ||
            DioExceptionType.receiveTimeout ||
            DioExceptionType.sendTimeout =>
              currentL10n().mediaNetTimedOut,
            DioExceptionType.connectionError => currentL10n().mediaTrackerOffline(request.url.host),
            _ => e.message ?? currentL10n().mediaConnectionFailed,
          };
          throw TrackerNetworkError(currentL10n().mediaTalkingTo(request.url.host, reason));
        }
      }
    }
  };
}

final trackerTransportProvider = Provider<TrackerTransport>((ref) => liveTrackerTransport());

// MARK: JSON helpers

int? jsonInt(Object? value) => switch (value) {
      final num n => n.toInt(),
      final String s => int.tryParse(s),
      _ => null,
    };

bool? jsonBool(Object? value) => switch (value) {
      final bool b => b,
      final String s => s == 'true' ? true : (s == 'false' ? false : null),
      _ => null,
    };

String? jsonString(Object? value) => switch (value) {
      final String s => s,
      final num n => '$n',
      _ => null,
    };

Map<String, Object?>? jsonMap(Object? value) =>
    value is Map ? value.cast<String, Object?>() : null;

List<Map<String, Object?>> jsonMaps(Object? value) => [
      if (value is List)
        for (final item in value)
          if (item is Map) item.cast<String, Object?>(),
    ];

// MARK: Dates

/// Milliseconds of a `yyyy-MM-dd` or full ISO 8601 date, 0 when missing or unreadable.
Millis millisFromIso(String? text) {
  if (text == null || text.isEmpty) return 0;
  return DateTime.tryParse(text)?.millisecondsSinceEpoch ?? 0;
}

/// `yyyy-MM-dd` in local time, empty for an unset date (MAL clears a date with an empty string).
String isoDay(Millis millis) {
  if (millis <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(millis);
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// A full UTC ISO 8601 time with milliseconds, null for an unset date.
String? isoDateTime(Millis millis) =>
    millis <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true).toIso8601String();
