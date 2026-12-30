/// Parity captures: renders a screen the way the iPhone app is photographed in `design-reference/ios/` and writes
/// PNGs to `design-reference/flutter-ios/<name>-light|dark.png`, for side-by-side comparison. Not a golden test: it
/// asserts nothing about pixels.
///
/// The frame is an iPhone 17 Pro: 402x874 points at 3x, status bar / Dynamic Island inset 62 at the top and the home
/// indicator's 34 at the bottom. Text uses the real SF Pro of this Mac (`/System/Library/Fonts/SFNS.ttf`) under the
/// families Cupertino asks for on iOS, plus CupertinoIcons and the app's bundled fonts, and the target platform is
/// iOS, so the app takes its iPhone paths. A tab root gets the Flutter-drawn glass tab bar (the UIKit bar of the app
/// is a native view that a test cannot render) and its bottom inset, as the shell gives it.
///
/// Copy `library_capture_test.dart`:
///
/// ```dart
/// void main() {
///   setUpAll(loadParityFonts);
///   parityCapture('library-manga', tab: ParityTab.library, overrides: [...demo data...], (context) => const LibraryScreen());
/// }
/// ```
///
/// Run it through the build slot like any test; then open the two PNGs next to `design-reference/ios/<name>-*.png`.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yorin/app/shell.dart' show shellTabs;
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart' show databaseProvider;
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/downloads/download_providers.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/glass_tab_bar.dart';
import 'package:yorin/features/library/library_modes.dart' show modeProvider;
import 'package:yorin/features/novels/details/novel_catalog_service.dart' show novelCacheDirectoryProvider;
import 'package:yorin/sources/js/js_sources_provider.dart' show jsStorageDirectoryProvider;
import 'package:yorin/sources/runtime/runtime_providers.dart' show sourceRuntimeDirectoryProvider;
import 'package:yorin/l10n/l10n.dart';
import 'package:yorin_native_chrome/yorin_native_chrome.dart';

/// iPhone 17 Pro in points.
const parityScreen = Size(402, 874);
const parityPixelRatio = 3.0;
const paritySafeTop = 62.0;
const paritySafeBottom = 34.0;

/// Where captures go: `apps/flutter/design-reference/flutter-ios/`.
final parityOutput = Directory('design-reference/flutter-ios');

/// The tab a tab-root screen sits in; it is drawn selected in the fake tab bar.
enum ParityTab { library, recents, browse, search, settings }

bool _fontsLoaded = false;

/// Loads SF Pro (as `CupertinoSystemText` / `CupertinoSystemDisplay`, what Cupertino's text theme asks for on iOS),
/// CupertinoIcons, Inter and Newsreader. Call from `setUpAll`. SF Pro comes from this Mac's system fonts; on a host
/// without them text falls back to Inter so the capture still runs.
Future<void> loadParityFonts() async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;
  Future<ByteData> file(String path) async => ByteData.sublistView(await File(path).readAsBytes());
  const sf = '/System/Library/Fonts/SFNS.ttf';
  const sfItalic = '/System/Library/Fonts/SFNSItalic.ttf';
  const inter = ['assets/fonts/Inter-Regular.ttf', 'assets/fonts/Inter-Medium.ttf'];
  final hasSf = File(sf).existsSync();
  for (final family in const ['CupertinoSystemText', 'CupertinoSystemDisplay', '.SF Pro Text', '.SF Pro Display', '.SF UI Text']) {
    final loader = FontLoader(family);
    if (hasSf) {
      loader.addFont(file(sf));
      if (File(sfItalic).existsSync()) loader.addFont(file(sfItalic));
    } else {
      for (final path in inter) {
        loader.addFont(file(path));
      }
    }
    await loader.load();
  }
  final rounded = FontLoader('SF Pro Rounded');
  if (File('/System/Library/Fonts/SFNSRounded.ttf').existsSync()) {
    rounded.addFont(file('/System/Library/Fonts/SFNSRounded.ttf'));
    await rounded.load();
  }
  final mono = FontLoader('SF Mono');
  if (File('/System/Library/Fonts/SFNSMono.ttf').existsSync()) {
    mono.addFont(file('/System/Library/Fonts/SFNSMono.ttf'));
    await mono.load();
  }
  final icons = FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(_packageFont('cupertino_icons', 'assets/CupertinoIcons.ttf'));
  await icons.load();
  final interLoader = FontLoader('Inter');
  for (final path in inter) {
    interLoader.addFont(file(path));
  }
  await interLoader.load();
  final newsreader = FontLoader('Newsreader')
    ..addFont(file('assets/novel_reader/fonts/Newsreader.ttf'))
    ..addFont(file('assets/novel_reader/fonts/Newsreader-Italic.ttf'));
  await newsreader.load();
}

/// A font file shipped in a package, found through the test's package config.
Future<ByteData> _packageFont(String package, String path) async {
  final config = File('.dart_tool/package_config.json').readAsStringSync();
  final match = RegExp('"name": "$package",\\s*"rootUri": "([^"]+)"').firstMatch(config);
  if (match == null) throw StateError('$package is not in .dart_tool/package_config.json');
  var root = match.group(1)!;
  if (root.startsWith('file://')) root = Uri.parse(root).toFilePath();
  if (!root.startsWith('/')) root = '${Directory('.dart_tool').absolute.path}/$root';
  return ByteData.sublistView(await File('$root/$path').readAsBytes());
}

/// Overrides every capture gets: an in-memory settings store (nothing touches the disk).
List<Override> parityBaseOverrides() {
  final dir = Directory.systemTemp.createTempSync('yorin_parity');
  return [
    settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
    // Folders the screens ask path_provider for; a temp folder answers at once.
    jsStorageDirectoryProvider.overrideWithValue(AsyncData(dir)),
    sourceRuntimeDirectoryProvider.overrideWithValue(AsyncData(dir)),
    downloadsRootProvider.overrideWithValue(AsyncData(dir)),
    mediaDownloadsRootProvider.overrideWithValue(AsyncData(dir)),
    novelCacheDirectoryProvider.overrideWithValue(AsyncData(dir)),
  ];
}

/// An empty in-memory database, as a fresh install has, for `overridesFor:` (one per capture, closed after it).
List<Override> parityEmptyDatabase(bool dark) {
  final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
  addTearDown(db.close);
  return [databaseProvider.overrideWithValue(db)];
}

/// Wraps [child] like the app does on an iPhone: the theme for [dark], the iPhone frame's insets, and for a [tab]
/// root the glass tab bar with its inset added to the bottom padding.
Widget parityApp({
  required Widget child,
  required bool dark,
  ParityTab? tab,
  bool pushed = false,
  AppTheme theme = AppTheme.tachiyomi,
  List<Override> overrides = const [],
}) {
  final palette = theme.palette(dark: dark);
  Widget home = child;
  if (pushed) {
    // A page pushed on a stack, so it has its back button (and, on a tab, keeps the tab bar, as on iOS).
    home = Navigator(
      onGenerateInitialRoutes: (navigator, _) => [
        CupertinoPageRoute<void>(builder: (_) => const CupertinoPageScaffold(child: SizedBox.expand())),
        CupertinoPageRoute<void>(builder: (_) => child),
      ],
    );
  }
  if (tab != null) {
    final page = home;
    // The Library tab's icon follows the mode, as in the shell.
    home = Consumer(
      builder: (context, ref, _) {
        final mode = ref.watch(modeProvider.select((s) => s.mode));
        final tabs = [for (final t in shellTabs) t.forMode(mode)];
        return NativeTabBarScaffold(
          items: [for (final t in tabs) NativeTabBarItem(title: t.title, symbol: t.symbol)],
          selectedIndex: tab.index,
          onSelect: (_) {},
          fallbackInset: GlassTabBar.insetFor,
          fallbackBar: GlassTabBar(
            currentIndex: tab.index,
            onTap: (_) {},
            items: [for (final t in tabs) GlassTabBarItem(icon: t.icon, activeIcon: t.activeIcon, label: t.title)],
          ),
          child: page,
        );
      },
    );
  }
  return RepaintBoundary(
    key: parityBoundaryKey,
    child: ProviderScope(
    key: UniqueKey(),
    overrides: [...parityBaseOverrides(), ...overrides],
    child: YorinTheme(
      palette: palette,
      dark: dark,
      child: CupertinoApp(
        debugShowCheckedModeBanner: false,
        localizationsDelegates: l10nDelegates,
        supportedLocales: l10nLocales,
        theme: cupertinoTheme(palette, dark: dark, platform: TargetPlatform.iOS),
        home: home,
      ),
    ),
  ),
  );
}

/// The boundary around the whole app that [captureParityPng] photographs.
final parityBoundaryKey = GlobalKey(debugLabel: 'parity');

const _pathProvider = MethodChannel('plugins.flutter.io/path_provider');

/// Sets the test view to the iPhone 17 Pro frame and the light or dark system appearance, and draws the Flutter tab
/// bar and menus. Run the test with `variant: parityVariant` so the platform is iOS.
void setUpParityView(WidgetTester tester, {required bool dark}) {
  tester.view.physicalSize = parityScreen * parityPixelRatio;
  tester.view.devicePixelRatio = parityPixelRatio;
  // The screen too, not only the window: `isPadIdiom` reads the display (the default test display is iPad-sized).
  tester.view.display.size = parityScreen * parityPixelRatio;
  tester.view.display.devicePixelRatio = parityPixelRatio;
  tester.view.padding = FakeViewPadding(top: paritySafeTop * parityPixelRatio, bottom: paritySafeBottom * parityPixelRatio);
  tester.view.viewPadding = FakeViewPadding(top: paritySafeTop * parityPixelRatio, bottom: paritySafeBottom * parityPixelRatio);
  tester.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
  // Folders asked of path_provider outside the providers [parityBaseOverrides] answers (the image cache's): a temp
  // folder, as no plugin runs in a test.
  final temp = Directory.systemTemp.createTempSync('yorin_parity_paths');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_pathProvider, (call) async => temp.path);
  // An empty in-memory store for what reads SharedPreferences directly (the Stremio and cookie stores).
  SharedPreferences.setMockInitialValues({});
  // The UIKit bar and menus cannot render in a test: draw the Flutter ones.
  NativeTabBar.debugForceFallback = true;
  NativeMenu.debugForceFallback = true;
  addTearDown(() {
    tester.view.reset();
    tester.view.display.reset();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_pathProvider, null);
    tester.platformDispatcher.clearPlatformBrightnessTestValue();
    NativeTabBar.debugForceFallback = false;
    NativeMenu.debugForceFallback = false;
  });
}

/// Writes what is on screen now to `design-reference/flutter-ios/<file>.png` at 3x and returns the file.
Future<File> captureParityPng(WidgetTester tester, String file) async {
  final boundary = parityBoundaryKey.currentContext?.findRenderObject();
  if (boundary is! RenderRepaintBoundary) throw StateError('Pump the screen with parityApp first');
  final out = File('${parityOutput.path}/$file.png');
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: parityPixelRatio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
  return out;
}

/// Runs a test as iOS (SF Pro text theme, iOS scroll physics and page transitions).
final parityVariant = TargetPlatformVariant.only(TargetPlatform.iOS);

/// Pumps through route transitions and provider futures; spinners animate forever, so no pumpAndSettle.
Future<void> paritySettle(WidgetTester tester, {int frames = 10}) async {
  // Let real async work (stream providers, image decoding) finish, then advance the fake clock.
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Declares one test per appearance that pumps [screen], runs [prepare] (scroll, open a menu...) and writes
/// `<name>-light.png` and `<name>-dark.png`.
void parityCapture(
  String name,
  Widget Function(BuildContext context) screen, {
  ParityTab? tab,
  bool pushed = false,
  List<Override> overrides = const [],
  List<Override> Function(bool dark)? overridesFor,
  Future<void> Function(WidgetTester tester)? prepare,
  AppTheme theme = AppTheme.tachiyomi,
}) {
  for (final dark in const [false, true]) {
    final suffix = dark ? 'dark' : 'light';
    testWidgets('$name ($suffix)', (tester) async {
      setUpParityView(tester, dark: dark);
      await tester.pumpWidget(parityApp(
        dark: dark,
        tab: tab,
        pushed: pushed,
        theme: theme,
        overrides: [...overrides, ...?overridesFor?.call(dark)],
        child: Builder(builder: screen),
      ));
      await paritySettle(tester);
      if (prepare != null) {
        await prepare(tester);
        await paritySettle(tester);
      }
      final file = await captureParityPng(tester, '$name-$suffix');
      expect(file.existsSync(), isTrue);
    }, variant: parityVariant);
  }
}
