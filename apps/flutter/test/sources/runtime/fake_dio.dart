import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// One answer of [FakeAdapter].
class FakeReply {
  const FakeReply(this.status, {this.body = '', this.headers = const {}});
  final int status;
  final String body;
  final Map<String, List<String>> headers;
}

/// A dio adapter that answers from [handler] and records every request.
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.handler);

  final FakeReply Function(RequestOptions options) handler;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    final reply = handler(options);
    return ResponseBody.fromBytes(utf8.encode(reply.body), reply.status, headers: reply.headers);
  }

  @override
  void close({bool force = false}) {}
}

Dio fakeDio(FakeAdapter adapter) => Dio()..httpClientAdapter = adapter;
