// The fixed LLM prompt, the user message, the reply parser and Google's free endpoint. Contract:
// contracts/fixtures/translation/README.md, "LLM prompt and reply" and "Google free".
import 'dart:convert';

import 'languages.dart';
import 'segments.dart';

/// What is being translated; it names the content in the prompt.
enum TranslationContentKind {
  subtitles('subtitle lines from a video'),
  book('paragraphs from a book'),
  manga('speech balloons from a comic page (in reading order)');

  const TranslationContentKind(this.promptDescription);
  final String promptDescription;
}

const translationSystemTemplate =
    'You translate {kind} from {source} into {target}.\n'
    'Reply with JSON only, in exactly this form: {"t":[{"id":1,"text":"..."}]}, with one entry for every id you were '
    'given, in the same order, and nothing else.\n'
    'Rules:\n'
    '- Translate the meaning naturally and keep the tone, as a professional translator would.\n'
    '- Write natural, grammatical {target} as a native writer would: reorder or restructure sentences where {target} '
    'grammar needs it instead of translating word for word.\n'
    r'- Keep line breaks (\n) where they are.'
    '\n'
    '- Keep every placeholder like \u27E61\u27E7 exactly as written, at the matching place in the sentence.\n'
    '- Keep the names of people and places; write them as they are usually written in {target}.\n'
    '- The text may come from OCR or automatic captions and contain misread letters or words (like VAMPZRE for '
    'VAMPIRE): translate the word that was meant, and leave nothing in the source language except names.\n'
    '- Do not add notes, explanations or romanisation, and do not merge or split entries.\n'
    '- "context" holds the text just before these entries, for reference only: do not translate it or return it.';

/// The system prompt for language codes (`auto` for Detect).
String translationSystemPrompt(TranslationContentKind kind, String source, String target) => translationSystemTemplate
    .replaceAll('{kind}', kind.promptDescription)
    .replaceAll('{source}', translationPromptName(source))
    .replaceAll('{target}', translationPromptName(target));

/// A JSON string literal with the contract's escaping (not `jsonEncode`).
String translationJsonString(String s) {
  final out = StringBuffer('"');
  for (final c in s.runes) {
    switch (c) {
      case 0x22:
        out.write(r'\"');
      case 0x5C:
        out.write(r'\\');
      case 0x0A:
        out.write(r'\n');
      case 0x0D:
        out.write(r'\r');
      case 0x09:
        out.write(r'\t');
      default:
        if (c < 0x20) {
          out.write('\\u${c.toRadixString(16).padLeft(4, '0')}');
        } else {
          out.writeCharCode(c);
        }
    }
  }
  out.write('"');
  return out.toString();
}

/// `{"context":[…],"t":[{"id":1,"text":…},…]}`, context left out when empty.
String translationUserMessage(List<String> texts, List<String> context) {
  final parts = <String>[
    if (context.isNotEmpty) '"context":[${context.map(translationJsonString).join(',')}]',
    '"t":[${[for (var i = 0; i < texts.length; i++) '{"id":${i + 1},"text":${translationJsonString(texts[i])}}'].join(',')}]',
  ];
  return '{${parts.join(',')}}';
}

enum TranslationReplyError { invalidJson, duplicateId, unknownId, missingId }

/// The texts of a reply in id order, or why the batch failed.
class TranslationReply {
  const TranslationReply.texts(List<String> this.texts) : error = null;
  const TranslationReply.failed(TranslationReplyError this.error) : texts = null;

  final List<String>? texts;
  final TranslationReplyError? error;
}

int _matchingBrace(String s, int start) {
  var depth = 0;
  var inString = false;
  var escaped = false;
  for (var i = start; i < s.length; i++) {
    final c = s[i];
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (c == r'\') {
        escaped = true;
      } else if (c == '"') {
        inString = false;
      }
      continue;
    }
    if (c == '"') {
      inString = true;
    } else if (c == '{') {
      depth++;
    } else if (c == '}') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

int? _entryId(Object? v) {
  if (v is int) return v;
  if (v is double) return v.isFinite && v == v.truncateToDouble() ? v.toInt() : null;
  if (v is String && v.isNotEmpty && v.codeUnits.every((c) => c >= 48 && c <= 57)) {
    return int.tryParse(v) ?? 1 << 53;
  }
  return null;
}

TranslationReply parseTranslationReply(String reply, int count) {
  List<dynamic>? list;
  for (var j = 0; j < reply.length; j++) {
    if (reply[j] != '{') continue;
    final e = _matchingBrace(reply, j);
    if (e < 0) continue;
    try {
      final o = jsonDecode(reply.substring(j, e + 1));
      if (o is Map && o['t'] is List) {
        list = o['t'] as List;
        break;
      }
    } on FormatException {
      continue;
    }
  }
  if (list == null) return const TranslationReply.failed(TranslationReplyError.invalidJson);
  final entries = <(int, String)>[];
  for (final e in list) {
    if (e is! Map || e['text'] is! String) return const TranslationReply.failed(TranslationReplyError.invalidJson);
    final id = _entryId(e['id']);
    if (id == null) return const TranslationReply.failed(TranslationReplyError.invalidJson);
    entries.add((id, e['text'] as String));
  }
  final seen = <int>{};
  if (entries.any((e) => !seen.add(e.$1))) return const TranslationReply.failed(TranslationReplyError.duplicateId);
  if (entries.any((e) => e.$1 < 1 || e.$1 > count)) {
    return const TranslationReply.failed(TranslationReplyError.unknownId);
  }
  if (entries.length != count) return const TranslationReply.failed(TranslationReplyError.missingId);
  entries.sort((a, b) => a.$1.compareTo(b.$1));
  return TranslationReply.texts([for (final e in entries) e.$2]);
}

const googleUrlTemplate = 'https://translate.googleapis.com/translate_a/single?client=gtx&sl={sl}&tl={tl}&dt=t';
const googleSeparator = '\n|||\n';
const googleContentType = 'application/x-www-form-urlencoded;charset=UTF-8';

String translationPercentEncode(String s) {
  final out = StringBuffer();
  for (final b in utf8.encode(s)) {
    final keep =
        (b >= 0x41 && b <= 0x5A) ||
        (b >= 0x61 && b <= 0x7A) ||
        (b >= 0x30 && b <= 0x39) ||
        b == 0x2D ||
        b == 0x2E ||
        b == 0x5F ||
        b == 0x7E;
    if (keep) {
      out.writeCharCode(b);
    } else {
      out.write('%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
  }
  return out.toString();
}

class GoogleTranslateRequest {
  const GoogleTranslateRequest(this.method, this.url, this.contentType, this.body);
  final String method;
  final String url;
  final String contentType;
  final String body;
}

/// [sl]/[tl] are Google codes ([translationGoogleCode]).
GoogleTranslateRequest googleTranslateRequest(List<String> texts, String sl, String tl) => GoogleTranslateRequest(
  'POST',
  googleUrlTemplate.replaceAll('{sl}', translationPercentEncode(sl)).replaceAll('{tl}', translationPercentEncode(tl)),
  googleContentType,
  'q=${translationPercentEncode(texts.join(googleSeparator))}',
);

/// Splits at `|||` (WS allowed between the bars) and trims each part.
List<String> splitGoogleSeparated(String text) {
  final s = text.runes.toList();
  final parts = <String>[];
  var cur = StringBuffer();
  var i = 0;
  while (i < s.length) {
    if (s[i] == 0x7C) {
      var pipes = 0;
      var j = i;
      var k = i;
      while (j < s.length && pipes < 3) {
        if (s[j] == 0x7C) {
          pipes++;
          j++;
          k = j;
        } else if (isTranslationWs(s[j])) {
          j++;
        } else {
          break;
        }
      }
      if (pipes == 3) {
        parts.add(cur.toString());
        cur = StringBuffer();
        i = k;
        continue;
      }
    }
    cur.writeCharCode(s[i]);
    i++;
  }
  parts.add(cur.toString());
  return parts.map(translationTrim).toList();
}

/// Google's answer: the texts and the detected language, or `invalidResponse` / `separatorMismatch`.
class GoogleTranslateResult {
  const GoogleTranslateResult.texts(List<String> this.texts, this.detected) : error = null;
  const GoogleTranslateResult.failed(String this.error) : texts = null, detected = null;

  final List<String>? texts;
  final String? detected;
  final String? error;
}

GoogleTranslateResult parseGoogleTranslate(String body, int count) {
  Object? data;
  try {
    data = jsonDecode(body);
  } on FormatException {
    return const GoogleTranslateResult.failed('invalidResponse');
  }
  if (data is! List || data.isEmpty || data[0] is! List) return const GoogleTranslateResult.failed('invalidResponse');
  final t = StringBuffer();
  for (final c in data[0] as List) {
    if (c is List && c.isNotEmpty && c[0] is String) t.write(c[0]);
  }
  final detected = data.length > 2 && data[2] is String ? data[2] as String : null;
  final parts = splitGoogleSeparated(normalizeNewlines(t.toString()));
  if (parts.length != count) return const GoogleTranslateResult.failed('separatorMismatch');
  return GoogleTranslateResult.texts(parts, detected);
}
