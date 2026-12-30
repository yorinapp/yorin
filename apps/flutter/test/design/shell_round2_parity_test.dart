import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/detent_sheet.dart';
import 'package:yorin/design/widgets/glass.dart';
import 'package:yorin/design/widgets/page_sheet.dart';
import 'package:yorin/design/widgets/sheet_insets.dart';
import 'package:yorin/design/widgets/yorin_nav_bar.dart';
import 'package:yorin/features/habits/personal_details_rows.dart';
import 'package:yorin/features/habits/personal_store.dart';
import 'package:yorin/features/media_tracking/media_track_toasts.dart';
import 'package:yorin/features/novels/books/book_widgets.dart';
import 'package:yorin/features/novels/novels_routes.dart';

/// Shell round 2: sheets with the iOS 26 toolbar inset, the tracking toasts' glass and slide, the large title's
/// snap, and the Novels pages that open on a tab's own stack.
Future<BuildContext> _host(WidgetTester tester, {Widget? body}) async {
  late BuildContext host;
  final palette = AppTheme.tachiyomi.palette(dark: false);
  await tester.pumpWidget(
    YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(
        theme: cupertinoTheme(palette, dark: false),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(padding: const EdgeInsets.only(top: 59, bottom: 34)),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            host = context;
            return CupertinoPageScaffold(child: body ?? const SizedBox.expand());
          },
        ),
      ),
    ),
  );
  return host;
}

/// [text]'s centre below the top of the sheet's page.
double _below(WidgetTester tester, String text) =>
    tester.getCenter(find.text(text)).dy - tester.getTopLeft(find.byType(CupertinoPageScaffold).last).dy;

void main() {
  group('Book sheets (BookSheet.swift, BookPublicationSheet.swift)', () {
    testWidgets('Book opens at the medium detent, its toolbar 16 points below the sheet top', (tester) async {
      final host = await _host(tester);
      unawaited(showBookSheet<void>(host, title: 'Book', builder: (_) => const Text('About the book')));
      await tester.pumpAndSettle();
      expect(find.byType(DetentSheet), findsOneWidget);
      expect(_below(tester, 'Book'), closeTo(SheetInsets.barTop + NavBarMetrics.button / 2, 1));
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('About the book'), findsNothing);
    });

    testWidgets('Find a copy is a large page sheet', (tester) async {
      final host = await _host(tester);
      unawaited(
        showBookSheet<void>(host, title: 'Find a copy', mediumDetent: false, builder: (_) => const Text('Places')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DetentSheet), findsNothing);
      expect(find.text('Places'), findsOneWidget);
      expect(ModalRoute.of(tester.element(find.text('Places'))), isA<PageSheetRoute<void>>());
      expect(_below(tester, 'Find a copy'), closeTo(SheetInsets.barTop + NavBarMetrics.button / 2, 1));
    });
  });

  group('Personal note editor (PersonalDetailsRows.swift:135-170)', () {
    test('the footer counts the note against its limit', () {
      expect(PersonalNoteEditor.footer(0), 'Private: only on your devices. 0/${PersonalRating.noteLimit}');
      expect(PersonalNoteEditor.footer(12), 'Private: only on your devices. 12/${PersonalRating.noteLimit}');
    });

    testWidgets('a sheet with Cancel and Save on its toolbar and a live count', (tester) async {
      final host = await _host(tester);
      PersonalRating? saved;
      unawaited(
        showDetentSheet<void>(
          host,
          builder: (_) => PersonalNoteEditor(
            title: 'Frieren',
            rating: const PersonalRating(note: 'Good'),
            onSave: (r) => saved = r,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(_below(tester, 'Frieren'), closeTo(SheetInsets.barTop + NavBarMetrics.button / 2, 1));
      // Cancel and Save are toolbar glass.
      expect(find.ancestor(of: find.text('Save'), matching: find.byType(LiquidGlass)), findsOneWidget);
      expect(find.ancestor(of: find.text('Cancel'), matching: find.byType(LiquidGlass)), findsOneWidget);
      expect(find.text(PersonalNoteEditor.footer(4)), findsOneWidget);
      await tester.enterText(find.byType(CupertinoTextField), 'Great ending ');
      await tester.pump();
      expect(find.text(PersonalNoteEditor.footer(13)), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved?.note, 'Great ending');
    });
  });

  group('Tracking toasts (MediaTrackToasts.swift)', () {
    testWidgets('rows on glass that slide and fade in and out', (tester) async {
      final center = MediaTrackToastCenter(successDuration: const Duration(seconds: 30));
      await _host(tester, body: MediaTrackToastOverlay(center: center));
      final id = center.show('AniList updated', style: MediaTrackToastStyle.failure);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      double opacity() => tester
          .widget<FadeTransition>(
            find.ancestor(of: find.text('AniList updated'), matching: find.byType(FadeTransition)).first,
          )
          .opacity
          .value;
      expect(opacity(), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(opacity(), 1);
      expect(find.ancestor(of: find.text('AniList updated'), matching: find.byType(LiquidGlass)), findsOneWidget);

      center.dismiss(id);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      // Still leaving.
      expect(find.text('AniList updated'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('AniList updated'), findsNothing);
    });

    testWidgets('with Reduce Motion they come and go at once', (tester) async {
      final center = MediaTrackToastCenter(successDuration: const Duration(seconds: 30));
      await _host(
        tester,
        body: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MediaTrackToastOverlay(center: center),
        ),
      );
      final id = center.show('Track on AniList?', style: MediaTrackToastStyle.question);
      await tester.pump();
      expect(find.text('Track on AniList?'), findsOneWidget);
      center.dismiss(id);
      await tester.pump();
      expect(find.text('Track on AniList?'), findsNothing);
    });
  });

  group('Large titles (UINavigationBar)', () {
    test('a stopped scroll snaps a half-collapsed title to large or inline', () {
      const large = 52.0;
      expect(YorinSliverNavigationBar.snapTarget(0, large), isNull);
      expect(YorinSliverNavigationBar.snapTarget(10, large), 0);
      expect(YorinSliverNavigationBar.snapTarget(30, large), large);
      expect(YorinSliverNavigationBar.snapTarget(large, large), isNull);
      expect(YorinSliverNavigationBar.snapTarget(400, large), isNull);
    });

    testWidgets('a drag that stops mid-title settles fully large or fully inline', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await _host(
        tester,
        body: CustomScrollView(
          controller: controller,
          physics: const BouncingScrollPhysics(),
          slivers: [
            const YorinSliverNavigationBar(largeTitle: Text('Recents')),
            SliverList.list(children: [for (var i = 0; i < 60; i++) SizedBox(height: 44, child: Text('Row $i'))]),
          ],
        ),
      );
      final large = YorinSliverNavigationBar.largeHeight();
      // A slow drag (no fling) that leaves the title partly collapsed.
      final gesture = await tester.startGesture(tester.getCenter(find.text('Row 3')));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(Offset(0, -(large * 0.7 + 20) / 10));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(milliseconds: 300));
      await gesture.up();
      await tester.pumpAndSettle();
      final offset = controller.offset;
      expect(offset > 0 && offset < large, isFalse, reason: 'offset $offset');
    });
  });

  group('Novels pages on a tab (Routes.swift:102-107)', () {
    test('each Novels location but the reader maps to a tab page', () {
      expect(novelTabPage(NovelRoutes.details(4)), isNotNull);
      expect(novelTabPage(NovelRoutes.manageSources), isNotNull);
      expect(novelTabPage(NovelRoutes.source(9)), isNotNull);
      expect(novelTabPage(NovelRoutes.reader(4, 2)), isNull);
      expect(novelTabPage('/novel/x'), isNull);
      expect(novelTabPage('/library'), isNull);
    });
  });
}
