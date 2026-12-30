import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/chapter_recognition.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/scanlator_filter.dart';

/// Ports of iOS `ChapterRecognitionTests` (J2K's ChapterRecognition.kt comments and Tachiyomi's former
/// ChapterRecognitionTest) and `ScanlatorFilterTests`.
void main() {
  group('ChapterRecognition', () {
    const cases = <(String, String, double)>[
      ('Mokushiroku Alice', 'Mokushiroku Alice Vol.1 Ch. 4: Misrepresentation', 4),
      ('Bleach', 'Bleach 567: Down With Snowwhite', 567),
      ('Solanin', 'Solanin 028 Vol. 2', 28),
      ('Prison School', 'Prison School 12 v.1 vol004 version1243 volume64', 12),
      ('One Piece', 'One Piece 12 special', 12.97),
      ('Ayame', 'Vol.1 Ch.4.1: Extra', 4.1),
      ('Ayame', 'Ch.4a: Part A', 4.1),
      ('Ayame', 'Ch.4.b: Part B', 4.2),
      ('Ayame', 'Ch.4 extra', 4.99),
      ('Ayame', 'Ch.4 omake', 4.98),
      ('Kuro', 'Chapter 13', 13),
      ('Kuro', 'Chapter 13-5', 13.5),
      ('Kuro', 'Ch.036', 36),
      ('Kuro', 'Oneshot', -1),
    ];
    for (final (manga, name, expected) in cases) {
      test('$name → $expected', () {
        expect(ChapterRecognition.parseChapterNumber(name, manga), closeTo(expected, 0.0001));
      });
    }

    test('keeps a number the source gave', () {
      expect(ChapterRecognition.parseChapterNumber('Ch.5', '', current: 7), 7);
      expect(ChapterRecognition.parseChapterNumber('Ch.5', '', current: -2), -2);
    });

    test('stores numbers as iOS does: rounded through float32', () {
      expect(ChapterRecognition.parseChapterNumber('Ch.10.1', ''), toFloat32(10.1));
      expect(ChapterRecognition.parseChapterNumber('Ch.10.1', ''), isNot(10.1));
      expect(ChapterRecognition.parseChapterNumber('Ch.10.5', ''), 10.5);
    });
  });

  group('ChapterSanitizer', () {
    test('drops the title and separators', () {
      expect(ChapterSanitizer.sanitize('  One Piece - Chapter 1 ', 'One Piece'), 'Chapter 1');
      expect(ChapterSanitizer.sanitize('Chapter 2:', 'Other'), 'Chapter 2');
      expect(ChapterSanitizer.sanitize('Chapter 3', ''), 'Chapter 3');
    });
  });

  group('ScanlatorFilter', () {
    ChapterRecord chapter(int id, String? scanlator) =>
        ChapterRecord(id: id, mangaId: 1, url: '/c/$id', name: 'Ch.$id', scanlator: scanlator);

    test('encodes sorted with brackets and decodes back', () {
      expect(ScanlatorFilter.encode({'b', 'a', ''}), '[a][b]');
      expect(ScanlatorFilter.encode({}), isNull);
      expect(ScanlatorFilter.decode('[a][b]'), {'a', 'b'});
      expect(ScanlatorFilter.decode('solo'), {'solo'});
      expect(ScanlatorFilter.decode(null), isEmpty);
    });

    test('hides excluded scanlators but never chapters without one, keeping the current chapter', () {
      final chapters = [chapter(1, 'a'), chapter(2, 'b'), chapter(3, null), chapter(4, '  ')];
      expect(ScanlatorFilter.visible(chapters, {'a'}).map((c) => c.id), [2, 3, 4]);
      const manga = MangaRecord(source: 1, url: '/m', title: 'M', filteredScanlators: '[a][b]');
      expect(ScanlatorFilter.visibleFor(chapters, manga, keeping: 2).map((c) => c.id), [2, 3, 4]);
      expect(ScanlatorFilter.scanlatorsIn(chapters), ['a', 'b']);
    });
  });

  group('ChapterFlags', () {
    test('match J2K bits', () {
      final flags = const ChapterFlags(0)
          .withSortDescending(false)
          .withSorting(ChapterSorting.uploadDate)
          .withUnreadFilter(TriFilter.only)
          .withBookmarkedFilter(TriFilter.exclude)
          .withDisplayNumber(true);
      expect(const ChapterFlags(0).sortDescending, isTrue);
      expect(flags.rawValue, 0x01 | 0x200 | 0x02 | 0x40 | 0x100000);
      expect(flags.unreadFilter, TriFilter.only);
      expect(flags.downloadedFilter, TriFilter.all);
      expect(flags.sorting, ChapterSorting.uploadDate);
    });
  });
}
