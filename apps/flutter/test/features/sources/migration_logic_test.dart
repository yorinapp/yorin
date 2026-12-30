import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/sources/migration_logic.dart';

void main() {
  test('titles are cleaned of brackets and punctuation', () {
    expect(MigrationTitleMatch.clean('One Piece (Official) [Colored]'), 'one piece');
    expect(MigrationTitleMatch.clean('Re:Zero - Starting Life!'), 're zero starting life');
    expect(MigrationTitleMatch.clean('[Oneshot] (x)'), 'oneshot x');
  });

  test('similarity runs from 0 to 1', () {
    expect(MigrationTitleMatch.similarity('abc', 'abc'), 1);
    expect(MigrationTitleMatch.similarity('', ''), 1);
    expect(MigrationTitleMatch.similarity('abc', 'xyz'), 0);
    expect(MigrationTitleMatch.similarity('kitten', 'sitting'), closeTo(1 - 3 / 7, 1e-9));
  });

  test('the best candidate at or above the threshold wins, ties keep the source order', () {
    final titles = ['Totally Different', 'One Piece (Colored)', 'One Piece', 'One Piece'];
    expect(MigrationTitleMatch.best('One Piece', titles, (t) => t), 'One Piece (Colored)');
    expect(MigrationTitleMatch.best('Zzzzzz', ['Abcdef', 'Ghijkl'], (t) => t), isNull);
  });

  test('flags convert to the options', () {
    const flags = MigrationFlags(MigrationFlags.chapters | MigrationFlags.tracking);
    expect(flags.has(MigrationFlags.categories), isFalse);
    final options = flags.toOptions();
    expect((options.chapters, options.categories, options.tracking), (true, false, true));
    expect(flags.toggled(MigrationFlags.categories, true).flags, 7);
    expect(MigrationFlags.all.toggled(MigrationFlags.chapters, false).flags, 6);
  });

  test('advanced search cleans the title and queries by words', () {
    expect(MigrationDeepSearch.clean('Big Story (Official) [Colored]!'), 'big story');
    expect(MigrationDeepSearch.queries('big story here'), ['big story here', 'story here', 'story', 'big story', 'big']);
    expect(MigrationDeepSearch.queries('word'), ['word']);
  });

  test('advanced search picks the closest result of every query, with the extra keywords', () async {
    final asked = <String>[];
    final best = await MigrationDeepSearch.best<String>('Big Story', 'extra', (query) async {
      asked.add(query);
      return query.startsWith('big story') ? ['Other Thing', 'Big Story'] : ['Nothing'];
    }, (t) => t);
    expect(best, 'Big Story');
    expect(asked, everyElement(endsWith(' extra')));
  });
}
