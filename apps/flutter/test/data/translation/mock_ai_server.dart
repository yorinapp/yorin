// A tiny local server that answers like Google's free endpoint, OpenAI-compatible chat, Anthropic, Gemini and DeepL,
// "translating" by wrapping each text in [XX]...; records the requests so tests can check the shapes.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:yorin/data/translation/translation_http.dart';

class RecordedRequest {
  RecordedRequest(this.method, this.path, this.headers, this.body);
  final String method;
  final String path;
  final Map<String, String> headers;
  final String body;
}

class MockAiServer {
  MockAiServer._(this._server);

  final HttpServer _server;
  final requests = <RecordedRequest>[];

  /// Fail the next N requests with this status.
  int failNext = 0;
  int failStatus = 500;

  /// Make Google's reply drop one part, to test the one-segment fallback.
  bool googleDropsSeparators = false;

  String get base => 'http://127.0.0.1:${_server.port}';

  static Future<MockAiServer> start() async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final m = MockAiServer._(s);
    unawaited(m._serve());
    return m;
  }

  Future<void> close() => _server.close(force: true);

  Future<void> _serve() async {
    await for (final req in _server) {
      final body = await utf8.decodeStream(req);
      final headers = <String, String>{};
      req.headers.forEach((n, v) => headers[n.toLowerCase()] = v.join(','));
      final rec = RecordedRequest(req.method, req.uri.toString(), headers, body);
      requests.add(rec);
      req.response.headers.contentType = ContentType.json;
      if (failNext > 0) {
        failNext--;
        req.response.statusCode = failStatus;
        req.response.write(jsonEncode({'error': {'message': 'mock failure $failStatus'}}));
        await req.response.close();
        continue;
      }
      try {
        req.response.write(_answer(rec));
      } on Object catch (e) {
        req.response.statusCode = 400;
        req.response.write(jsonEncode({'error': {'message': '$e'}}));
      }
      await req.response.close();
    }
  }

  static String _tr(String t) => '[XX] $t';

  String _answer(RecordedRequest r) {
    final path = Uri.parse(r.path).path;
    if (path.contains('translate_a')) {
      final q = Uri.splitQueryString(r.body)['q'] ?? '';
      var parts = q.split('\n|||\n');
      if (googleDropsSeparators && parts.length > 1) parts = [parts.join(' ')];
      final out = parts.map(_tr).join('\n|||\n');
      return jsonEncode([
        [[out, q, null, null, 1]],
        null,
        'ja',
      ]);
    }
    if (path.endsWith('/v2/translate')) {
      final j = jsonDecode(r.body) as Map;
      return jsonEncode({
        'translations': [for (final t in j['text'] as List) {'detected_source_language': 'JA', 'text': _tr(t as String)}],
      });
    }
    if (r.method == 'GET' && path.endsWith('/models')) {
      return jsonEncode({'data': [{'id': 'model-b'}, {'id': 'model-a'}]});
    }
    final j = jsonDecode(r.body) as Map;
    String reply(String userMessage) {
      final u = jsonDecode(userMessage) as Map;
      return jsonEncode({
        't': [for (final e in u['t'] as List) {'id': (e as Map)['id'], 'text': _tr(e['text'] as String)}],
      });
    }
    if (path.endsWith('/chat/completions')) {
      final msgs = j['messages'] as List;
      final user = (msgs.last as Map)['content'] as String;
      return jsonEncode({
        'choices': [{'message': {'role': 'assistant', 'content': '```json\n${reply(user)}\n```'}}],
      });
    }
    if (path.endsWith('/messages')) {
      final msgs = j['messages'] as List;
      final user = (msgs.last as Map)['content'] as String;
      return jsonEncode({'content': [{'type': 'text', 'text': reply(user)}]});
    }
    if (path.contains(':generateContent')) {
      final contents = j['contents'] as List;
      final user = (((contents.last as Map)['parts'] as List).first as Map)['text'] as String;
      return jsonEncode({
        'candidates': [{'content': {'parts': [{'text': reply(user)}]}}],
      });
    }
    throw StateError('unknown path $path');
  }
}

/// Sends every request to [server], keeping the path and query: so the real provider URLs are used and checked.
class RewritingTransport implements TranslationTransport {
  RewritingTransport(this.server, [TranslationTransport? inner]) : _inner = inner ?? DioTranslationTransport();

  final MockAiServer server;
  final TranslationTransport _inner;
  final urls = <String>[];

  @override
  Future<TranslationHttpResult> send(
    String method,
    String url, {
    Map<String, String> headers = const {},
    String? body,
    Duration timeout = const Duration(seconds: 60),
  }) {
    urls.add(url);
    final u = Uri.parse(url);
    final rewritten = '${server.base}${u.path}${u.hasQuery ? '?${u.query}' : ''}';
    return _inner.send(method, rewritten, headers: headers, body: body, timeout: timeout);
  }
}
