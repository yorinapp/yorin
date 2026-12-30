// Local models on the device (about 2B parameters and under, and the 4B ones too): one plain request per line, and
// the rule for "this line failed". Measured in docs/translation-small-models.md; the JSON batch prompt of llm.dart is
// for hosted models ("My AI key"). Same rules as the desktop app's yorin_translate::small.

import 'languages.dart';

/// The system prompt for one line: nothing but the translation comes back.
String smallLineSystem(String source, String target) =>
    'You translate comic dialogue from ${translationPromptName(source)} to ${translationPromptName(target)}. '
    'Reply with the translation only.';

/// The second try for a line that failed: the same prompt, a line on the alphabet when the target is written in Latin
/// letters, and (see [smallExamples]) a few solved lines before the real one.
String smallRetrySystem(String source, String target) {
  final s = smallLineSystem(source, target);
  return _targetScript(target) == _Script.latin ? '$s Write in the Latin alphabet only, never in Cyrillic.' : s;
}

/// Solved example lines (English original, translation) for the retry; none for languages without a set.
List<(String, String)> smallExamples(String target) => switch (target) {
  'sr-Latn' => const [
    ('Where are you going?', 'Kuda ideš?'),
    ("I won't lose to you!", 'Neću izgubiti od tebe!'),
    ('...Understood, Captain.', '...Razumem, kapetane.'),
  ],
  'hr' || 'bs' => const [
    ('Where are you going?', 'Kamo ideš?'),
    ("I won't lose to you!", 'Neću izgubiti od tebe!'),
    ('...Understood, Captain.', '...Razumijem, kapetane.'),
  ],
  _ => const [],
};

/// Upper limit for the answer's tokens: the original's length in characters plus 32 (roughly three times its tokens).
int smallMaxTokens(String input) => input.runes.length + 32;

/// Sampling for these requests: no randomness, and a 1.1 penalty on tokens among the last 64 generated
/// (Gemma 3 1B loops on one word without it). yorin_llama applies both.
const smallRepeatPenalty = 1.1;
const smallPenaltyWindow = 64;

/// Whether the line has anything to translate (a line of only "...", "?!" or digits is kept without asking).
bool smallNeedsModel(String input) => _letters(input) > 0;

/// The chat turns of attempt 1 (plain) or 2 (retry: alphabet line and examples) for [input], as `(role, text)`.
List<(String, String)> smallTurns(int attempt, String source, String target, String input) => [
  if (attempt <= 1)
    ('system', smallLineSystem(source, target))
  else ...[
    ('system', smallRetrySystem(source, target)),
    for (final (user, answer) in smallExamples(target)) ...[('user', user), ('assistant', answer)],
  ],
  ('user', input),
];

/// Why a line was rejected.
enum SmallReject {
  empty('empty'),

  /// Same as the original (a name, a sound or "..." is allowed to stay).
  identical('identical'),

  /// Mostly English words in a non-English answer.
  sourceLanguage('source-language'),

  /// Letters of another script than the target's (Cyrillic for Latin and so on).
  wrongScript('wrong-script'),
  tooLong('too-long'),

  /// A placeholder like ⟦1⟧ is missing, duplicated or invented.
  placeholders('placeholders');

  const SmallReject(this.code);
  final String code;
}

/// A checked line: the text, or why it failed.
class SmallLineResult {
  const SmallLineResult.ok(String this.text) : reject = null;
  const SmallLineResult.failed(SmallReject this.reject) : text = null;

  final String? text;
  final SmallReject? reject;
  bool get isOk => text != null;

  @override
  String toString() => isOk ? 'ok($text)' : 'failed(${reject!.code})';
}

enum _Script { latin, cyrillic, greek, arabic, hebrew, devanagari, thai, cjk, hangul }

_Script? _scriptOf(int u) {
  if ((u >= 0x41 && u <= 0x5A) ||
      (u >= 0x61 && u <= 0x7A) ||
      (u >= 0xC0 && u <= 0x24F) ||
      (u >= 0x1E00 && u <= 0x1EFF)) {
    return _Script.latin;
  }
  if (u >= 0x370 && u <= 0x3FF) return _Script.greek;
  if (u >= 0x400 && u <= 0x52F) return _Script.cyrillic;
  if (u >= 0x590 && u <= 0x5FF) return _Script.hebrew;
  if ((u >= 0x600 && u <= 0x6FF) || (u >= 0x750 && u <= 0x77F)) return _Script.arabic;
  if (u >= 0x900 && u <= 0x97F) return _Script.devanagari;
  if (u >= 0xE00 && u <= 0xE7F) return _Script.thai;
  if ((u >= 0x3040 && u <= 0x30FF) || (u >= 0x3400 && u <= 0x9FFF)) return _Script.cjk;
  if (u >= 0xAC00 && u <= 0xD7AF) return _Script.hangul;
  return null;
}

_Script _targetScript(String target) => switch (target.split('-').first) {
  'ru' || 'uk' || 'bg' || 'be' || 'mk' || 'kk' || 'mn' => _Script.cyrillic,
  'sr' when !target.contains('Latn') => _Script.cyrillic,
  'el' => _Script.greek,
  'ar' || 'fa' || 'ur' => _Script.arabic,
  'he' => _Script.hebrew,
  'hi' || 'mr' || 'ne' => _Script.devanagari,
  'th' => _Script.thai,
  'zh' || 'ja' => _Script.cjk,
  'ko' => _Script.hangul,
  _ => _Script.latin,
};

/// Common English words that are not also common words of the Slavic, Romance or Germanic targets.
const _english = {
  'the', 'you', 'and', 'is', 'are', 'was', 'were', 'it', 'this', 'that', 'what', 'why', 'how', 'who', 'where', //
  'when', "i'm", "i'll", "i've", "i'd", "don't", "can't", "won't", "didn't", "isn't", 'not', 'with', 'for', 'have', //
  'has', 'will', 'we', 'they', 'he', 'she', 'my', 'your', 'his', 'her', 'of', 'at', 'be', 'been', 'but', 'if', //
  'just', 'from', 'out', 'up', 'there', 'here', 'now', 'get', 'go', 'let', "let's", 'stop', 'wait', 'run', 'help', //
  'please', 'sorry', 'thank', 'thanks', 'yes', 'all', 'one', 'did', 'does', 'come', 'want', 'know', 'see', 'look', //
  'take', 'can', 'would', 'could', 'should', 'about', 'never', 'really', 'going', 'gonna', 'back', 'an', 'or', //
  'me', 'us', 'them', 'our', 'their', 'its', 'than', 'then', 'too', 'very', 'more', 'some', 'any', 'no', //
};

/// Words that are English and also a word of some target language: they count for half.
const _ambiguous = {'me', 'no', 'on', 'a', 'i', 'to', 'do', 'so', 'in', 'an', 'or', 'us', 'all', 'one', 'can'};

final _alphabetic = RegExp(r'\p{Alphabetic}', unicode: true);
final _alphanumeric = RegExp(r'[\p{Alphabetic}\p{N}]', unicode: true);
final _wordSplit = RegExp(r"[^\p{Alphabetic}\p{N}'’]+", unicode: true);
final _edgeApostrophes = RegExp(r"^'+|'+$");

List<String> _words(String s) => [
  for (final w in s.split(_wordSplit))
    if (w.replaceAll(_edgeApostrophes, '').replaceAll('’', "'").toLowerCase() case final x when x.isNotEmpty) x,
];

double _englishShare(String text) {
  final w = _words(text);
  if (w.isEmpty) return 0;
  final n = w.where((x) => _english.contains(x) && !_ambiguous.contains(x)).length;
  return n / w.length;
}

int _letters(String s) => _alphabetic.allMatches(s).length;

String _normalized(String s) => _alphanumeric.allMatches(s).map((m) => m[0]!).join().toLowerCase();

List<String> _placeholders(String s) => RegExp('⟦[^⟧]*⟧').allMatches(s).map((m) => m[0]!).toList()..sort();

const _labels = ['Translation:', 'Prijevod:', 'Prevod:', 'Translated:'];
const _quotePairs = {('"', '"'), ('“', '”'), ('„', '“'), ('„', '”')};

/// What a model adds around the translation: quotes, a "Translation:" label, a trailing note, code fences.
String smallCleanLine(String reply) {
  var s = reply.trim();
  if (s.startsWith('```')) s = s.replaceAll(RegExp(r'^`+|`+$'), '').trim();
  for (final label in _labels) {
    if (s.startsWith(label)) s = s.substring(label.length).trim();
  }
  // A note on a new line ("(Note: …)", "Explanation: …") is not part of the line.
  final i = s.indexOf('\n\n');
  if (i >= 0) s = s.substring(0, i);
  s = s.trim();
  final chars = s.runes.map(String.fromCharCode).toList();
  final wrapped =
      chars.length > 2 &&
      _quotePairs.contains((chars.first, chars.last)) &&
      !chars.sublist(1, chars.length - 1).contains(chars.first);
  return (wrapped ? chars.sublist(1, chars.length - 1).join() : s).trim();
}

/// Checks one translated line and returns it cleaned (and in the target's script for `sr-Latn`), or why it failed.
/// [input] is the original text of the line, [source] and [target] language codes.
SmallLineResult smallValidate(String input, String output, String source, String target) {
  final raw = smallCleanLine(output);
  final out = translationScriptOutput(raw, target);
  if (out.trim().isEmpty) return const SmallLineResult.failed(SmallReject.empty);
  if (_placeholders(input).join('\u0000') != _placeholders(out).join('\u0000')) {
    return const SmallLineResult.failed(SmallReject.placeholders);
  }
  final want = _targetScript(target);
  var right = 0, wrong = 0;
  for (final c in raw.runes) {
    final s = _scriptOf(c);
    if (s == null) continue;
    if (s == want) {
      right++;
    } else {
      wrong++;
    }
  }
  // Latin targets take no other letters at all; the others tolerate a name or two in Latin letters.
  final inLetters = _letters(input);
  if (wrong > 0 && (want == _Script.latin || wrong > right || right == 0)) {
    return const SmallLineResult.failed(SmallReject.wrongScript);
  }
  if (out.runes.length > input.runes.length * 3 + 24) return const SmallLineResult.failed(SmallReject.tooLong);
  final same = _normalized(input) == _normalized(out);
  final inputWords = _words(input);
  if (same) {
    // A name, a sound or "..." may stay as it is; a sentence or a plain English word may not.
    final plainWord = source == 'en' && inputWords.length == 1 && _english.contains(inputWords.first);
    if (inLetters > 0 && !plainWord && (inputWords.length >= 2 || _targetScript(target) != _Script.latin)) {
      return const SmallLineResult.failed(SmallReject.identical);
    }
    if (plainWord && source == 'en' && !target.startsWith('en')) {
      return const SmallLineResult.failed(SmallReject.identical);
    }
    return SmallLineResult.ok(out);
  }
  if (_letters(out) >= 6 && _englishShare(out) >= 0.5 && source == 'en' && !target.startsWith('en')) {
    return const SmallLineResult.failed(SmallReject.sourceLanguage);
  }
  return SmallLineResult.ok(out);
}
