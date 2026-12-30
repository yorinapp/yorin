import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/features/account/sync/continuity.dart';

class _FakePlatform implements ContinuityPlatform {
  final activities = <HandoffActivity?>[];
  @override
  bool get supported => true;
  @override
  Future<void> setActivity(HandoffActivity? activity) async => activities.add(activity);
  @override
  Future<bool> index(List<SpotlightItem> items) async => true;
  @override
  Future<void> delete(List<String> ids) async {}
  @override
  Future<void> deleteDomain(String domain) async {}
  @override
  Future<void> listen(void Function(Map<Object?, Object?> payload) onContinue) async {}
}

void main() {
  group('Handoff', () {
    test('a chapter activity carries the native keys and round-trips to a target', () {
      final activity = Handoff.chapter(
        sourceId: 42,
        url: '/manga/1',
        title: 'Frieren',
        thumbnail: 'https://x/c.jpg',
        chapterUrl: '/manga/1/ch/4',
        chapterName: 'Chapter 4',
        page: 7,
        webUrl: Uri.parse('https://example.org/manga/1/ch/4'),
      );
      expect(activity.type, 'app.yorin.reader.chapter');
      expect(activity.title, 'Frieren – Chapter 4');
      expect(activity.requiredKeys, ['source', 'url', 'chapterURL']);
      expect(activity.userInfo['source'], '42');
      expect(activity.targetContentIdentifier, '42\n/manga/1');
      final target = Handoff.target(activity.userInfo)!;
      expect(target.source, 42);
      expect(target.chapterUrl, '/manga/1/ch/4');
      expect(target.page, 7);
      expect(target.thumbnail, 'https://x/c.jpg');
    });

    test('a target needs a URL and a source; numbers are accepted too', () {
      expect(Handoff.target({'url': 'x'}), isNull);
      expect(Handoff.target({'source': 3}), isNull);
      expect(Handoff.target({'source': 3, 'url': 'x'})!.title, 'x');
    });

    test('web URLs join a relative path to the site', () {
      expect(Handoff.webUrl('https://a.b/c', null).toString(), 'https://a.b/c');
      expect(Handoff.webUrl('/c', null), isNull);
    });
  });

  group('Spotlight', () {
    MangaRecord manga(int id, String title, {String? author}) =>
        MangaRecord(id: id, source: 1, url: '/$id', title: title, author: author, genre: 'Action, Drama');

    test('plan indexes new and changed titles and removes the ones that left', () {
      final previous = {
        'manga/1': SpotlightIndexer.signature(manga(1, 'A')),
        'manga/2': SpotlightIndexer.signature(manga(2, 'B')),
        'manga/9': 'gone',
      };
      final plan = SpotlightIndexer.plan(previous, [manga(1, 'A'), manga(2, 'B2'), manga(3, 'C')]);
      expect([for (final m in plan.changed) m.id], [2, 3]);
      expect(plan.removed, ['manga/9']);
      expect(plan.current.keys, ['manga/1', 'manga/2', 'manga/3']);
    });

    test('an item lists people, source and genres as keywords', () {
      final item = SpotlightIndexer.item(manga(5, 'Title', author: 'Ann'), sourceName: 'Src');
      expect(item.id, 'manga/5');
      expect(item.description, 'Ann · Src');
      expect(item.keywords, ['Action', 'Drama', 'Ann', 'Src']);
      expect(SpotlightIndexer.mangaId('manga/5'), 5);
      expect(SpotlightIndexer.mangaId('other/5'), isNull);
    });
  });

  test('the newest advertiser is current, closing it restores the one under it, and Handoff off clears it', () async {
    SharedPreferences.setMockInitialValues({});
    final platform = _FakePlatform();
    final container = ProviderContainer(overrides: [continuityPlatformProvider.overrideWithValue(platform)]);
    addTearDown(container.dispose);
    final publisher = container.read(handoffPublisherProvider.notifier);
    final details = Object();
    final reader = Object();
    final a = Handoff.manga(sourceId: 1, url: 'u', title: 'T');
    final b = Handoff.chapter(sourceId: 1, url: 'u', title: 'T', chapterUrl: 'c', chapterName: 'C', page: 0);
    publisher.advertise(details, a);
    publisher.advertise(reader, b);
    expect(container.read(handoffPublisherProvider), b);
    publisher.withdraw(reader);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(handoffPublisherProvider), a);
    publisher.withdraw(details);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(handoffPublisherProvider), isNull);
    expect(platform.activities.last, isNull);
  });
}
