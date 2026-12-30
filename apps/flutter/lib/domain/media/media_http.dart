/// The one HTTP call media core clients make (port of `MediaCore/MediaHTTP.swift`), injectable so tests use stubs
/// and the app can route through its own client (proxy, user agent, rate limits).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

class MediaHttpResponse {
  const MediaHttpResponse({required this.status, required this.body});

  /// A UTF-8 body.
  factory MediaHttpResponse.text(int status, String body) =>
      MediaHttpResponse(status: status, body: Uint8List.fromList(utf8.encode(body)));

  final int status;
  final Uint8List body;

  /// The body as UTF-8 text (malformed bytes replaced).
  String get text => utf8.decode(body, allowMalformed: true);
}

enum MediaHttpMethod {
  get('GET'),
  post('POST'),
  delete('DELETE'),

  /// WebDAV folder listings.
  propfind('PROPFIND');

  const MediaHttpMethod(this.rawValue);
  final String rawValue;
}

/// Thrown by clients that only GET when asked for another method, and by stubs for unknown URLs.
class MediaHttpException implements Exception {
  const MediaHttpException(this.message);
  final String message;

  @override
  String toString() => 'MediaHttpException: $message';
}

abstract class MediaHttp {
  const MediaHttp();

  Future<MediaHttpResponse> get(String url, {Map<String, String> headers = const {}});

  /// Any method with an optional body. Implementations that only GET keep this default, which refuses others.
  Future<MediaHttpResponse> send(
    MediaHttpMethod method,
    String url, {
    Map<String, String> headers = const {},
    Uint8List? body,
  }) {
    if (method != MediaHttpMethod.get) {
      throw const MediaHttpException('unsupported method');
    }
    return get(url, headers: headers);
  }
}

/// A plain `dio` implementation. Every status is returned (no throwing on 4xx/5xx), like `URLSession`.
class DioMediaHttp extends MediaHttp {
  DioMediaHttp([Dio? dio]) : _dio = dio ?? Dio();

  final Dio _dio;

  @override
  Future<MediaHttpResponse> get(String url, {Map<String, String> headers = const {}}) =>
      send(MediaHttpMethod.get, url, headers: headers);

  @override
  Future<MediaHttpResponse> send(
    MediaHttpMethod method,
    String url, {
    Map<String, String> headers = const {},
    Uint8List? body,
  }) async {
    final response = await _dio.request<List<int>>(
      url,
      data: body,
      options: Options(
        method: method.rawValue,
        headers: headers,
        responseType: ResponseType.bytes,
        validateStatus: (_) => true,
        followRedirects: true,
      ),
    );
    return MediaHttpResponse(
      status: response.statusCode ?? 0,
      body: Uint8List.fromList(response.data ?? const []),
    );
  }
}
