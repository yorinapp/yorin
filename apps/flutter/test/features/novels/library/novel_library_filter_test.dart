import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/novel_records.dart';
import 'package:yorin/features/novels/library/novel_library_screen.dart';

void main() {
  test('filter toggles', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(novelLibraryFilterProvider.notifier);
    expect(container.read(novelLibraryFilterProvider).isActive, isFalse);

    notifier.toggleKind(NovelKind.book);
    expect(container.read(novelLibraryFilterProvider).kinds, {NovelKind.book});
    notifier.toggleKind(NovelKind.book);
    expect(container.read(novelLibraryFilterProvider).kinds, isEmpty);

    notifier.toggleUnread();
    notifier.toggleCategory(3);
    expect(container.read(novelLibraryFilterProvider).categoryId, 3);
    notifier.toggleCategory(3);
    expect(container.read(novelLibraryFilterProvider).categoryId, isNull);
    notifier.setQuery('dune');
    expect(container.read(novelLibraryFilterProvider).query, 'dune');
    notifier.clear();
    expect(container.read(novelLibraryFilterProvider).isActive, isFalse);
  });
}
