// Android's default chapter settings: "Set as default" (also for the whole library) and "Reset", and a title stored
// for the first time starting with them.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/details/chapter_defaults.dart';
import 'package:yorin/features/details/details_database.dart';
import 'package:yorin/features/details/details_model.dart';
import 'package:yorin/features/details/details_providers.dart';
import 'package:yorin/sources/demo/demo_source.dart';
import 'package:yorin/sources/manga_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late YorinDatabase db;
  late SettingsStore store;
  late ProviderContainer container;
  final key = MangaKey(DemoSource.sourceId, const SourceManga(url: '/manga/3', title: 'Three'));
  final custom = const ChapterFlags(0).withSortDescending(false).withUnreadFilter(TriFilter.only).withDisplayNumber(true);

  setUp(() {
    db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    store = SettingsStore(MemorySettingsBackend());
    container = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWith((ref) async => db),
      sourcesProvider.overrideWith((ref) => [DemoSource()]),
      settingsStoreProvider.overrideWithValue(AsyncData(store)),
    ]);
    addTearDown(container.dispose);
  });

  Future<DetailsState> loaded() async {
    final sub = container.listen(detailsModelProvider(key), (_, _) {});
    addTearDown(sub.close);
    for (var i = 0; i < 200; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final state = container.read(detailsModelProvider(key));
      if (state.allChapters.isNotEmpty && !state.refreshing) return state;
    }
    return container.read(detailsModelProvider(key));
  }

  test('the defaults are stored in Android\'s own preference names, as raw flag bits', () async {
    expect(ChapterDefaults.unread.name, 'default_chapter_filter_by_read');
    expect(ChapterDefaults.downloaded.name, 'default_chapter_filter_by_downloaded');
    expect(ChapterDefaults.bookmarked.name, 'default_chapter_filter_by_bookmarked');
    expect(ChapterDefaults.sorting.name, 'default_chapter_sort_by_source_or_number');
    expect(ChapterDefaults.display.name, 'default_chapter_display_by_name_or_number');
    expect(ChapterDefaults.ascending.name, 'default_chapter_sort_by_ascending_or_descending');
    expect(ChapterDefaults.read(store), 0);
    await ChapterDefaults.write(store, custom);
    expect(store.get(ChapterDefaults.unread), 0x02);
    expect(store.get(ChapterDefaults.ascending), 1);
    expect(ChapterFlags(ChapterDefaults.read(store)), custom);
    // A series keeps the bits that are not the defaults' (its own sort mark).
    final withMark = ChapterFlags.sortLocalBit | ChapterFlags.bookmarkedMask;
    expect(ChapterDefaults.apply(withMark, ChapterDefaults.read(store)) & ChapterFlags.sortLocalBit, ChapterFlags.sortLocalBit);
    expect(ChapterDefaults.apply(withMark, ChapterDefaults.read(store)) & ChapterFlags.bookmarkedMask, 0);
  });

  test('a title stored for the first time starts with the saved defaults, an older one keeps its own', () async {
    await ChapterDefaults.write(store, custom);
    final first = await loaded();
    expect(first.flags.sortDescending, isFalse);
    expect(first.flags.unreadFilter, TriFilter.only);
    expect(first.flags.displayNumber, isTrue);

    final model = container.read(detailsModelProvider(key).notifier);
    model.setFlags(const ChapterFlags(0));
    await ChapterDefaults.write(store, const ChapterFlags(0).withSortDescending(false));
    container.invalidate(detailsModelProvider(key));
    final again = await loaded();
    expect(again.flags.unreadFilter, TriFilter.all, reason: 'it was stored already');
  });

  test('Set as default saves this title\'s settings; for the library it also gives them to every series', () async {
    await loaded();
    final model = container.read(detailsModelProvider(key).notifier);
    model.setFlags(custom);
    final other = MangaRepository(db).save(MangaRecord(
      source: 1,
      url: '/other',
      title: 'Other',
      favorite: true,
      chapterFlags: ChapterFlags.sortLocalBit | ChapterFlags.bookmarkedMask,
    ));
    await model.setFlagsAsDefault(applyToLibrary: false);
    expect(ChapterFlags(ChapterDefaults.read(store)), custom);
    expect(MangaRepository(db).byId(other.id!)!.chapterFlags, other.chapterFlags, reason: 'only the library switch touches others');

    await model.setFlagsAsDefault(applyToLibrary: true);
    final updated = MangaRepository(db).byId(other.id!)!.chapterFlags;
    expect(ChapterFlags(updated).unreadFilter, TriFilter.only);
    expect(ChapterFlags(updated).sortDescending, isFalse);
    expect(ChapterFlags(updated).bookmarkedFilter, TriFilter.all);
    expect(updated & ChapterFlags.sortLocalBit, ChapterFlags.sortLocalBit);
  });

  test('Reset gives this title the defaults back', () async {
    await loaded();
    final model = container.read(detailsModelProvider(key).notifier);
    await ChapterDefaults.write(store, const ChapterFlags(0).withBookmarkedFilter(TriFilter.only));
    model.setFlags(custom);
    model.resetFlagsToDefault();
    final flags = container.read(detailsModelProvider(key)).flags;
    expect(flags.bookmarkedFilter, TriFilter.only);
    expect(flags.unreadFilter, TriFilter.all);
    expect(flags.sortDescending, isTrue);
    expect(flags.displayNumber, isFalse);
  });
}
