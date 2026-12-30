// Browse parity rules ported from iOS: source settings (JS and Mihon), filter types from the extension host, source
// websites, and Manage sources' removal rules.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/browse/filter_sheet.dart';
import 'package:yorin/features/browse/source_preferences.dart';
import 'package:yorin/features/sources/manage_sources_logic.dart';
import 'package:yorin/sources/manga_source.dart';

import '../harness.dart';

class _SiteSource extends FlakySource implements WebsiteSource {
  _SiteSource(this.baseUrl);
  @override
  final String? baseUrl;
}

void main() {
  group('JS source preferences', () {
    test('parses each type and drops unknown or malformed ones', () {
      final prefs = JsSourcePref.parseAll([
        {'type': 'toggle', 'key': 'nsfw', 'title': 'Show NSFW', 'default': false},
        {
          'type': 'list',
          'key': 'quality',
          'title': 'Quality',
          'default': 'hd',
          'entries': [
            {'title': 'HD', 'value': 'hd'},
            {'title': 'SD', 'value': 'sd'},
          ],
        },
        {'type': 'multiselect', 'key': 'langs', 'title': 'Languages', 'default': ['en'], 'entries': []},
        {'type': 'text', 'key': 'domain', 'title': 'Domain', 'default': 'a.org'},
        {'type': 'slider', 'key': 'x', 'title': 'X', 'default': 1},
        {'type': 'toggle', 'key': 'bad', 'title': 'Bad', 'default': 'yes'},
      ]);
      expect(prefs.map((p) => p.runtimeType), [JsTogglePref, JsListPref, JsMultiPref, JsTextPref]);
      expect(prefs.where((p) => p.fitsInlineRow).map((p) => p.key), ['nsfw', 'quality']);
      expect((prefs[1] as JsListPref).entries.map((e) => e.title), ['HD', 'SD']);
    });

    test('reads the stored value, else the default', () {
      const toggle = JsTogglePref('k', 'T', '', true);
      expect(toggle.read(null), isTrue);
      expect(toggle.read(false), isFalse);
      const multi = JsMultiPref('m', 'M', '', [], {'en'});
      expect(multi.read(['fr', 'de']), {'fr', 'de'});
      expect(multi.read('junk'), {'en'});
    });
  });

  group('Mihon preferences', () {
    test('parses the host screen, hides invisible ones, keeps rejected keys', () {
      final parsed = parseMihonPreferences({
        'preferences': [
          {'type': 'switch', 'key': 'a', 'title': 'A', 'value': true},
          {'type': 'list', 'key': 'b', 'title': 'B', 'summary': 'Now: %s', 'entries': ['One', 'Two'], 'entryValues': ['1', '2'], 'value': '2'},
          {'type': 'checkBox', 'key': 'hidden', 'title': 'H', 'visible': false},
          {
            'type': 'category',
            'key': 'c',
            'title': 'Group',
            'preferences': [
              {'type': 'multiSelectList', 'key': 'd', 'title': 'D', 'entries': ['X', 'Y'], 'entryValues': ['x', 'y'], 'values': ['y']},
              {'type': 'editText', 'key': 'e', 'title': 'E', 'value': ''},
            ],
          },
        ],
        'rejected': ['b'],
      });
      expect(parsed.screen.map((p) => p.key), ['a', 'b', 'c']);
      expect(parsed.rejected, ['b']);
      expect(parsed.screen[1].detail, 'Now: Two');
      final children = (parsed.screen[2].kind as MihonCategory).children;
      expect(children[0].detail, 'Y');
      expect(children[1].detail, isNull);
      expect(parsed.screen[0].kind, isA<MihonToggle>().having((k) => k.on, 'on', isTrue));
    });
  });

  test('filter types from the Mihon host map to the sheet kinds', () {
    expect(filterKind('checkbox'), 'CheckBox');
    expect(filterKind('tristate'), 'TriState');
    expect(filterKind('group'), 'Group');
    expect(filterKind('Select'), 'Select');
    expect(filterKind(3), isNull);
  });

  group('source websites', () {
    test('only http(s) sites with a host count', () {
      expect(sourceWebsite(_SiteSource('https://example.org')), Uri.parse('https://example.org'));
      expect(sourceWebsite(_SiteSource('  ')), isNull);
      expect(sourceWebsite(_SiteSource('ftp://example.org')), isNull);
      expect(sourceWebsite(FlakySource()), isNull);
      expect(sourceWebsite(null), isNull);
    });

    test('a title page joins a relative URL to the site and keeps an absolute one', () {
      final source = _SiteSource('https://example.org');
      expect(mangaWebUrl(source, '/manga/1'), Uri.parse('https://example.org/manga/1'));
      expect(mangaWebUrl(source, 'demo1'), Uri.parse('https://example.org/demo1'));
      expect(mangaWebUrl(source, 'https://other.org/m'), Uri.parse('https://other.org/m'));
      expect(mangaWebUrl(FlakySource(), '/manga/1'), isNull);
    });
  });

  group('Manage sources', () {
    const repo = ManagedSourceItem(
      kind: ManagedMangaRepository('https://repo.example/index.min.json'),
      section: ManagedSection.repositories,
      title: 'Keiyoushi',
    );
    const a = ManagedSourceItem(
      kind: ManagedPackage('a'),
      section: ManagedSection.sources,
      title: 'Alpha',
      repository: 'HTTP://repo.example/index.min.json/',
      sourceIds: [1],
    );
    const b = ManagedSourceItem(kind: ManagedPackage('b'), section: ManagedSection.sources, title: 'Beta', sourceIds: [2]);
    const items = [repo, a, b];

    test('repository addresses compare loosely', () {
      expect(ManageSourcesLogic.sameRepository('http://Repo.example/x/', 'https://repo.example/x'), isTrue);
      expect(ManageSourcesLogic.repositoryLabel('https://www.repo.example/a'), 'repo.example');
    });

    test('removing a repository can take its sources, sources first', () {
      expect(ManageSourcesLogic.extraSources([repo], items), [a]);
      expect(ManageSourcesLogic.removal([repo], items, includeSources: true), [a, repo]);
      expect(ManageSourcesLogic.removal([repo], items, includeSources: false), [repo]);
    });

    test('the confirmation counts library titles and offers migration for manga', () {
      final message = ManageSourcesLogic.message([repo], items, {1: 3}, manga: true);
      expect(message, contains('Also remove its installed sources (Alpha)?'));
      expect(message, contains('3 titles in your library use these. They stay in your library and can be migrated'));
      expect(ManageSourcesLogic.migrationSource(repo, items, {1: 3}), 1);
      expect(ManageSourcesLogic.message([b], items, const {}, manga: true), "This can't be undone, but you can add it again later.");
    });

    test('groups by repository name, then loose sources', () {
      final groups = ManageSourcesLogic.repositoryGroups([a, b], [repo]);
      expect(groups.map((g) => g.title), ['Keiyoushi', 'Other sources']);
      expect(ManageSourcesLogic.startsCollapsed(13, searching: false), isTrue);
      expect(ManageSourcesLogic.startsCollapsed(13, searching: true), isFalse);
    });
  });
}
