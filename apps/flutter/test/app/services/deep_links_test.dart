import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/services/deep_links.dart';

void main() {
  group('AppLink.rawValue and parse', () {
    test('plain names round-trip', () {
      for (final link in [AppLink.sourceHealth, AppLink.updates, AppLink.recaps, AppLink.today, AppLink.library]) {
        expect(AppLink.parse(link.rawValue), link);
      }
      expect(AppLink.sourceHealth.rawValue, 'source-health');
    });

    test('manga and reader carry ids', () {
      expect(AppLink.manga(42).rawValue, 'manga/42');
      expect(AppLink.parse('manga/42'), AppLink.manga(42));
      expect(AppLink.reader(mangaId: 3, chapterId: 9).rawValue, 'reader/3/9');
      expect(AppLink.parse('reader/3/9'), AppLink.reader(mangaId: 3, chapterId: 9));
    });

    test('wrong shapes are null', () {
      expect(AppLink.parse('manga'), isNull);
      expect(AppLink.parse('manga/x'), isNull);
      expect(AppLink.parse('manga/1/2'), isNull);
      expect(AppLink.parse('reader/1'), isNull);
      expect(AppLink.parse('reader/1/b'), isNull);
      expect(AppLink.parse(''), isNull);
      expect(AppLink.parse('nonsense'), isNull);
    });

    test('empty path parts are dropped like Swift split', () {
      expect(AppLink.parse('/manga//7/'), AppLink.manga(7));
    });

    test('negative ids parse, like Int64()', () {
      expect(AppLink.parse('manga/-5'), AppLink.manga(-5));
    });

    test('social names need the resolver', () {
      const destination = AppLinkDestination(AppLinkTab.settings);
      AppLinkDestination? resolver(String name) => name == 'friends' ? destination : null;
      expect(AppLink.parse('friends'), isNull);
      expect(AppLink.parse('friends', social: resolver), AppLink.social('friends'));
      expect(AppLink.parse('other', social: resolver), isNull);
      expect(AppLink.social('friends').destination(social: resolver), destination);
      expect(AppLink.social('gone').destination(), const AppLinkDestination(AppLinkTab.library));
    });
  });

  group('destination', () {
    test('tabs and pages as iOS', () {
      expect(AppLink.sourceHealth.destination(), const AppLinkDestination(AppLinkTab.browse, [AppPage.sourceHealth]));
      expect(AppLink.updates.destination(), const AppLinkDestination(AppLinkTab.recents));
      expect(AppLink.recaps.destination(), const AppLinkDestination(AppLinkTab.recents, [AppPage.recaps]));
      expect(AppLink.library.destination(), const AppLinkDestination(AppLinkTab.library));
      expect(AppLink.manga(5).destination(), AppLinkDestination(AppLinkTab.library, [AppPage.manga(5)]));
    });

    test('today is the start of the local day', () {
      final destination = AppLink.today.destination(now: DateTime(2026, 12, 15, 17, 30));
      expect(destination.tab, AppLinkTab.recents);
      expect(destination.path, [AppPage.readingDay(DateTime(2026, 12, 15))]);
    });

    test('back from the reader lands on the manga', () {
      final destination = AppLink.reader(mangaId: 3, chapterId: 9).destination();
      expect(destination.tab, AppLinkTab.library);
      expect(destination.path, [AppPage.manga(3), AppPage.reader(mangaId: 3, chapterId: 9)]);
    });
  });

  test('DeepLinkCenter: the same link twice is two requests, consume clears', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final center = container.read(deepLinkCenterProvider.notifier);
    center.open(AppLink.library);
    final first = container.read(deepLinkCenterProvider);
    center.open(AppLink.library);
    expect(container.read(deepLinkCenterProvider), isNot(first));
    center.consume();
    expect(container.read(deepLinkCenterProvider), isNull);
  });
}
