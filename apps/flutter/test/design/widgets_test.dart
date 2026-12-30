import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/chips.dart';
import 'package:yorin/design/widgets/cover_image.dart';
import 'package:yorin/design/widgets/grouped_section.dart';
import 'package:yorin/design/widgets/manga_grid_cell.dart';
import 'package:yorin/design/widgets/palette_extras.dart';
import 'package:yorin/design/widgets/primary_button.dart';
import 'package:yorin/design/widgets/source_image.dart';
import 'package:yorin/design/widgets/states.dart';
import 'package:yorin/sources/demo/demo_images.dart';

Widget _themed(Widget child) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return YorinTheme(
    palette: palette,
    dark: false,
    child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: CupertinoPageScaffold(child: child)),
  );
}

void main() {
  test('readable accent falls back to the text colour on low contrast (Lime, Yin)', () {
    final tachiyomi = AppTheme.tachiyomi.palette(dark: false);
    expect(tachiyomi.readableAccent(tachiyomi.background), tachiyomi.primary);
    final yin = AppTheme.yinAndYang.palette(dark: true);
    expect(yin.readableAccent(const Color(0xFFFFFFFF)), yin.onSurface);
    expect(contrastRatio(const Color(0xFF000000), const Color(0xFFFFFFFF)), closeTo(21, 0.01));
    expect(tachiyomi.card(dark: false), isNot(tachiyomi.background));
  });

  test('the cover grid fits as many columns as covers of the minimum width allow', () {
    const grid = CoverGridDelegate();
    expect(grid.columnsFor(375 - 20), 3);
    expect(grid.columnsFor(100), 1);
    expect(grid.columnsFor(1000), 8);
  });

  test('data: images are decoded once per URL and wrapped for display width', () {
    final url = bmpDataUri(encodeBmp(2, 2, (x, y) => 0));
    final a = sourceImageProvider(url);
    expect(identical(a, sourceImageProvider(url)), isTrue);
    expect(sourceImageProvider(url, cacheWidth: 100), isA<ResizeImage>());
    expect(sourceImageProvider('https://example.test/c.jpg', cacheWidth: 0), isNot(isA<ResizeImage>()));
  });

  testWidgets('grouped sections uppercase their header and separate rows', (tester) async {
    await tester.pumpWidget(_themed(const GroupedSection(header: 'English', children: [Text('A'), Text('B')])));
    expect(find.text('ENGLISH'), findsOneWidget);
    expect(find.text('A'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
  });

  testWidgets('pressable rows call back on tap', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_themed(PressableRow(onTap: () => taps++, child: const Text('Row'))));
    await tester.tap(find.text('Row'));
    expect(taps, 1);
  });

  testWidgets('the read button says start or continue with the chapter', (tester) async {
    var pressed = false;
    await tester.pumpWidget(_themed(Center(
      child: ReadButton(started: false, chapterTitle: 'Chapter 1', onPressed: () => pressed = true),
    )));
    expect(find.text('Start reading'), findsOneWidget);
    expect(find.text('Chapter 1'), findsOneWidget);
    await tester.tap(find.byType(ReadButton));
    await tester.pumpAndSettle();
    expect(pressed, isTrue);
    await tester.pumpWidget(_themed(Center(
      child: ReadButton(started: true, chapterTitle: 'Chapter 4', progress: 'Page 3', onPressed: () {}),
    )));
    expect(find.text('Continue reading'), findsOneWidget);
    expect(find.text('Chapter 4 · Page 3'), findsOneWidget);
  });

  testWidgets('a grid cell shows its cover and title and taps through', (tester) async {
    var tapped = false;
    await tester.pumpWidget(_themed(Center(
      child: SizedBox(
        width: 120,
        child: MangaGridCell(
          title: 'Moon',
          coverUrl: bmpDataUri(encodeBmp(4, 6, (x, y) => 0x336699)),
          onTap: () => tapped = true,
        ),
      ),
    )));
    expect(find.text('Moon'), findsOneWidget);
    expect(find.byType(CoverImage), findsOneWidget);
    await tester.tap(find.text('Moon'));
    await tester.pumpAndSettle();
    expect(tapped, isTrue);
  });

  testWidgets('a cover without a URL shows the placeholder', (tester) async {
    await tester.pumpWidget(_themed(const Center(child: SizedBox(width: 90, child: CoverImage(url: null)))));
    expect(find.byType(CoverPlaceholder), findsOneWidget);
    expect(tester.getSize(find.byType(CoverImage)).height, closeTo(135, 0.5));
  });

  testWidgets('chips, empty and error states', (tester) async {
    var retried = false;
    await tester.pumpWidget(_themed(Column(children: [
      const ChipRow(labels: ['Action', 'Drama']),
      PillButton(label: 'Latest', onPressed: () {}),
      const EmptyStateView(icon: CupertinoIcons.search, title: 'No results found', message: 'Try another word.'),
      ErrorStateView(message: describeError(Exception('Offline')), onRetry: () => retried = true),
    ])));
    expect(find.text('Action'), findsOneWidget);
    expect(find.text('Latest'), findsOneWidget);
    expect(find.text('No results found'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(retried, isTrue);
  });

  test('grid layout fits the cover and two caption lines', () {
    const grid = CoverGridDelegate();
    final layout = grid.getLayout(const SliverConstraints(
      axisDirection: AxisDirection.down,
      growthDirection: GrowthDirection.forward,
      userScrollDirection: ScrollDirection.idle,
      scrollOffset: 0,
      precedingScrollExtent: 0,
      overlap: 0,
      remainingPaintExtent: 800,
      crossAxisExtent: 360,
      crossAxisDirection: AxisDirection.right,
      viewportMainAxisExtent: 800,
      remainingCacheExtent: 800,
      cacheOrigin: 0,
    )) as SliverGridRegularTileLayout;
    expect(layout.crossAxisCount, 3);
    expect(layout.childMainAxisExtent, closeTo(layout.childCrossAxisExtent * 1.5 + CoverGridDelegate.captionHeight, 0.01));
  });
}
