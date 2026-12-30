/// The engines: Google's free endpoint, the LLM providers and DeepL. Each takes protected segment texts and returns
/// one text per input, in order, or throws a [TranslationException]. Request shapes and replies are the shared core's
/// (`lib/domain/translation`); this file only sends them.
library;

import 'dart:convert';

import '../../domain/translation/batch.dart';
import '../../domain/translation/languages.dart';
import '../../domain/translation/llm.dart';
import '../../domain/translation/providers.dart';
import 'translation_http.dart';

enum TranslationErrorKind { network, rateLimited, auth, badReply, unsupported, unavailable, other }

class TranslationException implements Exception {
  const TranslationException(this.kind, this.message, {this.status});

  final TranslationErrorKind kind;

  /// Safe to show: the provider's own error message at most, never a key.
  final String message;
  final int? status;

  @override
  String toString() => 'TranslationException(${kind.name}, $status, $message)';
}

/// What one request carries.
class TranslationRequest {
  const TranslationRequest({
    required this.texts,
    this.context = const [],
    required this.source,
    required this.target,
    required this.kind,
    this.isCancelled,
  });

  final List<String> texts;
  final List<String> context;
  final String source;
  final String target;
  final TranslationContentKind kind;

  /// True once the caller no longer wants the result: an engine that runs long (an on-device model) stops early.
  final bool Function()? isCancelled;
}

abstract class TranslationEngine {
  /// The provider id or on-device engine id, for cache keys (`google`, `openai`, `deepl`, `mlkit`).
  String get engineId;

  /// The model, `""` when there is none.
  String get model;

  TranslationBatchOptions get batchOptions;

  /// How many requests may run at once.
  int get concurrency => 3;

  /// Called once before the first request: downloads a model, checks a key. Throws a [TranslationException].
  Future<void> prepare(String source, String target) async {}

  Future<List<String>> translate(TranslationRequest request);

  /// Whether [output], the translation of [input], goes into the cache.
  bool cacheable(String input, String output) => true;
}

String _errorMessage(String body, int status) {
  try {
    final j = jsonDecode(body);
    if (j is Map) {
      final e = j['error'];
      if (e is Map && e['message'] is String) return e['message'] as String;
      if (e is String) return e;
      if (j['message'] is String) return j['message'] as String;
    }
  } on Object {
    // Not JSON.
  }
  return 'HTTP $status';
}

TranslationException _httpError(TranslationHttpResult r) {
  final message = _errorMessage(r.body, r.status);
  final kind = switch (r.status) {
    429 => TranslationErrorKind.rateLimited,
    401 || 403 || 456 => TranslationErrorKind.auth,
    _ => TranslationErrorKind.other,
  };
  return TranslationException(kind, message, status: r.status);
}

Future<TranslationHttpResult> _send(
  TranslationTransport http,
  String method,
  String url,
  Map<String, String> headers,
  String? body,
) async {
  try {
    return await http.send(method, url, headers: headers, body: body);
  } on Object catch (e) {
    throw TranslationException(TranslationErrorKind.network, e.runtimeType.toString());
  }
}

class GoogleFreeEngine extends TranslationEngine {
  GoogleFreeEngine(this.http);

  final TranslationTransport http;

  @override
  String get engineId => 'google';
  @override
  String get model => '';
  @override
  TranslationBatchOptions get batchOptions => TranslationBatchOptions.online;

  @override
  Future<List<String>> translate(TranslationRequest r) async {
    final sl = translationGoogleCode(r.source);
    final tl = translationGoogleCode(r.target);
    try {
      return await _batch(r.texts, sl, tl);
    } on TranslationException catch (e) {
      // The parts did not line up with the segments: one segment per request, as the contract says.
      if (e.kind != TranslationErrorKind.badReply || r.texts.length < 2) rethrow;
      return [for (final t in r.texts) (await _batch([t], sl, tl)).first];
    }
  }

  Future<List<String>> _batch(List<String> texts, String sl, String tl) async {
    final req = googleTranslateRequest(texts, sl, tl);
    final res = await _send(http, req.method, req.url, {'Content-Type': req.contentType}, req.body);
    if (res.status < 200 || res.status >= 300) throw _httpError(res);
    final parsed = parseGoogleTranslate(res.body, texts.length);
    if (parsed.texts == null) {
      throw TranslationException(TranslationErrorKind.badReply, parsed.error ?? 'invalidResponse');
    }
    return parsed.texts!;
  }
}

class LlmEngine extends TranslationEngine {
  LlmEngine(this.http, this.provider, {required this.key, this.baseUrl = '', String model = ''})
    : _model = model.isEmpty ? provider.defaultModel : model;

  final TranslationTransport http;
  final TranslationProvider provider;
  final String key;
  final String baseUrl;
  final String _model;

  @override
  String get engineId => provider.id;
  @override
  String get model => _model;
  @override
  TranslationBatchOptions get batchOptions => TranslationBatchOptions.preset(provider.batch)!;

  @override
  Future<List<String>> translate(TranslationRequest r) async {
    final req = llmTranslationRequest(
      provider,
      baseUrl: baseUrl,
      model: _model,
      key: key,
      system: translationSystemPrompt(r.kind, r.source, r.target),
      user: translationUserMessage(r.texts, r.context),
    );
    if (req == null) throw const TranslationException(TranslationErrorKind.unsupported, 'No chat request');
    final res = await _send(http, req.method, req.url, req.headers, jsonEncode(req.body));
    if (res.status < 200 || res.status >= 300) throw _httpError(res);
    Object? decoded;
    try {
      decoded = jsonDecode(res.body);
    } on FormatException {
      throw const TranslationException(TranslationErrorKind.badReply, 'The reply is not JSON');
    }
    final text = extractTranslationReply(provider.family, decoded);
    if (text is! String) {
      throw const TranslationException(TranslationErrorKind.badReply, 'The reply has no text');
    }
    final parsed = parseTranslationReply(text, r.texts.length);
    if (parsed.texts == null) {
      throw TranslationException(TranslationErrorKind.badReply, parsed.error!.name);
    }
    return parsed.texts!;
  }
}

class DeepLEngine extends TranslationEngine {
  DeepLEngine(this.http, {required this.key});

  final TranslationTransport http;
  final String key;

  @override
  String get engineId => 'deepl';
  @override
  String get model => '';
  @override
  TranslationBatchOptions get batchOptions => TranslationBatchOptions.deepl;

  @override
  Future<List<String>> translate(TranslationRequest r) async {
    final req = deeplTranslationRequest(key, r.texts, r.source, r.target);
    if (req == null) {
      throw const TranslationException(TranslationErrorKind.unsupported, 'DeepL does not offer this language');
    }
    final res = await _send(http, req.method, req.url, req.headers, jsonEncode(req.body));
    if (res.status < 200 || res.status >= 300) throw _httpError(res);
    Object? decoded;
    try {
      decoded = jsonDecode(res.body);
    } on FormatException {
      throw const TranslationException(TranslationErrorKind.badReply, 'The reply is not JSON');
    }
    final list = extractTranslationReply('deepl', decoded);
    if (list is! List<String> || list.length != r.texts.length) {
      throw const TranslationException(TranslationErrorKind.badReply, 'DeepL returned a different number of texts');
    }
    return list;
  }
}

/// Lists a provider's models (`GET {base}{modelsPath}`) for the model picker; empty when it can't.
Future<List<String>> listProviderModels(
  TranslationTransport http,
  TranslationProvider p, {
  required String baseUrl,
  required String key,
}) async {
  final path = p.modelsPath;
  if (path == null) return const [];
  final base = translationBaseUrl(p, baseUrl);
  final authHeader = switch (p.family) {
    'anthropic-messages' => 'x-api-key',
    'gemini' => 'x-goog-api-key',
    _ => 'Authorization',
  };
  final headers = <String, String>{
    if (key.isNotEmpty) authHeader: authHeader == 'Authorization' ? 'Bearer $key' : key,
    if (p.family == 'anthropic-messages') 'anthropic-version': '2023-06-01',
  };
  try {
    final res = await http.send('GET', '$base$path', headers: headers, timeout: const Duration(seconds: 15));
    if (res.status < 200 || res.status >= 300) return const [];
    final j = jsonDecode(res.body);
    final items = j is Map ? (j['data'] ?? j['models']) : null;
    if (items is! List) return const [];
    final ids = <String>[
      for (final m in items)
        if (m is Map && (m['id'] ?? m['name']) is String)
          ((m['id'] ?? m['name']) as String).replaceFirst('models/', ''),
    ]..sort();
    return ids;
  } on Object {
    return const [];
  }
}
