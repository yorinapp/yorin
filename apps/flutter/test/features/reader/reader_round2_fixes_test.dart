import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/social_features.dart';
import 'package:yorin/design/differentiate_without_color.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/reader/auto_scroll.dart';
import 'package:yorin/features/reader/reader_args.dart';
import 'package:yorin/features/reader/reader_controller.dart';
import 'package:yorin/features/reader/reader_quick_settings.dart';
import 'package:yorin/features/reader/reader_settings_sheet.dart';
import 'package:yorin/sources/demo/demo_source.dart';

import '../harness.dart';

/// Counts `appBecameActive`, the Friends League upload.
class _FakeSocial implements SocialFeatures {
  int active = 0;

  @override
  Future<void> appBecameActive() async => active++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Differentiate extends DifferentiateWithoutColor {
  _Differentiate(this.on);
  final bool on;
  @override
  bool build() => on;
}

void main() {
  group('ReaderAutoScroll (iOS ReaderAutoScroll)', () {
    Future<double> scrolled(WidgetTester tester, {required double zoom}) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: ListView(key: UniqueKey(), controller: controller, children: const [SizedBox(height: 20000)]),
      ));
      final auto = ReaderAutoScroll(vsync: tester)
        ..strip = controller
        ..zoom = (() => zoom)
        ..startHaptic = () {};
      addTearDown(auto.dispose);
      auto.start(webtoon: true);
      for (var i = 0; i < 31; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      auto.pause();
      return controller.offset;
    }

    testWidgets('a zoomed strip scrolls its content less, so the screen moves at the chosen speed', (tester) async {
      final plain = await scrolled(tester, zoom: 1);
      final zoomed = await scrolled(tester, zoom: 2);
      expect(plain, greaterThan(0));
      expect(zoomed, closeTo(plain / 2, 1));
    });

    testWidgets('starting plays the toggle haptic, every time', (tester) async {
      var played = 0;
      final auto = ReaderAutoScroll(vsync: tester)..startHaptic = () => played++;
      addTearDown(auto.dispose);
      auto.start(webtoon: false);
      auto.pause();
      auto.toggle(webtoon: false);
      expect(played, 2);
      auto.pause();
    });
  });

  group('ReaderSheetRoute.formSize (iOS .formSheetSizing on iPad)', () {
    test("UIKit's form size, centred inside the window", () {
      expect(ReaderSheetRoute.formSize(const Size(1032, 1376), const EdgeInsets.only(top: 24, bottom: 20)), const Size(540, 620));
      final small = ReaderSheetRoute.formSize(const Size(560, 600), const EdgeInsets.only(top: 24, bottom: 20));
      expect(small.width, 520);
      expect(small.height, 516);
    });
  });

  group('QuickChipLabel with Differentiate Without Colour', () {
    Future<void> pump(WidgetTester tester, {required bool on, required bool highlighted}) => tester.pumpWidget(ProviderScope(
          overrides: [differentiateWithoutColorProvider.overrideWith(() => _Differentiate(on))],
          child: CupertinoApp(home: QuickChipLabel(icon: CupertinoIcons.crop, title: 'Crop', highlighted: highlighted)),
        ));

    testWidgets('a highlighted chip swaps its symbol for a checkmark', (tester) async {
      await pump(tester, on: true, highlighted: true);
      expect(find.byIcon(CupertinoIcons.checkmark), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.crop), findsNothing);
    });

    testWidgets('off, or not highlighted, it keeps its symbol', (tester) async {
      await pump(tester, on: false, highlighted: true);
      expect(find.byIcon(CupertinoIcons.crop), findsOneWidget);
      await pump(tester, on: true, highlighted: false);
      expect(find.byIcon(CupertinoIcons.crop), findsOneWidget);
    });
  });

  test('closing the reader uploads to the Friends League (iOS finishAndUpload)', () async {
    final demo = DemoSource();
    final manga = await demo.details(const SourceManga(url: '/manga/0', title: ''));
    final chapters = await demo.chapters(manga);
    final args = ReaderArgs(sourceId: demo.id, manga: manga, chapters: chapters, chapterIndex: chapters.length - 1);
    final social = _FakeSocial();
    final container = ProviderContainer(overrides: [...sourceOverrides([demo]), socialFeaturesProvider.overrideWithValue(social)]);
    addTearDown(container.dispose);
    final sub = container.listen(readerProvider(args), (_, _) {});
    await pumpEventQueue();
    expect(social.active, 0);
    sub.close();
    await pumpEventQueue();
    expect(social.active, 1);
  });
}
