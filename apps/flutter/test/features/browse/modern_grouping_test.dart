import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/sources/source_rows.dart';
import 'package:yorin/features/browse/modern_shelves.dart' show SourceTileItem;
import 'package:yorin/features/settings/browse_layout.dart' show BrowseLayout, BrowseSection;
import 'package:yorin/features/sources/source_group_rows.dart' show shelfAnchor;

void main() {
  final row = SourceGroupRow.make<int>([11, 10], idOf: (s) => s, nameOf: (_) => 'Moonlit', langOf: (s) => s == 10 ? 'en' : 'ja', languages: ['ja', 'en']).single;

  test('a shelf keeps its id when the language changes', () {
    expect(shelfAnchor(row, const BrowseLayout()), 10);
    expect(shelfAnchor(row, BrowseLayout(visibility: {BrowseSection.sourceShelf(11): false})), 11);
  });

  test('a grouped tile opens the language a chip picks', () {
    const tile = SourceTileItem(id: '11', name: 'Moonlit', lang: 'ja', byLanguage: {'ja': '11', 'en': '10'});
    expect(tile.languages, ['ja', 'en']);
    expect(tile.inLanguage('en')!.id, '10');
    expect(tile.inLanguage('fr'), isNull);
  });
}
