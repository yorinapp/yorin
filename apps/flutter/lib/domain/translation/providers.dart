// Provider presets, request shapes, reply extraction and the backed-up settings. Contract:
// contracts/fixtures/translation/README.md, "Providers" and "Backup". No keys here: the caller passes the user's key.
import 'languages.dart';
import 'segments.dart';

class TranslationProvider {
  const TranslationProvider(
    this.id,
    this.name,
    this.mode,
    this.family,
    this.baseUrl,
    this.baseUrlEditable,
    this.key,
    this.defaultModel,
    this.modelsPath,
    this.jsonMode,
    this.freeTier,
    this.keyUrl,
    this.batch,
  );

  final String id;
  final String name;

  /// `online` or `key`.
  final String mode;

  /// `google-free`, `openai-chat`, `anthropic-messages`, `gemini` or `deepl`.
  final String family;
  final String baseUrl;
  final bool baseUrlEditable;

  /// `required`, `optional` or `none`.
  final String key;
  final String defaultModel;
  final String? modelsPath;
  final bool jsonMode;
  final bool freeTier;
  final String? keyUrl;

  /// The batch preset (`online`, `llm`, `deepl`).
  final String batch;
}

const deeplFreeBaseUrl = 'https://api-free.deepl.com';

const translationProviders = <TranslationProvider>[
  TranslationProvider(
    'google',
    'Google (free)',
    'online',
    'google-free',
    'https://translate.googleapis.com',
    false,
    'none',
    '',
    null,
    false,
    true,
    null,
    'online',
  ),
  TranslationProvider(
    'openai',
    'OpenAI (ChatGPT)',
    'key',
    'openai-chat',
    'https://api.openai.com/v1',
    false,
    'required',
    'gpt-4.1-mini',
    '/models',
    true,
    false,
    'https://platform.openai.com/api-keys',
    'llm',
  ),
  TranslationProvider(
    'anthropic',
    'Anthropic (Claude)',
    'key',
    'anthropic-messages',
    'https://api.anthropic.com/v1',
    false,
    'required',
    'claude-haiku-4-5',
    '/models',
    false,
    false,
    'https://console.anthropic.com/settings/keys',
    'llm',
  ),
  TranslationProvider(
    'gemini',
    'Google Gemini',
    'key',
    'gemini',
    'https://generativelanguage.googleapis.com/v1beta',
    false,
    'required',
    'gemini-2.5-flash',
    '/models',
    true,
    true,
    'https://aistudio.google.com/apikey',
    'llm',
  ),
  TranslationProvider(
    'deepl',
    'DeepL',
    'key',
    'deepl',
    'https://api.deepl.com',
    false,
    'required',
    '',
    null,
    false,
    true,
    'https://www.deepl.com/your-account/keys',
    'deepl',
  ),
  TranslationProvider(
    'groq',
    'Groq',
    'key',
    'openai-chat',
    'https://api.groq.com/openai/v1',
    false,
    'required',
    'llama-3.3-70b-versatile',
    '/models',
    true,
    true,
    'https://console.groq.com/keys',
    'llm',
  ),
  TranslationProvider(
    'openrouter',
    'OpenRouter',
    'key',
    'openai-chat',
    'https://openrouter.ai/api/v1',
    false,
    'required',
    'google/gemini-2.5-flash',
    '/models',
    false,
    true,
    'https://openrouter.ai/keys',
    'llm',
  ),
  TranslationProvider(
    'deepseek',
    'DeepSeek',
    'key',
    'openai-chat',
    'https://api.deepseek.com/v1',
    false,
    'required',
    'deepseek-chat',
    '/models',
    true,
    false,
    'https://platform.deepseek.com/api_keys',
    'llm',
  ),
  TranslationProvider(
    'ollama',
    'Ollama',
    'key',
    'openai-chat',
    'http://localhost:11434/v1',
    true,
    'none',
    '',
    '/models',
    false,
    true,
    null,
    'llm',
  ),
  TranslationProvider(
    'lmstudio',
    'LM Studio',
    'key',
    'openai-chat',
    'http://localhost:1234/v1',
    true,
    'none',
    '',
    '/models',
    false,
    true,
    null,
    'llm',
  ),
  TranslationProvider(
    'custom',
    'Other (OpenAI-compatible)',
    'key',
    'openai-chat',
    '',
    true,
    'optional',
    '',
    '/models',
    false,
    false,
    null,
    'llm',
  ),
];

TranslationProvider? translationProvider(String id) {
  for (final p in translationProviders) {
    if (p.id == id) return p;
  }
  return null;
}

class TranslationHttpRequest {
  const TranslationHttpRequest(this.method, this.url, this.headers, this.body);
  final String method;
  final String url;
  final Map<String, String> headers;

  /// A JSON object for `jsonEncode`.
  final Map<String, Object?> body;
}

/// The base URL in use: the user's when the preset allows it and it isn't empty, without trailing `/`.
String translationBaseUrl(TranslationProvider p, String userBaseUrl) {
  var b = p.baseUrlEditable && userBaseUrl.isNotEmpty ? userBaseUrl : p.baseUrl;
  while (b.endsWith('/')) {
    b = b.substring(0, b.length - 1);
  }
  return b;
}

/// A chat request for an LLM provider; null for Google free and DeepL.
TranslationHttpRequest? llmTranslationRequest(
  TranslationProvider p, {
  required String baseUrl,
  required String model,
  required String key,
  required String system,
  required String user,
}) {
  final b = translationBaseUrl(p, baseUrl);
  final m = model.isEmpty ? p.defaultModel : model;
  switch (p.family) {
    case 'openai-chat':
      return TranslationHttpRequest(
        'POST',
        '$b/chat/completions',
        {'Content-Type': 'application/json', if (key.isNotEmpty) 'Authorization': 'Bearer $key'},
        {
          'model': m,
          'messages': [
            {'role': 'system', 'content': system},
            {'role': 'user', 'content': user},
          ],
          if (p.jsonMode) 'response_format': {'type': 'json_object'},
        },
      );
    case 'anthropic-messages':
      return TranslationHttpRequest(
        'POST',
        '$b/messages',
        {'Content-Type': 'application/json', 'anthropic-version': '2023-06-01', 'x-api-key': key},
        {
          'model': m,
          'max_tokens': 8192,
          'temperature': 0,
          'system': system,
          'messages': [
            {'role': 'user', 'content': user},
          ],
        },
      );
    case 'gemini':
      return TranslationHttpRequest(
        'POST',
        '$b/models/$m:generateContent',
        {'Content-Type': 'application/json', 'x-goog-api-key': key},
        {
          'systemInstruction': {
            'parts': [
              {'text': system},
            ],
          },
          'contents': [
            {
              'role': 'user',
              'parts': [
                {'text': user},
              ],
            },
          ],
          'generationConfig': {'temperature': 0, 'responseMimeType': 'application/json'},
        },
      );
    default:
      return null;
  }
}

/// A DeepL request; null when DeepL doesn't offer one of the languages.
TranslationHttpRequest? deeplTranslationRequest(String key, List<String> texts, String source, String target) {
  final base = key.endsWith(':fx') ? deeplFreeBaseUrl : translationProvider('deepl')!.baseUrl;
  final t = translationLanguage(target)?.deeplTarget;
  if (t == null) return null;
  String? s;
  if (source != translationAuto) {
    s = translationLanguage(source)?.deeplSource;
    if (s == null) return null;
  }
  return TranslationHttpRequest(
    'POST',
    '$base/v2/translate',
    {'Content-Type': 'application/json', 'Authorization': 'DeepL-Auth-Key $key'},
    {'text': texts, 'target_lang': t, 'source_lang': ?s},
  );
}

String? _concat(Object? items, {required bool typed}) {
  if (items is! List) return null;
  final out = StringBuffer();
  var any = false;
  for (final o in items) {
    if (o is! Map) continue;
    if (typed && o['type'] != 'text') continue;
    final t = o['text'];
    if (t is String) {
      out.write(t);
      any = true;
    }
  }
  return any ? out.toString() : null;
}

/// The model's text (a String) or DeepL's texts (a `List<String>`) from a decoded JSON response; null when it has none.
Object? extractTranslationReply(String family, Object? response) {
  if (response is! Map) return null;
  switch (family) {
    case 'openai-chat':
      final choices = response['choices'];
      final choice = choices is List && choices.isNotEmpty ? choices.first : null;
      final message = choice is Map ? choice['message'] : null;
      final content = message is Map ? message['content'] : null;
      return content is String ? content : null;
    case 'anthropic-messages':
      return _concat(response['content'], typed: true);
    case 'gemini':
      final cands = response['candidates'];
      final cand = cands is List && cands.isNotEmpty ? cands.first : null;
      final content = cand is Map ? cand['content'] : null;
      return _concat(content is Map ? content['parts'] : null, typed: false);
    case 'deepl':
      final list = response['translations'];
      if (list is! List) return null;
      final out = <String>[];
      for (final t in list) {
        final text = t is Map ? t['text'] : null;
        if (text is! String) return null;
        out.add(text);
      }
      return out;
    default:
      return null;
  }
}

/// One backed-up translation setting: its type (`bool`, `sint64`, `double`, `string`) and rule.
class TranslationSettingKey {
  const TranslationSettingKey(this.key, this.type, this.defaultValue, {this.min, this.max, this.step, this.values});
  final String key;
  final String type;
  final Object defaultValue;
  final num? min;
  final num? max;
  final double? step;
  final List<String>? values;
}

/// `translation.*` keys in `ShioriExtras` field 5.
const translationSettingKeys = <TranslationSettingKey>[
  TranslationSettingKey('translation.mode', 'string', 'online', values: ['online', 'device', 'key']),
  TranslationSettingKey('translation.source', 'string', 'auto'),
  TranslationSettingKey('translation.target', 'string', ''),
  TranslationSettingKey('translation.provider', 'string', 'openai'),
  TranslationSettingKey('translation.model', 'string', ''),
  TranslationSettingKey('translation.baseUrl', 'string', ''),
  TranslationSettingKey('translation.deviceModel', 'string', ''),
  TranslationSettingKey('translation.subtitles.selectWhenReady', 'bool', true),
  TranslationSettingKey('translation.subtitles.saveWithDownloads', 'bool', true),
  TranslationSettingKey('translation.books.show', 'string', 'translated', values: ['translated', 'original', 'both']),
  TranslationSettingKey('translation.books.ahead', 'sint64', 3, min: 1, max: 10),
  TranslationSettingKey('translation.manga.ocr', 'string', 'accurate', values: ['fast', 'accurate']),
  TranslationSettingKey('translation.manga.minConfidence', 'double', 0.5, min: 0.0, max: 1.0, step: 0.05),
  TranslationSettingKey('translation.manga.font', 'string', ''),
  TranslationSettingKey('translation.manga.textCase', 'string', 'auto', values: ['auto', 'upper', 'normal']),
  TranslationSettingKey('translation.manga.ahead', 'sint64', 2, min: 0, max: 5),
  TranslationSettingKey('translation.manga.showOriginal', 'bool', false),
];

bool _textOk(String key, String v) {
  final n = codePointLength(v);
  switch (key) {
    case 'translation.source':
      return v == translationAuto || translationLanguage(v) != null;
    case 'translation.target':
      return v.isEmpty || translationLanguage(v) != null;
    case 'translation.provider':
      return translationProviders.any((p) => p.mode == 'key' && p.id == v);
    case 'translation.baseUrl':
      final l = v.toLowerCase();
      return v.isEmpty || ((l.startsWith('http://') || l.startsWith('https://')) && n <= 500);
    case 'translation.manga.font':
      return n <= 100;
    default:
      return n <= 200;
  }
}

/// The value to apply after a restore: `(skip: true, …)` when the key isn't a translation setting. Values are
/// `bool`, `int`, `double` or `String`, as the backup's `Setting` carries them.
({bool skip, Object? value}) normalizeTranslationSetting(String key, Object? value, Object? current) {
  TranslationSettingKey? k;
  for (final s in translationSettingKeys) {
    if (s.key == key) k = s;
  }
  if (k == null) return (skip: true, value: null);
  switch (k.type) {
    case 'bool':
      return (skip: false, value: value is bool ? value : current);
    case 'sint64':
      if (value is! int) return (skip: false, value: current);
      return (skip: false, value: value.clamp(k.min!.toInt(), k.max!.toInt()));
    case 'double':
      if (value is! num) return (skip: false, value: current);
      final lo = k.min!.toDouble();
      final v = value.toDouble().clamp(lo, k.max!.toDouble());
      return (skip: false, value: lo + ((v - lo) / k.step! + 0.5).floorToDouble() * k.step!);
    default:
      if (value is! String) return (skip: false, value: current);
      final v = translationTrim(value);
      final ok = k.values != null ? k.values!.contains(v) : _textOk(key, v);
      return (skip: false, value: ok ? v : current);
  }
}
