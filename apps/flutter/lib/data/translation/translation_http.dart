/// The one HTTP call the engines make, behind an interface so tests (and the mock servers) can stand in.
library;

import 'package:dio/dio.dart';

class TranslationHttpResult {
  const TranslationHttpResult(this.status, this.body);
  final int status;
  final String body;
}

abstract interface class TranslationTransport {
  Future<TranslationHttpResult> send(
    String method,
    String url, {
    Map<String, String> headers = const {},
    String? body,
    Duration timeout = const Duration(seconds: 60),
  });
}

class DioTranslationTransport implements TranslationTransport {
  DioTranslationTransport([Dio? dio]) : _dio = dio ?? Dio();

  final Dio _dio;

  @override
  Future<TranslationHttpResult> send(
    String method,
    String url, {
    Map<String, String> headers = const {},
    String? body,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    final r = await _dio.request<String>(
      url,
      data: body,
      options: Options(
        method: method,
        headers: headers,
        responseType: ResponseType.plain,
        sendTimeout: timeout,
        receiveTimeout: timeout,
        validateStatus: (_) => true,
      ),
    );
    return TranslationHttpResult(r.statusCode ?? 0, r.data ?? '');
  }
}
