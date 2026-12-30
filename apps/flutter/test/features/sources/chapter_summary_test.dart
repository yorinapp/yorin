// Migration's chapter summary (iOS ChapterSummary): "12 chapters · latest 11" and whether a match is ahead.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/sources/migration_logic.dart';
import 'package:yorin/l10n/l10n.dart';

void main() {
  test('count and the highest known number, unknown (negative) numbers left out', () {
    final s = ChapterSummary.ofNumbers([1, 2, -1, 11.5]);
    expect(s.count, 4);
    expect(s.latest, 11.5);
    expect(ChapterSummary.ofNumbers([-1, -1]).latest, isNull);
  });

  test('numbers are read from the names when the source gave none', () {
    final s = ChapterSummary.ofSource([
      const SourceChapter(url: '/1', name: 'Chapter 1'),
      const SourceChapter(url: '/2', name: 'Chapter 7'),
      const SourceChapter(url: '/3', name: 'Chapter 3', chapterNumber: 3),
    ], 'Title');
    expect(s.count, 3);
    expect(s.latest, 7);
  });

  test('ahead means a newer chapter, or the same newest chapter but more of them', () {
    const current = ChapterSummary(count: 10, latest: 10);
    expect(const ChapterSummary(count: 5, latest: 11).isAheadOf(current), isTrue);
    expect(const ChapterSummary(count: 50, latest: 9).isAheadOf(current), isFalse);
    expect(const ChapterSummary(count: 11, latest: 10).isAheadOf(current), isTrue);
    expect(const ChapterSummary(count: 10, latest: 10).isAheadOf(current), isFalse);
    expect(const ChapterSummary(count: 11).isAheadOf(current), isTrue);
  });

  test('the text names the count and the newest chapter', () {
    final l10n = currentL10n();
    expect(const ChapterSummary(count: 1, latest: 1).text(l10n), '1 chapter · latest 1');
    expect(const ChapterSummary(count: 12, latest: 11.5).text(l10n), '12 chapters · latest 11.5');
    expect(const ChapterSummary(count: 3).text(l10n), '3 chapters');
  });
}
