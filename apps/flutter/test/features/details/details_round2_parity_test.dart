import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/tracking/tracker_id.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/compact_date_picker.dart';
import 'package:yorin/design/widgets/primary_button.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/details/chapter_row.dart';
import 'package:yorin/features/details/details_hooks.dart';
import 'package:yorin/features/details/share_card.dart';
import 'package:yorin/features/habits/recap_share.dart';
import 'package:yorin/features/reader/reader_platform.dart';
import 'package:yorin/features/tracking/tracking_widgets.dart';

Widget _themed(Widget child, {List overrides = const [], double textScale = 1}) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return ProviderScope(
    overrides: [...overrides],
    child: YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(
        theme: cupertinoTheme(palette, dark: false),
        home: MediaQuery(
          data: MediaQueryData(size: const Size(390, 844), textScaler: TextScaler.linear(textScale)),
          child: CupertinoPageScaffold(child: child),
        ),
      ),
    ),
  );
}

class _Sharer implements ImageSharer {
  final shared = <(String, String?)>[];
  @override
  Future<void> share(Uint8List png, {required String name, String? text}) async => shared.add((name, text));
}

class _Platform extends DefaultReaderPlatform {
  _Platform(this.result);
  final String? result;
  int saves = 0;
  @override
  Future<String?> savePage(Uint8List bytes) async {
    saves++;
    return result;
  }
}

Widget _shareSheet() => ShareCardSheetBody(
      manga: const SourceManga(url: '/m', title: 'Moon'),
      mangaId: null,
      chapters: const [],
      sourceName: 'Demo',
      language: null,
      url: Uri.parse('https://example.test/m'),
      coverUrl: null,
      headers: const {},
      bar: const SizedBox(height: 44),
    );

void main() {
  group('Share as image (ShareCardSheet.swift)', () {
    Future<void> tapAndRender(WidgetTester tester, String label) async {
      await tester.tap(find.text(label));
      // The card renders off screen over a couple of real frames.
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    testWidgets('Save saves to Photos and says so; it does not open the share sheet', (tester) async {
      final sharer = _Sharer();
      final platform = _Platform(null);
      await tester.pumpWidget(_themed(_shareSheet(), overrides: [
        imageSharerProvider.overrideWithValue(sharer),
        readerPlatformProvider.overrideWithValue(platform),
      ]));
      await tapAndRender(tester, 'Save');
      expect(platform.saves, 1);
      expect(sharer.shared, isEmpty);
      expect(find.text('Saved to Photos'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Saved to Photos'), findsNothing);
    });

    testWidgets('a failed save shows the reason', (tester) async {
      await tester.pumpWidget(_themed(_shareSheet(), overrides: [
        imageSharerProvider.overrideWithValue(_Sharer()),
        readerPlatformProvider.overrideWithValue(_Platform('Photos access is off')),
      ]));
      await tapAndRender(tester, 'Save');
      expect(find.text('Photos access is off'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('Share sends the title and link with the image', (tester) async {
      final sharer = _Sharer();
      await tester.pumpWidget(_themed(_shareSheet(), overrides: [
        imageSharerProvider.overrideWithValue(sharer),
        readerPlatformProvider.overrideWithValue(_Platform(null)),
      ]));
      await tapAndRender(tester, 'Share');
      expect(sharer.shared.single.$2, 'Moon\nhttps://example.test/m');
    });
  });

  group('Tracking sheet controls (TrackingViews.swift, MediaTrackingSheet.swift)', () {
    testWidgets('the section header is the title-case tracker name', (tester) async {
      await tester.pumpWidget(_themed(const TrackerSectionHeader(TrackerId.aniList)));
      expect(find.text(TrackerId.aniList.title), findsOneWidget);
      expect(find.text(TrackerId.aniList.title.toUpperCase()), findsNothing);
    });

    testWidgets('Status and Score are menu pickers with the up and down chevrons', (tester) async {
      int? picked;
      await tester.pumpWidget(_themed(TrackerMenuRow(
        title: 'Score',
        titles: const ['-', '1', '2'],
        selected: 1,
        onPicked: (i) => picked = i,
      )));
      expect(find.byIcon(CupertinoIcons.chevron_up_chevron_down), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.chevron_forward), findsNothing);
      expect(find.text('1'), findsOneWidget);
      await tester.tap(find.text('Score'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2').last);
      await tester.pumpAndSettle();
      expect(picked, 2);
    });

    testWidgets('dates are a grey pill in the abbreviated style that opens the calendar', (tester) async {
      DateTime? changed;
      final start = DateTime(2026, 12, 17, 9, 30);
      await tester.pumpWidget(_themed(Center(child: CompactDatePicker(date: start, onChanged: (d) => changed = d))));
      expect(find.text('Dec 17, 2026'), findsOneWidget);
      await tester.tap(find.text('Dec 17, 2026'));
      await tester.pumpAndSettle();
      expect(find.byType(CalendarView), findsOneWidget);
      expect(find.text('December 2026'), findsOneWidget);
      await tester.tap(find.text('5'));
      await tester.pump();
      // The day changes; the time of day is kept, as UIDatePicker does.
      expect(changed, DateTime(2026, 12, 5, 9, 30));
      await tester.tap(find.bySemanticsLabel('Next month'));
      await tester.pumpAndSettle();
      expect(find.text('January 2027'), findsOneWidget);
    });

    test('abbreviated dates', () {
      expect(abbreviatedDate(DateTime(2026, 1, 5)), 'Jan 5, 2026');
    });
  });

  testWidgets('the downloading ring is 20 points with a stop square', (tester) async {
    await tester.pumpWidget(_themed(Center(
      child: DownloadButton(status: const ChapterDownloadStatus(DownloadState.downloading, progress: 0.5), onPressed: () {}),
    )));
    final paint = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is DownloadRingPainter);
    expect(paint, findsOneWidget);
    expect(tester.getSize(paint), const Size(20, 20));
    expect(DownloadRingPainter.stopSize, 7);
  });

  group('Read button (ChapterListComponents.swift)', () {
    testWidgets('its text stops growing at xxxLarge', (tester) async {
      await tester.pumpWidget(_themed(
        Center(child: ReadButton(started: false, chapterTitle: 'Chapter 1', onPressed: () {})),
        textScale: 3,
      ));
      final context = tester.element(find.text('Start reading'));
      expect(MediaQuery.textScalerOf(context).scale(17), closeTo(23, 0.01));
    });

    testWidgets('a long press at accessibility sizes shows the large content viewer', (tester) async {
      await tester.pumpWidget(_themed(
        Center(child: ReadButton(started: true, chapterTitle: 'Chapter 4', onPressed: () {})),
        textScale: 2,
      ));
      final gesture = await tester.startGesture(tester.getCenter(find.byType(ReadButton)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('large-content-viewer')), findsOneWidget);
      expect(find.text('Continue reading Chapter 4'), findsOneWidget);
      await gesture.up();
      await tester.pump();
      expect(find.byKey(const ValueKey('large-content-viewer')), findsNothing);
    });

    testWidgets('at ordinary sizes there is no viewer', (tester) async {
      await tester.pumpWidget(_themed(Center(child: ReadButton(started: false, chapterTitle: 'C', onPressed: () {}))));
      final gesture = await tester.startGesture(tester.getCenter(find.byType(ReadButton)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('large-content-viewer')), findsNothing);
      await gesture.up();
    });
  });
}
