// Parity captures of the manga reader against `design-reference/ios/reader-*.png`: the paged and long strip
// viewers with the menu hidden and shown.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/reader/reader_chrome.dart';
import 'package:yorin/features/reader/reader_settings.dart';
import 'package:yorin/features/reader/reader_screen.dart';
import 'package:yorin/features/reader/reader_settings_screen.dart';
import 'package:yorin/features/reader/reading_mode.dart';

import '../parity_harness.dart';
import 'reader_parity.dart';

void main() {
  setUpAll(loadParityFonts);

  for (final (name, mode) in [('paged', ReadingMode.leftToRight), ('webtoon', ReadingMode.webtoon)]) {
    parityCapture(
      'reader-$name',
      overrides: readerOverrides(),
      (context) => ReaderScreen(args: stripArgs),
      prepare: (tester) => readerPrepare(tester, mode: mode, menu: false),
    );
    parityCapture(
      'reader-$name-menu',
      overrides: readerOverrides(),
      (context) => ReaderScreen(args: stripArgs),
      prepare: (tester) => readerPrepare(tester, mode: mode),
    );
  }

  // No native refs for these yet: self-checks of the ported panels and sheets.
  Future<void> openAndSettle(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  parityCapture(
    'reader-quick-settings',
    overrides: readerOverrides(),
    (context) => ReaderScreen(args: stripArgs),
    prepare: (tester) async {
      await readerPrepare(tester, mode: ReadingMode.leftToRight);
      await openAndSettle(tester, find.byIcon(CupertinoIcons.slider_horizontal_3));
    },
  );
  parityCapture(
    'reader-settings-sheet',
    overrides: readerOverrides(),
    (context) => ReaderScreen(args: stripArgs),
    prepare: (tester) async {
      await readerPrepare(tester, mode: ReadingMode.leftToRight);
      await openAndSettle(tester, find.text('Settings'));
    },
  );
  parityCapture(
    'reader-settings-sheet-large',
    overrides: readerOverrides(),
    (context) => ReaderScreen(args: stripArgs),
    prepare: (tester) async {
      await readerPrepare(tester, mode: ReadingMode.leftToRight);
      await openAndSettle(tester, find.text('Settings'));
      await tester.drag(find.text('For this series'), const Offset(0, -300));
      for (var i = 0; i < 16; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    },
  );
  parityCapture(
    'reader-settings-interface',
    overrides: readerOverrides(),
    (context) => ReaderScreen(args: stripArgs),
    prepare: (tester) async {
      await readerPrepare(tester, mode: ReadingMode.leftToRight);
      await openAndSettle(tester, find.text('Settings'));
      await openAndSettle(tester, find.text('Interface'));
    },
  );
  parityCapture(
    'reader-chapters',
    overrides: readerOverrides(),
    (context) => ReaderScreen(args: stripArgs),
    prepare: (tester) async {
      await readerPrepare(tester, mode: ReadingMode.leftToRight);
      await openAndSettle(tester, find.byIcon(CupertinoIcons.list_bullet));
    },
  );
  parityCapture(
    'reader-minimal-menu',
    overrides: readerOverrides(),
    (context) => ReaderScreen(args: stripArgs),
    prepare: (tester) async {
      readerContainer(tester).read(readerSettingsProvider.notifier).update((s) => s.copyWith(overlayStyle: ReaderOverlayStyle.minimal));
      await readerPrepare(tester, mode: ReadingMode.leftToRight);
    },
  );
  parityCapture(
    'reader-minimal-shortcuts',
    overrides: readerOverrides(),
    (context) => ReaderScreen(args: stripArgs),
    prepare: (tester) async {
      readerContainer(tester).read(readerSettingsProvider.notifier).update((s) => s.copyWith(overlayStyle: ReaderOverlayStyle.minimal));
      await readerPrepare(tester, mode: ReadingMode.leftToRight);
      await openAndSettle(tester, find.byWidgetPredicate((w) => w is ReaderGlyphIcon && w.glyph == ReaderGlyph.squareDashed));
    },
  );

  // Settings > Reader against design-reference/ios/settings-reader-*.png.
  parityCapture('settings-reader', (context) => const ReaderSettingsScreen(), tab: ParityTab.settings, pushed: true);
}
