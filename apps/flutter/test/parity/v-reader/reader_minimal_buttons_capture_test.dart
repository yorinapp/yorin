// Parity capture of the reader settings sheet's Interface › Buttons page (Minimal style), for the iPhone feedback of
// 17 Dec: the back button must not overlap the page.
import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/reader/reader_screen.dart';
import 'package:yorin/features/reader/reader_settings.dart';
import 'package:yorin/features/reader/reader_settings_sheet.dart';
import 'package:yorin/features/reader/reading_mode.dart';

import '../parity_harness.dart';
import 'reader_parity.dart';

void main() {
  setUpAll(loadParityFonts);

  Future<void> openAndSettle(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  parityCapture(
    'reader-minimal-buttons',
    overrides: readerOverrides(),
    (context) => ReaderScreen(args: stripArgs),
    prepare: (tester) async {
      readerContainer(tester).read(readerSettingsProvider.notifier).update((s) => s.copyWith(overlayStyle: ReaderOverlayStyle.minimal));
      await readerPrepare(tester, mode: ReadingMode.leftToRight);
      await openAndSettle(tester, find.byIcon(CupertinoIcons.gear).first);
      await openAndSettle(tester, find.text('Interface'));
      // The row the Buttons page opens from sits below the medium detent; push the page as that row does.
      unawaited(Navigator.of(tester.element(find.text('Interface'))).push(
        CupertinoPageRoute<void>(builder: (_) => const MinimalButtonsPicker()),
      ));
      for (var i = 0; i < 14; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    },
  );
}
