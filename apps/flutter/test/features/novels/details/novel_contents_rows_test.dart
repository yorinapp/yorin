import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/novel_records.dart';
import 'package:yorin/features/novels/details/novel_contents_rows.dart';

NovelChapterRecord chapter(int id, {bool read = false, double progress = 0, int lastRead = 0, double number = -1, double volume = -1}) =>
    NovelChapterRecord(id: id, novelId: 1, url: '/c$id', name: 'Chapter $id', read: read, progress: progress, lastRead: lastRead, number: number, volume: volume);

void main() {
  group('NovelContinue', () {
    test('first unread when nothing was read', () {
      expect(NovelContinue.chapter([chapter(1, read: true), chapter(2), chapter(3)])?.id, 2);
      expect(NovelContinue.hasStarted([chapter(1), chapter(2)]), isFalse);
    });

    test('the chapter in progress, else the one after the last read', () {
      expect(NovelContinue.chapter([chapter(1, read: true, lastRead: 5), chapter(2, progress: .4, lastRead: 9)])?.id, 2);
      expect(NovelContinue.chapter([chapter(1, read: true, lastRead: 5), chapter(2)])?.id, 2);
      expect(NovelContinue.chapter([chapter(1, read: true, lastRead: 5)])?.id, 1);
    });

    test('the first chapter when everything is unread, empty list gives null', () {
      expect(NovelContinue.chapter([chapter(1), chapter(2)])?.id, 1);
      expect(NovelContinue.chapter(const []), isNull);
    });
  });

  group('NovelPageMath', () {
    test('progress counts read chapters and partial ones', () {
      final list = [chapter(1, read: true), chapter(2, progress: .5), chapter(3), chapter(4)];
      expect(NovelPageMath.progress(list), closeTo(.375, 1e-9));
      expect(NovelPageMath.progress(const []), 0);
    });

    test('progress weights by words when every chapter is counted', () {
      final list = [chapter(1, read: true), chapter(2)];
      expect(NovelPageMath.progress(list, totalWords: 100, words: {1: 75, 2: 25}), closeTo(.75, 1e-9));
    });

    test('milliseconds reads ISO dates', () {
      expect(NovelPageMath.milliseconds(null), 0);
      expect(NovelPageMath.milliseconds('nope'), 0);
      expect(NovelPageMath.milliseconds('2024-03-05'), DateTime.parse('2024-03-05').millisecondsSinceEpoch);
    });
  });

  group('NovelContentsRows.web', () {
    final chapters = [chapter(1, number: 1), chapter(2, number: 2, read: true), chapter(3, number: 3)];

    test('a flat list without volumes', () {
      final rows = NovelContentsRows.web(chapters, folded: {}, query: '', newestFirst: false, filter: NovelChapterFilter.all);
      expect(rows.map((r) => r.chapterId), [1, 2, 3]);
      expect(rows[0].number, '1');
    });

    test('newest first, unread filter and search', () {
      expect(NovelContentsRows.web(chapters, folded: {}, query: '', newestFirst: true, filter: NovelChapterFilter.all).map((r) => r.chapterId), [3, 2, 1]);
      expect(NovelContentsRows.web(chapters, folded: {}, query: '', newestFirst: false, filter: NovelChapterFilter.unread).map((r) => r.chapterId), [1, 3]);
      expect(NovelContentsRows.web(chapters, folded: {}, query: 'chapter 3', newestFirst: false, filter: NovelChapterFilter.all).map((r) => r.chapterId), [3]);
    });

    test('volumes become foldable headings', () {
      final list = [chapter(1, volume: 1), chapter(2, volume: 1), chapter(3, volume: 2)];
      final rows = NovelContentsRows.web(list, folded: {1}, query: '', newestFirst: false, filter: NovelChapterFilter.all);
      expect(rows.where((r) => r.foldable).length, 2);
      expect(rows.where((r) => r.chapterId != null).map((r) => r.chapterId), [3]);
      expect(NovelContentsRows.volumeKey(rows.first), 1);
    });
  });
}
