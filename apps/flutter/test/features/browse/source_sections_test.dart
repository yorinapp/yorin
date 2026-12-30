import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/domain/sources/source_rows.dart';
import 'package:yorin/features/browse/source_sections.dart';
import 'package:yorin/sources/manga_source.dart';
import 'package:yorin/sources/runtime/suwayomi/suwayomi_client.dart';

class _Source implements MangaSource {
  _Source(this.id, this.name, this.lang, this.kind);
  @override
  final int id;
  @override
  final String name;
  @override
  final String lang;
  @override
  final SourceKind kind;
  @override
  bool get supportsLatest => true;
  @override
  Map<String, String> get headers => const {};
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  browseSectionTests();
  final sources = <MangaSource>[
    _Source(1, 'Zeta', 'en', SourceKind.mihon),
    _Source(2, 'alpha', 'en', SourceKind.mihon),
    _Source(3, 'Kumo', 'ja', SourceKind.js),
    _Source(4, 'Multi JS', 'all', SourceKind.js),
    _Source(5, 'Local', 'other', SourceKind.builtIn),
    _Source(6, 'Server Comics', 'fr', SourceKind.yorinServer),
    _Source(7, 'Demo', 'en', SourceKind.demo),
  ];

  test('servers first, then the plain-language group (built in, Mihon), then Our sources, each by language', () {
    final sections = makeSourceSections(sources);
    // iOS SourceSections.make: sources that are neither JS nor Aidoku go under the language alone, first.
    expect(sections.map((s) => s.title), [
      'Yorin server · Suwayomi · 1',
      'English',
      'Other',
      'Our sources · Multi',
      'Our sources · Japanese',
    ]);
    expect(sections[1].sources.map((s) => s.name), ['alpha', 'Demo', 'Zeta']);
  });

  test('the query filters by name, case-insensitively', () {
    final sections = makeSourceSections(sources, query: 'KUM');
    expect(sections, hasLength(1));
    expect(sections.single.sources.single.name, 'Kumo');
    expect(makeSourceSections(sources, query: 'nothing'), isEmpty);
  });

  test('row subtitles name the language and runtime', () {
    // iOS `LocalExtensionSource.runtimeName`.
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(sourceSubtitle(sources[0]), 'English · Mihon on this iPhone');
    debugDefaultTargetPlatformOverride = null;
    expect(sourceSubtitle(sources[0]), 'English · Mihon on this device');
    expect(sourceSubtitle(sources[2]), 'Japanese · JS');
    expect(sourceSubtitle(sources[4]), 'Other');
    expect(languageName('pt-BR'), 'Portuguese (Brazil)');
    expect(languageName('es-ES'), 'Spanish (Spain)');
    expect(languageName('xx'), 'xx');
    expect(sortedLanguages(['ja', 'all', 'en']), ['all', 'en', 'ja']);
  });

  test('unused members of the fake are never called', () {
    expect(() => (sources.first as dynamic).popular(1), throwsUnimplementedError);
    expect(MangasPage(const [], hasNextPage: false).mangas, isEmpty);
  });
}

/// The rows of [sources] as the Browse tab makes them.
List<SourceGroupRow<MangaSource>> rowsOf(List<MangaSource> sources, {Set<String> hidden = const {}, List<String> languages = const []}) =>
    SourceGroupRow.make<MangaSource>(sources, idOf: (s) => s.id, nameOf: (s) => s.name, langOf: (s) => s.lang, hidden: hidden, languages: languages);

void browseSectionTests() {
  group('makeBrowseSections (Browse tab)', () {
    final all = <MangaSource>[
      _Source(1, 'Zeta', 'en', SourceKind.mihon),
      _Source(2, 'alpha', 'en', SourceKind.js),
      _Source(3, 'Kumo', 'ja', SourceKind.js),
      _Source(4, 'Hidden One', 'en', SourceKind.js),
      _Source(5, 'Server Comics', 'fr', SourceKind.yorinServer),
    ];
    List<String> names(BrowseSection<MangaSource> section) => [for (final r in section.rows) r.name];

    test('last used and pinned come first and are not repeated below', () {
      final sections = makeBrowseSections(rowsOf(all, hidden: {'4'}, languages: ['en', 'ja', 'fr']), pinned: {'3'}, lastUsed: 2);
      expect(sections.map((s) => s.title), ['Last used', 'Pinned', 'Yorin server · Suwayomi · 1', 'Installed · 1']);
      expect(sections[0].rows.single.openId, 2);
      expect(sections[1].rows.single.openId, 3);
    });

    test('languages that are off hide their sources', () {
      final sections = makeBrowseSections(rowsOf(all, languages: ['en']));
      expect(sections.map(names), [
        ['alpha', 'Hidden One', 'Zeta'],
      ]);
    });

    test('a source in several languages is one row, pinned when any of them is', () {
      final rows = rowsOf([_Source(10, 'Moonlit', 'en', SourceKind.js), _Source(11, 'Moonlit (JA)', 'ja', SourceKind.js)], languages: ['ja', 'en']);
      expect(rows.single.ids, [11, 10]);
      expect(rows.single.openId, 11);
      expect(rows.single.isPinned({'10'}), isTrue);
    });

    test('each Suwayomi server gets its own section, titled by its name', () {
      final client = SuwayomiClient(base: 'http://mac.local:4567');
      SuwayomiSource server(int serverId, String serverName, String id, String name) => SuwayomiSource(
            serverId: serverId,
            serverName: serverName,
            info: SuwayomiSourceInfo(id: id, name: name, lang: 'ja', displayName: name),
            client: client,
          );
      final sections = makeBrowseSections(rowsOf(<MangaSource>[server(1, 'Mac', '1', 'Zebra'), server(2, 'NAS', '2', 'Beta'), server(1, 'Mac', '3', 'Alpha')]));
      expect(sections.map((s) => s.title), ['Mac · Suwayomi · 2', 'NAS · Suwayomi · 1']);
      expect(names(sections.first), ['Alpha', 'Zebra']);
    });
  });
}
