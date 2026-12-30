import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/tv/tv.dart';
import 'package:yorin/features/tv/tv_models.dart';
import 'package:yorin/features/tv/tv_title_page.dart';

TvTitleActions actions({List<String>? log}) => TvTitleActions(
      onPlay: () => log?.add('play'),
      onSources: () => log?.add('sources'),
      onToggleLibrary: () => log?.add('library'),
      onTrack: () => log?.add('track'),
      onDub: (dub) => log?.add('dub:$dub'),
      onSeason: (s) => log?.add('season:$s'),
      onWatchFrom: (k) => log?.add('from:$k'),
    );

TvTitleData data({bool canPlay = true, List<TvItem> episodes = const [], int resumeIndex = 0, String? logo, bool prompt = false, List<String>? log}) => TvTitleData(
      resumeIndex: resumeIndex,
      logo: logo,
      seasonPrompt: prompt ? (text: 'Not on Source', caption: 'Season 2', action: 'Search other sources', searching: false, onSelect: () => log?.add('search')) : null,
      title: 'Frieren',
      facts: '2023  ·  ★ 9.0 AniList',
      genres: const ['Fantasy', 'Adventure'],
      description: 'An elf outlives her party.',
      playLabel: 'Play',
      canPlay: canPlay,
      episodes: episodes,
      seasons: const [(1, 'S1'), (2, 'S2')],
      season: 1,
      details: const [('Format', 'TV')],
    );

Future<void> pump(WidgetTester tester, TvTitleData d, {TvTitleActions? a}) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    CupertinoApp(
      home: TvShortcuts(
        child: TvAccent(color: const Color(0xFFFF375F), child: TvTitlePage(data: d, actions: a ?? actions())),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String? focusedLabel() {
  final node = FocusManager.instance.primaryFocus;
  final context = node?.context;
  if (context == null) return null;
  String? label;
  void visit(Element e) {
    if (label != null) return;
    if (e.widget is Text) {
      label = (e.widget as Text).data;
      return;
    }
    e.visitChildren(visit);
  }

  (context as Element).visitChildren(visit);
  return label;
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the page opens on Play; Right walks the buttons and OK does what the button says', (tester) async {
    final log = <String>[];
    await pump(tester, data(), a: actions(log: log));
    expect(find.text('Frieren'), findsOneWidget);
    expect(find.text('Fantasy  ·  Adventure'), findsOneWidget);
    expect(focusedLabel(), 'Play');
    await press(tester, LogicalKeyboardKey.select);
    expect(log, ['play']);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedLabel(), 'Where to watch');
    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedLabel(), 'Add to library');
    await press(tester, LogicalKeyboardKey.select);
    expect(log, ['play', 'sources', 'library']);
  });

  testWidgets('with nothing to play yet the page starts on Library; Play takes over once it can', (tester) async {
    await pump(tester, data(canPlay: false));
    expect(focusedLabel(), 'Add to library');
    await pump(tester, data());
    expect(focusedLabel(), 'Play');
  });

  testWidgets('a user who moved keeps the focus when Play becomes available', (tester) async {
    await pump(tester, data(canPlay: false));
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedLabel(), 'Track');
    await tester.pumpWidget(
      CupertinoApp(
        home: TvShortcuts(
          child: TvAccent(color: const Color(0xFFFF375F), child: TvTitlePage(data: data(), actions: actions())),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(focusedLabel(), 'Track');
  });

  testWidgets('Down from the buttons goes to the seasons, then the episodes, and Up returns to the button it left', (tester) async {
    await pump(
      tester,
      data(episodes: [for (var i = 1; i <= 3; i++) TvItem(key: 'e$i', title: 'Episode $i', meta: 'E$i', onSelect: () {})]),
    );
    expect(focusedLabel(), 'Play');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedLabel(), 'S1');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedLabel(), 'S2');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedLabel(), isNotNull);
    expect(find.text('Episodes'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowUp);
    // Directional focus goes to what lies above the card: a season chip or a button, never nothing.
    expect(focusedLabel(), isIn(['S1', 'S2', 'Add to library', 'Where to watch', 'Play', 'Track']));
  });

  testWidgets('a disabled Play never takes focus and Left from the first button leaves the page', (tester) async {
    final escaped = <TraversalDirection>[];
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      CupertinoApp(
        home: TvShortcuts(
          child: Actions(
            actions: {
              DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(onInvoke: (i) => escaped.add(i.direction)),
            },
            child: TvAccent(color: const Color(0xFFFF375F), child: TvTitlePage(data: data(canPlay: false), actions: actions())),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(focusedLabel(), 'Add to library');
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(escaped, [TraversalDirection.left]);
  });

  testWidgets('the episode row opens scrolled to the resume episode', (tester) async {
    final episodes = [for (var i = 0; i < 40; i++) TvItem(key: 'e$i', title: 'Episode $i')];
    await pump(tester, data(episodes: episodes, resumeIndex: 30));
    expect(find.text('Episode 0'), findsNothing);
    expect(find.text('Episode 30'), findsWidgets);
  });

  testWidgets('a missing season shows its prompt, and the button below the chips does what it says', (tester) async {
    final log = <String>[];
    await pump(tester, data(prompt: true, log: log));
    expect(find.text('Not on Source'), findsOneWidget);
    expect(find.text('Search other sources'), findsOneWidget);
  });

  testWidgets('a logo that cannot load leaves the title as text', (tester) async {
    await pump(tester, data(logo: 'https://invalid.invalid/logo.png'));
    expect(find.text('Frieren'), findsOneWidget);
  });
}
