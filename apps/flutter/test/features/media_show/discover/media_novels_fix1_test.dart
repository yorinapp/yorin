// Media and novels fixes, round 1: catalog info and Find on sources (CatalogInfoView, MatchSearchSheet), the toasts
// that replace alerts, Discover's row spacing (LazyVStack(spacing: 26)), the onboarding pieces, the media onboarding
// sheet's stages, the novel reader's menus, and What's new's showcases.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/widgets/gap_column.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/media_show/catalog/catalog_models.dart';
import 'package:yorin/features/media_show/discover/catalog_info_screen.dart';
import 'package:yorin/features/media_show/discover/media_onboarding.dart';
import 'package:yorin/features/media_show/discover/schedule_model.dart';
import 'package:yorin/features/notifications/notification_backend.dart';
import 'package:yorin/design/widgets/yorin_menu.dart';
import 'package:yorin/features/novels/reader/novel_reader_bars.dart' show NovelReaderTopBar;
import 'package:yorin/features/novels/reader/novel_web_reader_screen.dart' show NovelReaderMenus;
import 'package:yorin/features/onboarding/onboarding_host.dart' show OnboardingOverlayTransition;
import 'package:yorin/features/onboarding/onboarding_pages.dart';
import 'package:yorin/features/onboarding/onboarding_state.dart';
import 'package:yorin/features/onboarding/whats_new/account_showcase.dart';
import 'package:yorin/features/onboarding/whats_new/brand_showcase.dart';
import 'package:yorin/features/onboarding/whats_new/media_showcase.dart';
import 'package:yorin/features/onboarding/whats_new/release_notes.dart';
import 'package:yorin/features/onboarding/whats_new/whats_new_view.dart';
import 'package:yorin/features/stremio/ui/tv_discover_screen.dart' show TvDiscoverToasts;
import 'package:yorin/sources/media/media_models.dart';

import '../../../parity/parity_harness.dart';

const _source = (id: 7, name: 'Gogo');

MediaItem _item({String? cover}) =>
    MediaItem.fromJson({'url': '/show/1', 'title': 'Frieren', 'cover': ?cover, 'type': 'TV', 'year': '2023'});

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(parityApp(dark: false, child: child));
  await tester.pump();
}

void main() {
  group('Find on sources (MatchSearchSheet)', () {
    test('the empty state names the missing sources, else asks for another title', () {
      expect(MatchSearchSheet.emptyText(hasSources: false), ('No anime sources yet', 'Install a source from Browse → Sources.'));
      expect(MatchSearchSheet.emptyText(hasSources: true), ('No results', 'Try another title.'));
    });

    test('a picked item without a cover keeps the catalog cover', () {
      const media = CatalogMedia(id: 1, romaji: 'Sousou no Frieren', cover: 'https://example.com/c.jpg');
      expect(MatchSearchSheet.matchFor(media, _source, _item()).cover, 'https://example.com/c.jpg');
      expect(MatchSearchSheet.matchFor(media, _source, _item(cover: 'https://x/own.jpg')).cover, 'https://x/own.jpg');
      final match = MatchSearchSheet.matchFor(media, _source, _item());
      expect((match.sourceId, match.sourceName, match.url, match.title), (7, 'Gogo', '/show/1', 'Frieren'));
    });
  });

  group('Catalog info header', () {
    testWidgets('a cover standing in for the banner is blurred; a banner is not', (tester) async {
      await _pump(tester, const CatalogInfoBanner(media: CatalogMedia(id: 1, romaji: 'A', cover: 'https://x/c.jpg')));
      expect(find.byType(ImageFiltered), findsOneWidget);
      await _pump(
        tester,
        const CatalogInfoBanner(media: CatalogMedia(id: 1, romaji: 'A', cover: 'https://x/c.jpg', banner: 'https://x/b.jpg')),
      );
      expect(find.byType(ImageFiltered), findsNothing);
    });

    test('the share link is the AniList page', () {
      expect(CatalogInfoLinks.anilist(154587), 'https://anilist.co/anime/154587');
    });
  });

  group('Toast copy', () {
    test('Movies & TV hero +', () {
      expect(TvDiscoverToasts.added('Dune', added: true), 'Added Dune to your library');
      expect(TvDiscoverToasts.added('Dune', added: false), "Couldn't add Dune");
    });

    test('Schedule reminders with notifications off', () {
      expect(ScheduleModel.notificationsOff, 'Notifications are off for Yorin. Turn them on in Settings to get reminders.');
    });
  });

  group('GapColumn (LazyVStack spacing)', () {
    testWidgets('an empty row adds no gap', (tester) async {
      await tester.pumpWidget(const Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            child: GapColumn(spacing: 26, children: [
              SizedBox(height: 40),
              SizedBox.shrink(),
              SizedBox.shrink(),
              SizedBox(key: ValueKey('last'), height: 10),
            ]),
          ),
        ),
      ));
      expect(tester.getSize(find.byType(GapColumn)).height, 40 + 26 + 10);
      expect(tester.getTopLeft(find.byKey(const ValueKey('last'))).dy, 66);
    });
  });

  group('Onboarding', () {
    test('notification answers follow the system; not determined keeps a denial', () {
      expect(NotificationStatusRules.answer(NotificationPermission.granted, previous: NotificationAnswer.unknown),
          NotificationAnswer.granted);
      expect(NotificationStatusRules.answer(NotificationPermission.denied, previous: NotificationAnswer.unknown),
          NotificationAnswer.denied);
      expect(NotificationStatusRules.answer(NotificationPermission.notDetermined, previous: NotificationAnswer.denied),
          NotificationAnswer.denied);
      expect(NotificationStatusRules.answer(NotificationPermission.notDetermined, previous: NotificationAnswer.unknown),
          NotificationAnswer.unknown);
    });

    test('a denial opens the app notification settings on iOS', () {
      expect(NotificationStatusRules.settingsUrl(TargetPlatform.iOS).toString(), 'app-settings:notifications');
      expect(NotificationStatusRules.settingsUrl(TargetPlatform.android), isNull);
    });

    test('the mode tiles stack from AX1 text sizes up', () {
      expect(ModeTileFill.isAccessibilitySize(const TextScaler.linear(1.35)), isFalse);
      expect(ModeTileFill.isAccessibilitySize(const TextScaler.linear(28 / 17)), isTrue);
    });

    testWidgets('the overlay fades and scales from 1.04, or only fades with reduce motion', (tester) async {
      const animation = AlwaysStoppedAnimation(0.0);
      await tester.pumpWidget(const OnboardingOverlayTransition(animation: animation, reduceMotion: false, child: SizedBox()));
      expect(find.byType(ScaleTransition), findsOneWidget);
      expect(tester.widget<ScaleTransition>(find.byType(ScaleTransition)).scale.value, 1.04);
      await tester.pumpWidget(const OnboardingOverlayTransition(animation: animation, reduceMotion: true, child: SizedBox()));
      expect(find.byType(ScaleTransition), findsNothing);
      expect(find.byType(FadeTransition), findsOneWidget);
    });

    test('launch flags for the media onboarding screenshots default off', () {
      const flags = LaunchFlags();
      expect(flags.forceMediaOnboarding, isFalse);
      expect(flags.forceModeCoach, isFalse);
    });
  });

  group('Media onboarding', () {
    test('never under UI tests', () {
      const rules = MediaOnboardingRules(mode: LibraryMode.anime, onboarded: false, isTesting: true);
      expect(rules.showsSheet, isFalse);
      const coach = MediaOnboardingRules(mode: LibraryMode.manga, onboarded: true, isTesting: true);
      expect(coach.showsCoach, isFalse);
      expect(const MediaOnboardingRules(mode: LibraryMode.anime, onboarded: false).showsSheet, isTrue);
    });

    test('the modes capsule cycles all four modes, Books included', () {
      expect([for (var t = 0; t < 5; t++) ShowcaseModes.mode(t)],
          [LibraryMode.manga, LibraryMode.anime, LibraryMode.moviesTV, LibraryMode.novels, LibraryMode.manga]);
    });

    testWidgets('the ready stage: three play posters overlapping 24, the middle one drawn last', (tester) async {
      await _pump(tester, const Center(child: ShowcaseReadyStack(tick: 0)));
      expect(find.byType(ShowcasePoster), findsNWidgets(3));
      expect(find.byIcon(CupertinoIcons.play_fill), findsNWidgets(3));
      expect(tester.getSize(find.byType(ShowcaseReadyStack)).width, 92 * 3 - 24 * 2);
      final posters = tester.widgetList<ShowcasePoster>(find.byType(ShowcasePoster)).map((p) => p.seed).toList();
      expect(posters.last, 'ready-1');
    });
  });

  group('Novel reader menus', () {
    test('More: Open in web view only with a page, then Bookmarks and highlights and Book details (iOS NovelReaderTopBar)', () {
      void none() {}
      List<String> labels(List<YorinMenuEntry> entries) => [for (final e in entries) (e as YorinMenuAction).label];
      final web = NovelReaderTopBar.moreEntries(hasWebPage: true, onWebView: none, onHighlights: none, onDetails: none);
      expect(labels(web), ['Open in web view', 'Bookmarks and highlights', 'Book details']);
      expect([for (final e in web) (e as YorinMenuAction).symbol], ['globe', 'highlighter', 'info.circle']);
      final file = NovelReaderTopBar.moreEntries(hasWebPage: false, onWebView: none, onHighlights: none, onDetails: none);
      expect(labels(file), ['Bookmarks and highlights', 'Book details']);
    });

    test('rates read as %g×', () {
      expect([for (final r in NovelReaderMenus.rates) NovelReaderMenus.rateLabel(r)],
          ['0.75×', '1×', '1.25×', '1.5×', '1.75×', '2×']);
    });
  });

  group("What's new showcases", () {
    ReleaseNotes notesFor(ReleaseShowcase showcase) => ReleaseNotes.all.firstWhere((n) => n.showcase == showcase);

    testWidgets('each showcase note opens its paged showcase', (tester) async {
      for (final (showcase, type) in [
        (ReleaseShowcase.media, MediaShowcaseView),
        (ReleaseShowcase.brand, BrandShowcaseView),
        (ReleaseShowcase.accounts, AccountShowcaseView),
      ]) {
        await _pump(tester, WhatsNewSheet(notes: notesFor(showcase), onDone: () {}));
        expect(find.byType(type), findsOneWidget, reason: '$showcase');
        expect(find.text('Continue'), findsOneWidget);
        expect(find.text('Skip'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('the media showcase ends on Start watching or Done', (tester) async {
      expect(MediaShowcaseView.buttonTitle(MediaShowcasePage.next, featureEnabled: true), 'Start watching');
      expect(MediaShowcaseView.buttonTitle(MediaShowcasePage.next, featureEnabled: false), 'Done');
      expect(MediaShowcaseView.buttonTitle(MediaShowcasePage.hero, featureEnabled: true), 'Continue');
    });

    testWidgets("the accounts showcase's Skip goes to the highlights", (tester) async {
      var done = 0;
      await _pump(tester, AccountShowcaseView(notes: notesFor(ReleaseShowcase.accounts), onDone: () => done++, onSetUp: () {}));
      await tester.tap(find.text('Skip'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(done, 0);
      expect(find.text('Set up'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  });
}
