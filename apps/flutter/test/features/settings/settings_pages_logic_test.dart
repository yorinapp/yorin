import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/features/library/library_logic.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/settings/browse_layout.dart';
import 'package:yorin/features/settings/smart_categories.dart';
import 'package:yorin/features/settings/title_page_layout.dart';

LibraryManga _manga(
  int id, {
  int unread = 0,
  int read = 0,
  int total = 10,
  int lastRead = 0,
  int fetch = 0,
  String? genre,
  int source = 1,
  List<int> categories = const [],
  int lastUpdate = 0,
}) => LibraryManga(
  manga: MangaRecord(id: id, source: source, url: '/$id', title: 'M$id', genre: genre, lastUpdate: lastUpdate),
  unread: unread,
  read: read,
  bookmarks: 0,
  totalChapters: total,
  lastRead: lastRead,
  latestFetch: fetch,
  categoryIds: categories,
);

const day = 86400000;
const now = 100 * day;

SmartRuleContext _context({Map<int, String> names = const {}, Map<int, Set<int>> tracks = const {}, Set<int> downloaded = const {}}) =>
    SmartRuleContext(
      library: LibraryContext(now: now, downloadedIds: downloaded),
      categoryNames: names,
      trackStatuses: tracks,
    );

void main() {
  group('smart categories', () {
    test('all and any', () {
      final category = SmartCategory(
        name: 'x',
        rules: [SmartRule(SmartRuleKind.hasUnread), SmartRule(SmartRuleKind.genreIs, text: 'Action')],
      );
      final both = _manga(1, unread: 3, genre: 'Action, Drama');
      final one = _manga(2, unread: 3, genre: 'Drama');
      expect(SmartCategoryLogic.matches(both, category, _context()), isTrue);
      expect(SmartCategoryLogic.matches(one, category, _context()), isFalse);
      category.matchAll = false;
      expect(SmartCategoryLogic.matches(one, category, _context()), isTrue);
    });

    test('a category with no rules matches nothing', () {
      expect(SmartCategoryLogic.matches(_manga(1, unread: 5), SmartCategory(name: 'x'), _context()), isFalse);
    });

    test('days rules', () {
      bool m(SmartRuleKind kind, int days, LibraryManga item) =>
          SmartCategoryLogic.matchesRule(item, SmartRule(kind, value: days), _context());
      final recent = _manga(1, lastRead: now - 3 * day, fetch: now - 2 * day);
      expect(m(SmartRuleKind.lastReadWithin, 7, recent), isTrue);
      expect(m(SmartRuleKind.lastReadOlderThan, 7, recent), isFalse);
      expect(m(SmartRuleKind.updatedWithin, 3, recent), isTrue);
      expect(m(SmartRuleKind.updatedWithin, 1, recent), isFalse);
      final old = _manga(2, lastRead: now - 40 * day);
      expect(m(SmartRuleKind.lastReadOlderThan, 30, old), isTrue);
      // Never read is not "not read for a month".
      expect(m(SmartRuleKind.lastReadOlderThan, 30, _manga(3)), isFalse);
    });

    test('genre, source, status, downloaded, category and tracker rules', () {
      final item = _manga(1, genre: 'Action , Drama', source: 5, categories: [7]);
      bool rule(SmartRule r, [SmartRuleContext? c]) => SmartCategoryLogic.matchesRule(item, r, c ?? _context());
      expect(rule(SmartRule(SmartRuleKind.genreIs, text: ' drama ')), isTrue);
      expect(rule(SmartRule(SmartRuleKind.genreIsNot, text: 'Horror')), isTrue);
      expect(rule(SmartRule(SmartRuleKind.genreIs, text: '')), isFalse);
      expect(rule(SmartRule(SmartRuleKind.sourceIs, value: 5)), isTrue);
      expect(rule(SmartRule(SmartRuleKind.sourceIs, value: 6)), isFalse);
      expect(rule(SmartRule(SmartRuleKind.downloaded)), isFalse);
      expect(rule(SmartRule(SmartRuleKind.downloaded), _context(downloaded: {1})), isTrue);
      expect(rule(SmartRule(SmartRuleKind.inCategory, text: 'favs'), _context(names: {7: ' Favs '})), isTrue);
      expect(rule(SmartRule(SmartRuleKind.inCategory, text: 'other'), _context(names: {7: 'Favs'})), isFalse);
      expect(
        rule(SmartRule(SmartRuleKind.trackerStatus, value: SmartTrackStatus.completed.index), _context(tracks: {1: {SmartTrackStatus.completed.index}})),
        isTrue,
      );
    });

    test('JSON round trip keeps rules and drops unknown kinds', () {
      final category = SmartCategory(
        name: 'Stalled',
        matchAll: false,
        rules: [SmartRule(SmartRuleKind.hasUnread), SmartRule(SmartRuleKind.lastReadOlderThan, value: 30)],
        hidden: true,
      );
      final list = SmartCategoryLogic.decode(SmartCategoryLogic.encode([category]));
      expect(list.single.name, 'Stalled');
      expect(list.single.matchAll, isFalse);
      expect(list.single.hidden, isTrue);
      expect(list.single.rules, category.rules);
      const withUnknown =
          '[{"id":"A","name":"n","rules":[{"kind":"hasUnread"},{"kind":"fromTheFuture","value":1}]}]';
      expect(SmartCategoryLogic.decode(withUnknown).single.rules.length, 1);
      expect(SmartCategoryLogic.decode('not json'), isEmpty);
      // hidden is only written when on.
      expect(SmartCategory(name: 'a', rules: []).toJson().containsKey('hidden'), isFalse);
    });

    test('group ids are negative, stable and distinct', () {
      final a = SmartCategory(id: 'A-1', name: 'a');
      final b = SmartCategory(id: 'B-2', name: 'b');
      expect(a.groupId, lessThan(0));
      expect(a.groupId, a.groupId);
      expect(a.groupId, isNot(b.groupId));
    });

    test('groups follow the rules and the order', () {
      final smart = [
        SmartCategory(name: 'Unread', rules: [SmartRule(SmartRuleKind.hasUnread)]),
        SmartCategory(name: 'Big', rules: [SmartRule(SmartRuleKind.unreadAtLeast, value: 5)]),
      ];
      final groups = SmartCategoryLogic.groups([_manga(1, unread: 6), _manga(2, unread: 1), _manga(3)], smart, _context());
      expect(groups.map((g) => g.items.length), [2, 1]);
      expect(groups.first.category.name, startsWith(SmartCategory.marker));
      expect(groups.first.category.order, 10000);
    });

    test('Default hides only while smart groups cover it', () {
      expect(SmartCategoryLogic.hidesDefault(enabled: true, defaultItems: [1, 2], smartGroups: [[1], [2, 3]]), isTrue);
      expect(SmartCategoryLogic.hidesDefault(enabled: true, defaultItems: [1, 2], smartGroups: [[1]]), isFalse);
      expect(SmartCategoryLogic.hidesDefault(enabled: false, defaultItems: [1], smartGroups: [[1]]), isFalse);
      expect(SmartCategoryLogic.hidesDefault(enabled: true, defaultItems: [], smartGroups: [[1]]), isFalse);
    });

    test('summaries', () {
      final c = SmartCategory(name: 'x', rules: [SmartRule(SmartRuleKind.unreadAtLeast, value: 10), SmartRule(SmartRuleKind.updatedWithin, value: 1)]);
      expect(SmartCategoryLogic.summary(c), '10+ unread and updated in the last day');
      expect(SmartCategoryLogic.summary(SmartCategory(name: 'y')), 'No rules yet');
      expect(smartCategoriesSummary([c, SmartCategory(name: 'z', hidden: true)]), '1 smart');
    });
  });

  group('title page layout', () {
    test('defaults per kind', () {
      expect(TitlePageLayout.defaults(TitlePageKind.movies).barButtons.contains(TitleAction.trailer), isTrue);
      expect(TitlePageLayout.defaults(TitlePageKind.manga).barButtons.contains(TitleAction.trailer), isFalse);
    });

    test('the bar shows what applies, without Share at the top right, cut to the style', () {
      const layout = TitlePageLayout(
        barButtons: [TitleAction.library, TitleAction.share, TitleAction.tracking, TitleAction.webView, TitleAction.download],
        barStyle: TitleBarStyle.tiles,
      );
      final shown = layout.shownButtons({TitleAction.library, TitleAction.share, TitleAction.tracking, TitleAction.download});
      expect(shown, [TitleAction.library, TitleAction.tracking, TitleAction.download]);
      expect(layout.copyWith(topShare: false).shownButtons({TitleAction.share, TitleAction.library}), [TitleAction.library, TitleAction.share]);
    });

    test('labels beside up to three buttons', () {
      expect(TitlePageLayout.labelsBeside(3), isTrue);
      expect(TitlePageLayout.labelsBeside(4), isFalse);
    });

    test('menu arrangement keeps hidden and unknown entries in place', () {
      const layout = TitlePageLayout(menuOrder: ['c', 'a', 'gone'], menuHidden: ['b']);
      expect(layout.arranged(['a', 'b', 'c', 'd']), ['c', 'a', 'b', 'd']);
      expect(layout.menuItems(['a', 'b', 'c', 'd', 'download']), ['c', 'a', 'd']);
      expect(TitlePageLayout.merged(['a', 'b', 'c', 'd'], shown: ['a', 'c'], reordered: ['c', 'a']), ['c', 'b', 'a', 'd']);
    });

    test('actions not in the bar are pinned in the menu', () {
      final pinned = TitlePageLayout.pinned(inBar: [TitleAction.library], topShare: true);
      expect(pinned.contains(TitleAction.library), isFalse);
      expect(pinned.contains(TitleAction.share), isFalse);
      expect(pinned.contains(TitleAction.download), isTrue);
    });

    test('other title only when it differs', () {
      expect(TitlePageLayout.otherTitle(shown: 'Naruto', other: ' naruto ', enabled: true), isNull);
      expect(TitlePageLayout.otherTitle(shown: 'Naruto', other: 'ナルト', enabled: true), 'ナルト');
      expect(TitlePageLayout.otherTitle(shown: 'Naruto', other: 'ナルト', enabled: false), isNull);
      expect(TitlePageLayout.otherTitle(shown: 'a', other: '  ', enabled: true), isNull);
    });

    test('JSON round trip and leniency', () {
      const layout = TitlePageLayout(
        barStyle: TitleBarStyle.compact,
        iconColor: TitleIconColor.white,
        barButtons: [TitleAction.edit, TitleAction.library],
        topShare: false,
        menuHidden: ['x'],
        menuOrder: ['y', 'x'],
        showOtherTitle: false,
      );
      expect(TitlePageSettings.decode(TitlePageSettings.encode(layout), TitlePageKind.manga), layout);
      final lenient = TitlePageSettings.decode(
        '{"barStyle":"future","barButtons":["library","hologram"],"topShare":"yes"}',
        TitlePageKind.anime,
      );
      expect(lenient.barStyle, TitleBarStyle.connected);
      expect(lenient.barButtons, [TitleAction.library]);
      expect(lenient.topShare, isTrue);
      expect(TitlePageSettings.decode('', TitlePageKind.movies), TitlePageLayout.defaults(TitlePageKind.movies));
      expect(TitlePageSettings.decode('{{', TitlePageKind.movies), TitlePageLayout.defaults(TitlePageKind.movies));
    });

    test('keys', () {
      expect(TitlePageSettings.key(TitlePageKind.books).name, 'title_page_books');
      expect(identical(TitlePageSettings.key(TitlePageKind.books), TitlePageSettings.key(TitlePageKind.books)), isTrue);
      expect(TitlePageSettings.layoutKeys.length, 5);
    });
  });

  group('browse layout', () {
    const defaults = [
      BrowseSection.continueReading, BrowseSection.pinnedSources, BrowseSection.shelves, BrowseSection.allSources,
    ];

    test('ordered puts new shelves at the shelves slot', () {
      final result = BrowseLayoutLogic.ordered(
        stored: const [],
        available: ['continue', 'pinned_sources', 'source:1', 'source:2', 'all_sources'],
        defaults: defaults,
      );
      expect(result, ['continue', 'pinned_sources', 'source:1', 'source:2', 'all_sources']);
    });

    test('a stored order wins, unknown ids drop out and new ones follow their predecessor', () {
      final result = BrowseLayoutLogic.ordered(
        stored: const ['all_sources', 'gone', 'continue'],
        available: ['continue', 'pinned_sources', 'source:1', 'all_sources'],
        defaults: defaults,
      );
      expect(result.first, 'all_sources');
      expect(result.contains('gone'), isFalse);
      expect(result.indexOf('pinned_sources'), result.indexOf('continue') + 1);
      expect(result.length, 4);
    });

    test('visibility falls back to the default', () {
      const layout = BrowseLayout(visibility: {'continue': false});
      expect(BrowseLayoutLogic.isVisible('continue', layout, (_) => true), isFalse);
      expect(BrowseLayoutLogic.isVisible('pinned_sources', layout, (_) => true), isTrue);
      expect(
        BrowseLayoutLogic.visible(
          layout: layout,
          available: ['continue', 'all_sources'],
          defaults: defaults,
          defaultVisible: (_) => true,
        ),
        ['all_sources'],
      );
    });

    test('default manga shelves', () {
      expect(BrowseLayoutLogic.defaultMangaShelves(sources: [1, 2, 3, 4], pinned: {'3'}, lastUsed: 2), [3, 2]);
      expect(BrowseLayoutLogic.defaultMangaShelves(sources: [1, 2, 3, 4], pinned: {}, lastUsed: -1), [1, 2]);
      expect(BrowseLayoutLogic.defaultMangaShelves(sources: [1, 2, 3, 4], pinned: {'1', '2', '3'}, lastUsed: 4), [1, 2, 3]);
    });

    test('move, pin and prune', () {
      expect(BrowseLayoutLogic.move(['a', 'b', 'c'], 0, 2), ['b', 'a', 'c']);
      expect(BrowseLayoutLogic.togglePin('x', ['a']), ['a', 'x']);
      expect(BrowseLayoutLogic.togglePin('a', ['a', 'b']), ['b']);
      const layout = BrowseLayout(order: ['a', 'z'], visibility: {'a': true, 'z': false}, pinned: ['z'], latestShelves: {'z', 'a'});
      final pruned = BrowseLayoutLogic.pruned(layout, {'a'});
      expect(pruned.order, ['a']);
      expect(pruned.visibility, {'a': true});
      expect(pruned.pinned, isEmpty);
      expect(pruned.latestShelves, {'a'});
    });

    test('migrated renames and drops search', () {
      final layout = BrowseLayoutLogic.migrated(
        const BrowseLayout(order: ['search', 'airing_today', 'continue'], visibility: {'search': true, 'airing_today': false}),
      );
      expect(layout.order, ['schedule', 'continue']);
      expect(layout.visibility, {'schedule': false});
      expect(BrowseLayoutLogic.migrated(layout), layout);
    });

    test('JSON round trip and leniency', () {
      const layout = BrowseLayout(
        order: ['a'],
        visibility: {'a': false},
        coverSize: BrowseCoverSize.large,
        cardStyle: BrowseCardStyle.wide,
        showsHero: false,
        latestShelves: {'source:1'},
        pinned: ['2'],
      );
      expect(decodeBrowseLayout(_encode(layout)), layout);
      final lenient = decodeBrowseLayout('{"cover_size":"huge","card_style":"neon","hero":3}');
      expect(lenient.coverSize, BrowseCoverSize.regular);
      expect(lenient.cardStyle, BrowseCardStyle.coverTitle);
      expect(lenient.showsHero, isTrue);
      expect(decodeBrowseLayout(''), BrowseLayout.defaultLayout);
      expect(decodeBrowseLayout('['), BrowseLayout.defaultLayout);
    });

    test('section ids and titles', () {
      expect(BrowseSection.sourceShelf(5), 'source:5');
      expect(BrowseSection.sourceId('source:5'), 5);
      expect(BrowseSection.sourceId('trending'), isNull);
      expect(BrowseSection.fixed(LibraryMode.manga), ['continue', 'pinned_sources', 'all_sources']);
      expect(BrowseSection.title('all_sources', LibraryMode.moviesTV), 'All add-ons');
      expect(BrowseSection.title('continue', LibraryMode.anime), 'Continue watching');
    });
  });

  test('database id sanity', () {
    expect(CategoryRecord.defaultId, isNotNull);
  });
}

String _encode(BrowseLayout layout) => const JsonEncoderShim().encode(layout.toJson());

class JsonEncoderShim {
  const JsonEncoderShim();
  String encode(Object? value) => _json(value);
}

String _json(Object? v) {
  if (v is Map) return '{${v.entries.map((e) => '"${e.key}":${_json(e.value)}').join(',')}}';
  if (v is List) return '[${v.map(_json).join(',')}]';
  if (v is String) return '"$v"';
  return '$v';
}
