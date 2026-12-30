import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/sources/sources_catalog.dart';
import 'package:yorin/features/sources/sources_logic.dart';

CatalogEntry entry(String id, String name, String lang, String repo,
        {bool installed = false, bool update = false, bool runnable = true}) =>
    CatalogEntry(
      id: 'js:$id',
      runtime: CatalogRuntime.js,
      pkg: id,
      name: name,
      lang: lang,
      versionName: '1.0',
      repository: repo,
      tabs: const {SourcesTab.manga},
      installed: installed,
      hasUpdate: update,
      runnable: runnable,
    );

void main() {
  final entries = [
    entry('a', 'Moonlit', 'en', 'https://one/index.json'),
    entry('b', 'Kumo', 'ja', 'https://one/index.json'),
    entry('c', 'Tidewater', 'en', 'https://two/index.json'),
    entry('d', 'Installed', 'en', 'https://one/index.json', installed: true),
    entry('e', 'Too new', 'en', 'https://one/index.json', runnable: false),
    entry('f', 'Multi', 'multi', 'https://one/index.json'),
  ];
  const repos = [
    RepoItem(url: 'https://two/index.json', name: 'Two', runtime: CatalogRuntime.js),
    RepoItem(url: 'https://one/index.json', name: 'One', runtime: CatalogRuntime.js),
  ];

  test('multi and all always pass; no language chosen means no filter', () {
    expect(SourcesLogic.languageKey('Multi'), 'all');
    expect(SourcesLogic.languageKey(''), 'all');
    expect(SourcesLogic.isInLanguages('multi', {'en'}), isTrue);
    expect(SourcesLogic.isInLanguages('fr', {'all', 'en'}), isFalse);
    expect(SourcesLogic.isInLanguages('fr', {}), isTrue);
  });

  test('get more: a card per repository in the order of the repositories, in your languages, without installed or unrunnable', () {
    final cards = SourcesLogic.getMore(entries, repos: repos, tab: SourcesTab.manga, languages: {'en', 'all'});
    expect(cards.map((c) => c.name), ['Two', 'One']);
    expect(cards[0].ids, ['js:c']);
    // Every source of a card A to Z, as iOS SourcesLogic.Card: Moonlit before Multi.
    expect(cards[1].ids, ['js:a', 'js:f']);
    expect(cards[1].languages, ['all', 'en']);
  });

  test('get more: the search narrows the cards', () {
    final cards = SourcesLogic.getMore(entries, repos: repos, tab: SourcesTab.manga, languages: {'en', 'all', 'ja'}, query: 'kumo');
    expect(cards.single.ids, ['js:b']);
  });

  test('lines and summaries', () {
    expect(SourcesLogic.cardLine(12, ['en', 'ja']), '12 not installed · English, Japanese');
    expect(SourcesLogic.cardLine(3, []), '3 not installed');
    expect(SourcesLogic.installAllTitle(12, {'en'}), 'Install all English (12)');
    expect(SourcesLogic.installAllTitle(12, {'en', 'ja'}), 'Install all in your languages (12)');
    expect(SourcesLogic.updatesLine(1), '1 update');
    expect(SourcesLogic.updatesLine(2), '2 updates');
    expect(SourcesLogic.summary([(5, 'source'), (2, 'add-on')]), '5 sources and 2 add-ons');
    expect(SourcesLogic.summary([(0, 'source'), (1, 'add-on')]), '1 add-on');
    expect(SourcesLogic.summary([(0, 'source')]), isNull);
  });

  test('a repository page lists updates first, then installed, and the missing ones in your languages', () {
    final list = [
      entry('x', 'Zed', 'en', 'r', installed: true),
      entry('y', 'Alpha', 'en', 'r', installed: true, update: true),
      entry('z', 'Beta', 'ja', 'r'),
      entry('w', 'Gamma', 'en', 'r'),
    ];
    final lists = SourcesLogic.lists(list, languages: {'en'});
    expect(lists.installed.map((e) => e.pkg), ['y', 'x']);
    expect(lists.updates.map((e) => e.pkg), ['y']);
    expect(lists.notInstalled.map((e) => e.pkg), ['w']);
    final progress = SourcesLogic.progress(list);
    expect((progress.installed, progress.total, progress.updates), (2, 4, 1));
    expect(SourcesLogic.installedLine(progress), '2 of 4 installed');
  });

  test('LNReader language names count as their codes', () {
    expect(SourcesLogic.isInLanguages('English', {'all', 'en'}), isTrue);
    expect(SourcesLogic.isInLanguages('\u200eالعربية', {'ar'}), isTrue);
    expect(SourcesLogic.isInLanguages('Português', {'pt'}), isTrue);
    expect(SourcesLogic.isInLanguages('日本語', {'en'}), isFalse);
    expect(SourcesLogic.isInLanguages('Multi', {'all'}), isTrue);
    expect(SourcesLogic.isInLanguages('en', {'en'}), isTrue);
  });
}
