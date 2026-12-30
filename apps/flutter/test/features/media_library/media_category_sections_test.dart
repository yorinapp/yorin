// Anime and Movies & TV: one category list, each category in a library or in both (ported from iOS
// `MediaCategorySectionsTests`, plus the editor and the library's data).
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/domain/library_pins.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/media_library/media_library_logic.dart';
import 'package:yorin/features/media_library/media_library_state.dart';

MediaCategoryRecord _category(int id, String name, String? section) =>
    MediaCategoryRecord(id: id, name: name, order: id, syncUuid: 'u$id', section: MediaCategorySection.parse(section));

void main() {
  final list = [
    _category(1, 'Watching', null),
    _category(2, 'Seasonal', 'anime'),
    _category(3, 'Films', 'movies'),
    _category(4, 'Favourites', 'bogus'),
  ];

  test('each library shows its own and the shared categories', () {
    List<String> names(MediaCategorySection? s) => [for (final c in mediaCategoriesShownIn(list, s)) c.name];
    expect(names(MediaCategorySection.anime), ['Watching', 'Seasonal', 'Favourites']);
    expect(names(MediaCategorySection.movies), ['Watching', 'Films', 'Favourites']);
    expect(names(null), hasLength(4));
  });

  test('modes and kinds pick their section', () {
    expect(mediaSectionOf(LibraryMode.anime), MediaCategorySection.anime);
    expect(mediaSectionOf(LibraryMode.moviesTV), MediaCategorySection.movies);
    expect(mediaSectionOf(LibraryMode.manga), isNull);
    expect(mediaSectionOfKind(MediaKind.anime), MediaCategorySection.anime);
    expect(mediaSectionOfKind(MediaKind.movie), MediaCategorySection.movies);
    expect(mediaSectionOfKind(MediaKind.tv), MediaCategorySection.movies);
  });

  test('reordering the shown categories keeps the others in place', () {
    // Shown: 1, 2, 4 (3 belongs to the other library); 4 moves to the front.
    expect(MediaCategorySection.mergedOrder(all: [1, 2, 3, 4], shown: [1, 2, 4], reorderedShown: [4, 1, 2]), [4, 1, 3, 2]);
  });

  test('tabs only for the library categories', () {
    final items = [
      const MediaLibraryItem(id: 1, title: 'A', categoryIds: [2]),
      const MediaLibraryItem(id: 2, title: 'B', categoryIds: [3]),
    ];
    final tabs = MediaLibraryGrouping.tabs(mediaCategoriesShownIn(list, MediaCategorySection.anime), items);
    expect([for (final t in tabs) t.name], ['Watching', 'Seasonal', 'Favourites']);
    expect([for (final i in tabs.firstWhere((t) => t.name == 'Seasonal').items) i.id], [1]);
  });
}
