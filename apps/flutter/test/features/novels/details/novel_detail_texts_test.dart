import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/novel_records.dart';
import 'package:yorin/domain/novels/novel_details.dart';
import 'package:yorin/domain/novels/novel_page_state.dart';
import 'package:yorin/features/novels/details/novel_detail_screen.dart';

NovelChapterRecord chapter(int id, {double number = -1, String name = 'Prologue', bool read = false, double progress = 0}) =>
    NovelChapterRecord(id: id, novelId: 1, url: 'c$id', name: name, number: number, read: read, progress: progress);

void main() {
  group('primary title (iOS primaryTitle)', () {
    test('a web novel continues at its chapter number', () {
      expect(
        NovelDetailTexts.primaryTitle(primary: NovelPrimary.readChapters, next: chapter(5, number: 5), finished: false, started: true),
        'Continue · Chapter 5',
      );
    });
    test('a chapter without a number continues by name; a book always by name', () {
      expect(
        NovelDetailTexts.primaryTitle(primary: NovelPrimary.readChapters, next: chapter(1), finished: false, started: true),
        'Continue · Prologue',
      );
      expect(
        NovelDetailTexts.primaryTitle(primary: NovelPrimary.openEpub, next: chapter(1, number: 3, name: 'Part Two'), finished: false, started: true),
        'Continue · Part Two',
      );
    });
    test('start, read again, and the non-reading states', () {
      final next = chapter(1, number: 1);
      expect(NovelDetailTexts.primaryTitle(primary: NovelPrimary.readChapters, next: next, finished: false, started: false), 'Start reading');
      expect(NovelDetailTexts.primaryTitle(primary: NovelPrimary.readChapters, next: next, finished: true, started: true), 'Read again');
      // A PDF never reads "Read again".
      expect(NovelDetailTexts.primaryTitle(primary: NovelPrimary.openPdf, next: next, finished: true, started: true), 'Continue · Prologue');
      expect(NovelDetailTexts.primaryTitle(primary: NovelPrimary.bookFiles, next: null, finished: false, started: false), 'Download & read');
      expect(NovelDetailTexts.primaryTitle(primary: NovelPrimary.importAgain, next: null, finished: false, started: false), 'File missing');
      expect(NovelDetailTexts.primaryTitle(primary: NovelPrimary.readChapters, next: null, finished: false, started: false), 'No chapters');
    });
  });

  // iOS inserts it after the status (one part), so it ends the line.
  test('progress line adds the chapter position', () {
    final chapters = [chapter(1, read: true), chapter(2, progress: 0.5), chapter(3)];
    final line = NovelDetailTexts.progressLine(progress: 0.5, minutesLeft: 30, chapters: chapters, current: chapters[1]);
    expect(line, startsWith('50%'));
    expect(line, endsWith(' · chapter 2 of 3'));
  });

  test('meta line: rating with count, year, chapters, format and pace', () {
    final details = NovelCatalogDetails(catalog: DetailsCatalog.openLibrary, id: 'x', title: 'T')
      ..rating = 4.25
      ..ratingCount = 12345
      ..year = 2011;
    expect(
      NovelDetailTexts.metaLine(details: details, isBook: false, chapterList: true, chapterCount: 14, minutesPerChapter: 9.2),
      '★ 4.3 (12,345) · 2011 · 14 chapters · ~9 min/ch',
    );
    final book = NovelCatalogDetails(catalog: DetailsCatalog.openLibrary, id: 'x', title: 'T')..pages = 320;
    expect(
      NovelDetailTexts.metaLine(details: book, isBook: true, chapterList: false, chapterCount: 20, badge: 'EPUB', totalMinutes: 400, minutesPerChapter: 9),
      '320 pages · EPUB · about 6 h 40 min',
    );
  });

  test('contents summary', () {
    expect(NovelDetailTexts.contentsSummary(contents: NovelContentsKind.chapters, chapterCount: 1, outlineCount: 0), '1 chapter');
    expect(NovelDetailTexts.contentsSummary(contents: NovelContentsKind.toc, chapterCount: 12, outlineCount: 0, totalMinutes: 70), '12 chapters · 1 h 10 min');
    expect(NovelDetailTexts.contentsSummary(contents: NovelContentsKind.outline, chapterCount: 1, outlineCount: 4), '4 sections');
  });

  test('tracker score keeps at most one decimal', () {
    expect(NovelDetailTexts.score(8), '8');
    expect(NovelDetailTexts.score(8.46), '8.5');
  });
}
