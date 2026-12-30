// Ported from iOS AppTests/LibraryInsightsTests.swift ("Fuzzy search").
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/features/library/fuzzy_search.dart';
import 'package:yorin/features/library/library_logic.dart';

double? score(String query, List<FuzzyField> fields) => FuzzySearch.score(FuzzyQuery(query), fields);
List<FuzzyField> title(String text) => [FuzzyField(text, 1)];

LibraryManga item(int id, String title, {String? author, String? genre}) => LibraryManga(
      manga: MangaRecord(id: id, source: 1, url: '/$id', title: title, author: author, genre: genre),
      unread: 0,
      read: 0,
      bookmarks: 0,
      totalChapters: 0,
      lastRead: 0,
      latestFetch: 0,
      categoryIds: const [],
    );

void main() {
  test('normalises case, accents and punctuation', () {
    expect(FuzzySearch.normalize('Pokémon: Adventures!'), 'pokemon adventures');
    expect(FuzzySearch.normalize("Don't  Toy—With Me, Miss Nagatoro"), 'dont toy with me miss nagatoro');
    expect(FuzzySearch.normalize('ＦＵＬＬ　Ｍｅｔａｌ'), 'full metal');
    expect(score('pokemon', title('Pokémon Adventures')), isNotNull);
    expect(score('Dont toy', title("Don't Toy With Me")), isNotNull);
    expect(score('kimetsu yaiba', title('Kimetsu no Yaiba!')), isNotNull);
  });

  test('tolerates typos', () {
    expect(score('berserl', title('Berserk')), isNotNull);
    expect(score('bersrek', title('Berserk')), isNotNull);
    expect(score('vinland saag', title('Vinland Saga')), isNotNull);
    expect(score('kimetzu', title('Kimetsu no Yaiba')), isNotNull);
    expect(score('bok', title('Berserk')), isNull);
    expect(score('blaster', title('Berserk')), isNull);
    expect(FuzzySearch.distance('berserk', 'bersekr'), 1);
    expect(FuzzySearch.distance('kitten', 'sitting'), 3);
    expect(FuzzySearch.distance('kitten', 'sitting', limit: 1), 2);
  });

  test('every word must match and exclusions still work', () {
    final fields = title('Blue Lock');
    expect(score('blue lock', fields), isNotNull);
    expect(score('blue piece', fields), isNull);
    expect(score('blue -lock', fields), isNull);
    expect(score('-piece', fields), isNotNull);
  });

  test('ranks exact, then prefix, then typos', () {
    final exact = score('one piece', title('One Piece'))!;
    final longer = score('one piece', title('One Piece Party'))!;
    final inside = score('piece', title('One Piece'))!;
    final typo = score('one peice', title('One Piece'))!;
    expect(exact >= longer, isTrue);
    expect(longer > typo, isTrue);
    expect(exact > inside, isTrue);
  });

  test('library search uses tracker titles and authors; genres need the word', () {
    final items = [
      item(1, 'Shingeki no Kyojin', author: 'Hajime Isayama'),
      item(2, 'Berserk', author: 'Kentaro Miura', genre: 'Action, Drama'),
      item(3, 'Blue Lock'),
    ];
    const context = LibraryContext(trackTitles: {1: ['Attack on Titan']});
    List<int> ids(String q) => [for (final m in LibraryLogic.filter(items, LibraryFilters(query: q), context)) m.id];
    expect(ids('atack titan'), [1]);
    expect(ids('isayma'), [1]);
    expect(ids('drama'), [2]);
    expect(ids('dramma'), isEmpty);
  });

  test('search results are ranked within groups', () {
    final items = [item(1, 'The Blue Period'), item(2, 'Blue Lock'), item(3, 'Bluelock Fanbook')];
    final group = LibraryGroup(LibraryLogic.defaultCategory, items);
    expect(LibraryLogic.ranked([group], 'blue lock', const LibraryContext()).first.items.first.id, 2);
    expect([for (final m in LibraryLogic.ranked([group], '', const LibraryContext()).first.items) m.id], [1, 2, 3]);
  });
}
