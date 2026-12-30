// Local models, one line at a time: the prompts and the rule for "this line failed" (the desktop app's
// yorin_translate::small has the same cases).
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/translation/small_models.dart';

String _ok(String i, String o, String t) {
  final r = smallValidate(i, o, 'en', t);
  expect(r.isOk, isTrue, reason: '$i -> $o ($t): $r');
  return r.text!;
}

SmallReject _bad(String i, String o, String t) {
  final r = smallValidate(i, o, 'en', t);
  expect(r.isOk, isFalse, reason: '$i -> $o ($t): $r');
  return r.reject!;
}

void main() {
  test('a translation passes and is cleaned', () {
    expect(_ok('Wait!', 'Čekaj!', 'sr-Latn'), 'Čekaj!');
    expect(_ok('Huh?', '“Šta?”', 'sr-Latn'), 'Šta?');
    expect(_ok('Huh?', 'Translation: "Što?"', 'hr'), 'Što?');
    expect(_ok("Let's go home.", 'Idemo kući.\n\n(Note: informal)', 'hr'), 'Idemo kući.');
  });

  test('names, sounds and dots may stay', () {
    expect(_ok('...', '...', 'hr'), '...');
    expect(_ok('Sakura!', 'Sakura!', 'hr'), 'Sakura!');
    expect(_ok('Haaaah!!', 'Haaaah!!', 'sr-Latn'), 'Haaaah!!');
  });

  test('copies and English answers fail', () {
    expect(_bad('Where are you going now?', 'Where are you going now?', 'hr'), SmallReject.identical);
    expect(_bad('Stop!', 'Stop!', 'hr'), SmallReject.identical);
    expect(_bad("Let's go home.", "Let's go to the home now", 'hr'), SmallReject.sourceLanguage);
    expect(_bad('Wait!', '', 'hr'), SmallReject.empty);
    expect(_bad('Wait!', '  \n', 'hr'), SmallReject.empty);
  });

  test('Cyrillic for a Latin target fails, but a Cyrillic target wants it', () {
    expect(_bad('Wait!', 'Чекај!', 'sr-Latn'), SmallReject.wrongScript);
    expect(_bad('Wait!', 'Čekaј!', 'hr'), SmallReject.wrongScript);
    expect(_ok('Wait!', 'Чекај!', 'sr'), 'Чекај!');
    expect(_ok('Wait for me, Sakura!', 'Подожди, Sakura!', 'ru'), 'Подожди, Sakura!');
    expect(_bad('Wait!', 'Wait!', 'ru'), SmallReject.wrongScript);
    expect(_bad('Wait!', '待って', 'hr'), SmallReject.wrongScript);
  });

  test('too long and lost placeholders fail', () {
    final long = 'da ' * 60;
    expect(_bad('Yes.', long, 'hr'), SmallReject.tooLong);
    expect(_bad('Hello ⟦1⟧!', 'Zdravo!', 'hr'), SmallReject.placeholders);
    expect(_ok('Hello ⟦1⟧!', 'Zdravo ⟦1⟧!', 'hr'), 'Zdravo ⟦1⟧!');
  });

  test('prompts', () {
    expect(
      smallLineSystem('en', 'sr-Latn'),
      'You translate comic dialogue from English to Serbian (Latin script). Reply with the translation only.',
    );
    expect(smallRetrySystem('en', 'hr'), endsWith('Write in the Latin alphabet only, never in Cyrillic.'));
    expect(smallRetrySystem('en', 'ru'), isNot(contains('Latin alphabet')));
    final t = smallTurns(2, 'en', 'hr', 'Wait!');
    expect(t.length, 8);
    expect(t[7], ('user', 'Wait!'));
    expect(t[1], ('user', 'Where are you going?'));
    expect(t[2], ('assistant', 'Kamo ideš?'));
    expect(smallTurns(1, 'en', 'hr', 'Wait!').length, 2);
    expect(smallTurns(2, 'en', 'ru', 'Wait!').length, 2);
    expect(smallMaxTokens('Wait!'), 37);
    expect(smallNeedsModel('Huh?') && !smallNeedsModel('...') && !smallNeedsModel('99'), isTrue);
  });
}
