import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/tv/tv.dart';
import 'package:yorin/features/tv/tv_models.dart';
import 'package:yorin/features/tv/tv_panels.dart';
import 'package:yorin/features/tv/tv_widgets.dart';

Future<void> pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    CupertinoApp(
      home: TvShortcuts(
        child: TvAccent(color: const Color(0xFFFFC27A), child: TvPageFrame(child: child)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

bool hasFocus(WidgetTester tester, Finder finder) => Focus.of(tester.element(finder)).hasPrimaryFocus;

void focusFirst(WidgetTester tester, Finder inside) => FocusScope.of(tester.element(inside)).nextFocus();

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the hero steps through its titles with Right and Left, and Left on the first leaves', (tester) async {
    final active = <String>[];
    var played = 0;
    await pump(
      tester,
      TvHero(
        interval: const Duration(hours: 1),
        onActive: (item) => active.add(item.key),
        items: [
          TvItem(key: 'a', title: 'First', eyebrow: 'Featured', onPlay: () => played++, onSelect: () {}),
          const TvItem(key: 'b', title: 'Second'),
        ],
      ),
    );
    expect(find.text('First'), findsOneWidget);
    expect(find.text('FEATURED'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);
    expect(active, ['a']);

    focusFirst(tester, find.text('Play'));
    await tester.pumpAndSettle();
    expect(hasFocus(tester, find.text('Play')), isTrue);

    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(hasFocus(tester, find.text('Details')), isTrue);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(hasFocus(tester, find.text('Play')), isTrue);
    await press(tester, LogicalKeyboardKey.select);
    expect(played, 1);

    // Past the last button: the next title, which has no Play.
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('Second'), findsOneWidget);
    expect(find.text('Play'), findsNothing);
    expect(active.last, 'b');
    expect(hasFocus(tester, find.text('Details')), isTrue);

    // Left goes back to the first title.
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('First'), findsOneWidget);
    expect(active.last, 'a');
  });

  testWidgets('the hero moves on by itself while the remote is elsewhere', (tester) async {
    final active = <String>[];
    await pump(
      tester,
      TvHero(
        interval: const Duration(seconds: 5),
        onActive: (item) => active.add(item.key),
        items: const [TvItem(key: 'a', title: 'First'), TvItem(key: 'b', title: 'Second')],
      ),
    );
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Second'), findsOneWidget);
    expect(active, ['a', 'b']);
  });

  testWidgets('a row moves one card at a time and reports the focused title', (tester) async {
    final focused = <String>[];
    await pump(
      tester,
      TvTitledRow(
        onFocus: (item) => focused.add(item.key),
        row: TvRowData(
          key: 'r',
          title: 'Trending',
          subtitle: 'now',
          items: [for (final k in ['a', 'b', 'c']) TvItem(key: k, title: 'Card $k')],
        ),
      ),
    );
    expect(find.text('Trending'), findsOneWidget);
    expect(find.text('Card a'), findsWidgets);
    focusFirst(tester, find.text('Trending'));
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focused, ['a', 'b', 'c', 'b']);
  });

  testWidgets('a loading row shows placeholders, not cards', (tester) async {
    await pump(tester, const TvTitledRow(row: TvRowData(key: 'r', title: 'Loading', items: [], loading: true)));
    expect(find.byType(TvPlaceholderCard), findsWidgets);
    expect(find.byType(TvCard), findsNothing);
  });

  testWidgets('OK selects on release; held OK opens the menu instead', (tester) async {
    var selected = 0;
    var held = 0;
    await pump(
      tester,
      Center(
        child: TvCard(
          width: 300,
          item: TvItem(key: 'a', title: 'Held', onSelect: () => selected++, onLongSelect: () => held++),
        ),
      ),
    );
    // A card without art shows its title on the placeholder and under it: two matches.
    focusFirst(tester, find.text('Held').first);
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 100));
    expect(selected, 0);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect((selected, held), (1, 0));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.pump(TvHoldToMenu.holdAfter + const Duration(milliseconds: 50));
    expect(held, 1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect((selected, held), (1, 1));
  });

  testWidgets('a card without a menu selects on press', (tester) async {
    var selected = 0;
    await pump(
      tester,
      Center(child: TvCard(width: 300, item: TvItem(key: 'a', title: 'Plain', onSelect: () => selected++))),
    );
    focusFirst(tester, find.text('Plain').first);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(selected, 1);
  });

  testWidgets('a started title shows its progress along the card', (tester) async {
    await pump(
      tester,
      Center(child: TvCard(width: 520, wide: true, item: const TvItem(key: 'a', title: 'Show', progress: 0.4, meta: 'S1 E2'))),
    );
    expect(find.byType(TvProgressBar), findsOneWidget);
    expect(find.text('S1 E2'), findsOneWidget);
  });

  testWidgets('the choice panel focuses the first choice and returns the picked one', (tester) async {
    String? picked;
    await pump(
      tester,
      TvChoicePanel<String>(
        title: 'Some show',
        choices: const [('open', 'Open page'), ('remove', 'Remove from Continue watching')],
        onChoose: (value) => picked = value,
      ),
    );
    expect(hasFocus(tester, find.text('Open page')), isTrue);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(hasFocus(tester, find.text('Remove from Continue watching')), isTrue);
    await press(tester, LogicalKeyboardKey.select);
    expect(picked, 'remove');
  });

  testWidgets('a browse page with nothing shows its empty state', (tester) async {
    await pump(tester, const TvBrowse(rows: [], empty: TvEmpty(message: 'Nothing here yet.')));
    expect(find.text('Nothing here yet.'), findsOneWidget);
  });

  testWidgets('a browse page stacks the header, the hero and the rows', (tester) async {
    await pump(
      tester,
      TvBrowse(
        header: const Text('Header'),
        hero: const [TvItem(key: 'h', title: 'Hero title')],
        rows: [
          TvRowData(key: 'x', title: 'Row X', items: const [TvItem(key: 'x1', title: 'X one')]),
          const TvRowData(key: 'e', title: 'Empty row', items: []),
        ],
      ),
    );
    expect(find.text('Header'), findsOneWidget);
    expect(find.text('Hero title'), findsOneWidget);
    expect(find.text('Row X'), findsOneWidget);
    expect(find.text('Empty row'), findsNothing);
  });
}
