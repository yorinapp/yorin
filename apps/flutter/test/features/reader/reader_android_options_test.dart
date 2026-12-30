import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/reader/reader_android_options.dart';
import 'package:yorin/features/reader/reader_android_overlays.dart';
import 'package:yorin/features/reader/reading_mode.dart';
import 'package:yorin/features/reader/spreads.dart';

SourceChapter chapter(double n) => SourceChapter(url: '/c$n', name: 'Ch $n', chapterNumber: n);

void main() {
  filenameTests();
  test('skip read and duplicate chapters', () {
    const options = ReaderAndroidOptions(skipRead: true, skipDuplicate: true);
    final from = chapter(5);
    expect(options.skips(read: true, chapter: chapter(6), from: from), isTrue);
    expect(options.skips(read: false, chapter: chapter(5), from: from), isTrue);
    expect(options.skips(read: false, chapter: chapter(6), from: from), isFalse);
    expect(const ReaderAndroidOptions().skips(read: true, chapter: chapter(5), from: from), isFalse);
  });

  test('navigator modes round trip through Android enum names', () {
    expect(const ReaderAndroidOptions().navigatorChoice, NavigatorModes.off);
    final all = ReaderAndroidOptions(navigatorModes: ReaderAndroidOptions.namesFor(NavigatorModes.all));
    expect(all.navigatorChoice, NavigatorModes.all);
    expect(all.navigatorShows(ReadingMode.webtoon), isTrue);
    final paged = ReaderAndroidOptions(navigatorModes: ReaderAndroidOptions.namesFor(NavigatorModes.paged));
    expect(paged.navigatorShows(ReadingMode.webtoon), isFalse);
    expect(paged.navigatorShows(ReadingMode.rightToLeft), isTrue);
  });

  test('flash fires every Nth page turn', () {
    const options = ReaderAndroidOptions(flash: true, flashInterval: 3);
    expect([for (var t = 1; t <= 6; t++) options.flashOn(t)], [false, false, true, false, false, true]);
  });

  test('wide pages split into two spreads, others stay', () {
    final spreads = SpreadLayout.splitWide(SpreadLayout.single(3), (p) => p == 1);
    expect(spreads.map((s) => (s.first, s.half)).toList(), [(0, 0), (1, 1), (1, 2), (2, 0)]);
    expect(SpreadLayout.indexOf(1, spreads), 1);
    expect(spreads[1] == spreads[2], isFalse);
  });

  testWidgets('the vertical navigator reports the page picked', (tester) async {
    int? picked;
    await tester.pumpWidget(CupertinoApp(
      home: SizedBox(
        height: 400,
        child: ReaderVerticalNavigator(
          page: 0,
          count: 10,
          options: const ReaderAndroidOptions(navigatorHeight: 100),
          onPage: (p) => picked = p,
        ),
      ),
    ));
    tester.widget<CupertinoSlider>(find.byType(CupertinoSlider)).onChanged!(4);
    expect(picked, isNotNull);
  });

  testWidgets('the flash shows a sheet for its duration, then clears', (tester) async {
    Widget app(int page) => CupertinoApp(
        home: ReaderFlash(page: page, options: const ReaderAndroidOptions(flash: true, flashDuration: 200)));
    await tester.pumpWidget(app(0));
    final sheet = find.byWidgetPredicate((w) => w is ColoredBox && w.color == const Color(0xFF000000));
    expect(sheet, findsNothing);
    await tester.pumpWidget(app(1));
    expect(sheet, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
    expect(sheet, findsNothing);
  });
}

void filenameTests() {
  test('Android file names: reserved characters, hex for non-ASCII', () {
    expect(ReaderAndroidOptions.validFilename('A/B: C?'), 'A_B_ C_');
    expect(ReaderAndroidOptions.validFilename('  ..  '), '(invalid)');
    expect(ReaderAndroidOptions.validFilename('né', disallowNonAscii: true), 'nc3a9');
    expect(ReaderAndroidOptions.validFilename('x' * 300).length, 240);
  });
}
