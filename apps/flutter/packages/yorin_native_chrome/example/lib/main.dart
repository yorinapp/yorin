import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:yorin_native_chrome/yorin_native_chrome.dart';

/// Glass check: a long grid of coloured tiles under the tab bar.
///
/// `--dart-define=BAR=flutter` shows Flutter's own CupertinoTabBar on iOS too, for the side-by-side comparison.
/// `--dart-define=OFFSET=600` starts the grid scrolled down so tiles sit under the bar for screenshots.
const _forceFlutterBar = String.fromEnvironment('BAR') == 'flutter';
const _startOffset = int.fromEnvironment('OFFSET');

/// `--dart-define=DEMO=true` drives the bar from Dart for screenshots: Browse at 2 s, hidden at 4 s, shown at 7 s.
const _demo = bool.fromEnvironment('DEMO');

void main() => runApp(const ExampleApp());

const _tabs = [
  NativeTabBarItem(title: 'Library', symbol: 'books.vertical.fill'),
  NativeTabBarItem(title: 'Recents', symbol: 'clock.fill'),
  NativeTabBarItem(title: 'Browse', symbol: 'safari.fill'),
  NativeTabBarItem(title: 'Search', symbol: 'magnifyingglass'),
  NativeTabBarItem(title: 'Settings', symbol: 'gearshape.fill'),
];

const _fallbackIcons = [
  CupertinoIcons.book_fill,
  CupertinoIcons.clock_fill,
  CupertinoIcons.compass_fill,
  CupertinoIcons.search,
  CupertinoIcons.gear_alt_fill,
];

/// Yorin's default primary (iOS system blue stands in for the theme palette here).
const _tint = CupertinoColors.systemBlue;

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => const CupertinoApp(debugShowCheckedModeBanner: false, home: Home());
}

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _index = 0;
  bool _hidden = false;
  int _taps = 0;

  @override
  void initState() {
    super.initState();
    if (_demo) {
      Future.delayed(const Duration(seconds: 2), () => setState(() => _index = 2));
      Future.delayed(const Duration(seconds: 4), () => setState(() => _hidden = true));
      Future.delayed(const Duration(seconds: 7), () => setState(() => _hidden = false));
    }
  }

  @override
  Widget build(BuildContext context) {
    final brightness = MediaQuery.platformBrightnessOf(context);
    final page = _TilesPage(
      title: _tabs[_index].title,
      taps: _taps,
      hidden: _hidden,
      onToggleHidden: () => setState(() => _hidden = !_hidden),
    );
    final fallback = CupertinoTabBar(
      currentIndex: _index,
      activeColor: _tint,
      onTap: _onSelect,
      items: [
        for (var i = 0; i < _tabs.length; i++)
          BottomNavigationBarItem(icon: Icon(_fallbackIcons[i]), label: _tabs[i].title),
      ],
    );
    if (_forceFlutterBar) {
      // What the app would look like with Flutter's bar: content under a translucent CupertinoTabBar.
      return CupertinoTabScaffold(
        tabBar: fallback,
        tabBuilder: (context, _) => page,
      );
    }
    return NativeTabBarScaffold(
      items: _tabs,
      selectedIndex: _index,
      tint: _tint,
      brightness: brightness,
      hidden: _hidden,
      onSelect: _onSelect,
      fallbackBar: fallback,
      child: page,
    );
  }

  void _onSelect(int index) => setState(() {
    _taps++;
    _index = index;
  });
}

class _TilesPage extends StatelessWidget {
  const _TilesPage({required this.title, required this.taps, required this.hidden, required this.onToggleHidden});

  final String title;
  final int taps;
  final bool hidden;
  final VoidCallback onToggleHidden;

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      child: CustomScrollView(
        controller: ScrollController(initialScrollOffset: _startOffset.toDouble()),
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: Text(title),
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: onToggleHidden,
              child: Text(hidden ? 'Show bar' : 'Hide bar'),
            ),
          ),
          SliverToBoxAdapter(
            child: ValueListenableBuilder<double>(
              valueListenable: NativeTabBar.bottomInset,
              builder: (context, inset, _) => Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  'native=${NativeTabBar.isSupported && !_forceFlutterBar}  inset=${inset.toStringAsFixed(1)}  taps=$taps',
                  style: const TextStyle(fontSize: 13, color: CupertinoColors.systemGrey),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid.builder(
              itemCount: 120,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 2 / 3,
              ),
              itemBuilder: (context, i) => _Tile(i),
            ),
          ),
          // Room for the bar at the end, so the last row can scroll clear of it.
          SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 16)),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.i);
  final int i;

  @override
  Widget build(BuildContext context) {
    final hue = (i * 37) % 360;
    final top = HSVColor.fromAHSV(1, hue.toDouble(), 0.75, 0.95).toColor();
    final bottom = HSVColor.fromAHSV(1, (hue + 40) % 360.0, 0.9, 0.55).toColor();
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [top, bottom]),
      ),
      child: Align(
        alignment: Alignment.bottomLeft,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            'Title ${i + 1}',
            style: const TextStyle(color: CupertinoColors.white, fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ),
      ),
    );
  }
}
