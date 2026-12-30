import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/scanlator_filter.dart';
import 'package:yorin/features/details/chapter_flags.dart';

ChapterRecord chapter(
  int id, {
  bool read = false,
  bool bookmark = false,
  int lastPageRead = 0,
  int pagesLeft = 0,
  double number = -1,
  int upload = 0,
  String? scanlator,
}) =>
    ChapterRecord(
      id: id,
      mangaId: 1,
      url: '/c/$id',
      name: 'Chapter $id',
      read: read,
      bookmark: bookmark,
      lastPageRead: lastPageRead,
      pagesLeft: pagesLeft,
      chapterNumber: number == -1 ? id.toDouble() : number,
      sourceOrder: id,
      dateUpload: upload,
      scanlator: scanlator,
    );

void main() {
  final chapters = [
    chapter(0, upload: 30),
    chapter(1, read: true, upload: 20),
    chapter(2, bookmark: true, upload: 10),
    chapter(3, read: true, bookmark: true, upload: 40),
  ];

  List<int?> ids(List<ChapterRecord> list) => [for (final c in list) c.id];

  test('the list is newest first by source order and flips for ascending', () {
    expect(ids(ChapterList.displayed(chapters, const ChapterFlags(0))), [0, 1, 2, 3]);
    expect(ids(ChapterList.displayed(chapters, const ChapterFlags(0).withSortDescending(false))), [3, 2, 1, 0]);
  });

  test('sort by number and by upload date', () {
    expect(ids(ChapterList.displayed(chapters, const ChapterFlags(0).withSorting(ChapterSorting.number))), [3, 2, 1, 0]);
    expect(ids(ChapterList.displayed(chapters, const ChapterFlags(0).withSorting(ChapterSorting.uploadDate))), [3, 0, 1, 2]);
  });

  test('unread and bookmark filters', () {
    final unread = const ChapterFlags(0).withUnreadFilter(TriFilter.only);
    expect(ids(ChapterList.displayed(chapters, unread)), [0, 2]);
    final read = const ChapterFlags(0).withUnreadFilter(TriFilter.exclude);
    expect(ids(ChapterList.displayed(chapters, read)), [1, 3]);
    final bookmarked = const ChapterFlags(0).withBookmarkedFilter(TriFilter.only);
    expect(ids(ChapterList.displayed(chapters, bookmarked)), [2, 3]);
    final both = unread.withBookmarkedFilter(TriFilter.only);
    expect(ids(ChapterList.displayed(chapters, both)), [2]);
  });

  test('a restored downloaded filter hides nothing (iOS filters by unread and bookmarked only)', () {
    final flags = const ChapterFlags(0).withDownloadedFilter(TriFilter.only);
    expect(ids(ChapterList.displayed(chapters, flags)), [0, 1, 2, 3]);
    expect(ids(ChapterList.displayed(chapters, const ChapterFlags(0).withDownloadedFilter(TriFilter.exclude))), [0, 1, 2, 3]);
  });

  test('Start reading opens the oldest unread chapter', () {
    expect(ChapterList.nextToRead(chapters)?.id, 2);
    expect(ChapterList.nextToRead([chapter(0, read: true)]), isNull);
    expect(ChapterList.nextToRead(const []), isNull);
  });

  test('a series counts as started once something was read or opened', () {
    expect(ChapterList.hasStarted([chapter(0), chapter(1)]), isFalse);
    expect(ChapterList.hasStarted([chapter(0, lastPageRead: 2)]), isTrue);
    expect(ChapterList.hasStarted([chapter(0, read: true)]), isTrue);
  });

  test('row titles follow the display flag, and progress reads as pages left', () {
    expect(ChapterList.title(chapter(0, number: 12.5), const ChapterFlags(0).withDisplayNumber(true)), 'Chapter 12.5');
    expect(ChapterList.title(chapter(0, number: 12), const ChapterFlags(0).withDisplayNumber(true)), 'Chapter 12');
    expect(ChapterList.title(chapter(0, number: 12), const ChapterFlags(0)), 'Chapter 0');
    expect(ChapterList.progress(chapter(0, lastPageRead: 3, pagesLeft: 1)), '1 page left');
    expect(ChapterList.progress(chapter(0, lastPageRead: 3, pagesLeft: 7)), '7 pages left');
    expect(ChapterList.progress(chapter(0, lastPageRead: 3)), 'Page 4');
    expect(ChapterList.progress(chapter(0, read: true, lastPageRead: 3)), isNull);
    expect(ChapterList.progress(chapter(0)), isNull);
  });

  test('hidden scanlators leave the list but never the chapter being read', () {
    final list = [chapter(0, scanlator: 'A'), chapter(1, scanlator: 'B'), chapter(2)];
    final excluded = ScanlatorFilter.decode(ScanlatorFilter.encode({'B'}));
    expect(excluded, {'B'});
    expect(ids(ScanlatorFilter.visible(list, excluded)), [0, 2]);
  });
}
