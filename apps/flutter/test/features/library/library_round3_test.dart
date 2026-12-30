import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart' show MediaKind;
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/library/library_providers.dart';
import 'package:yorin/features/library/title_aliases.dart';
import 'package:yorin/features/media_library/media_library_logic.dart';
import 'package:yorin/features/media_library/media_library_state.dart';

/// Round 3 of Library parity: iOS rebuilds the Library per mode (`RootView` `.id(mode)`), so its view state (the
/// selection, the search, the filter bar) starts over on a mode switch; the media grid shows "English titles".
void main() {
  Future<ProviderContainer> container() async {
    final store = SettingsStore(MemorySettingsBackend());
    final c = ProviderContainer(overrides: [settingsStoreProvider.overrideWithValue(AsyncData(store))]);
    addTearDown(c.dispose);
    // Keep the providers alive, as the screens watching them do.
    c.listen(librarySelectionProvider, (_, _) {});
    c.listen(mediaSelectionProvider, (_, _) {});
    c.listen(libraryQueryProvider, (_, _) {});
    c.listen(libraryFilterBarOpenProvider, (_, _) {});
    c.read(modeProvider);
    await Future<void>.delayed(Duration.zero);
    return c;
  }

  test('a Manga selection ends when the mode changes, so the tab bar comes back', () async {
    final c = await container();
    c.read(librarySelectionProvider.notifier).begin(3);
    expect(c.read(librarySelectionProvider).active, isTrue);
    c.read(modeProvider.notifier).select(LibraryMode.anime);
    expect(c.read(librarySelectionProvider).active, isFalse);
  });

  test('an Anime selection does not carry into Movies & TV', () async {
    final c = await container();
    c.read(modeProvider.notifier).select(LibraryMode.anime);
    c.read(mediaSelectionProvider.notifier).begin(7);
    expect(c.read(mediaSelectionProvider), {7});
    c.read(modeProvider.notifier).select(LibraryMode.moviesTV);
    expect(c.read(mediaSelectionProvider), isNull);
  });

  test('the search and the filter bar start over on a mode switch', () async {
    final c = await container();
    c.read(libraryQueryProvider.notifier).set('berserk');
    c.read(libraryFilterBarOpenProvider.notifier).toggle();
    expect(c.read(libraryFilterBarOpenProvider), isTrue);
    c.read(modeProvider.notifier).select(LibraryMode.anime);
    c.read(modeProvider.notifier).select(LibraryMode.manga);
    expect(c.read(libraryQueryProvider), '');
    // No filters on: the bar starts closed.
    expect(c.read(libraryFilterBarOpenProvider), isFalse);
  });

  test('"English titles" renames anime posters, not movies or shows', () {
    const aliases = TitleAliases(english: {'anime|shingeki no kyojin': 'Attack on Titan'}, englishOn: true);
    const anime = MediaLibraryItem(id: 1, title: 'Shingeki no Kyojin', kind: MediaKind.anime, seen: 2, total: 5);
    final shown = anime.withTitle(aliases.display(anime.title, kind: TitleKind.ofMedia(anime.kind)));
    expect(shown.title, 'Attack on Titan');
    expect(shown.id, 1);
    expect(shown.seen, 2);
    expect(shown.total, 5);
    const movie = MediaLibraryItem(id: 2, title: 'Shingeki no Kyojin', kind: MediaKind.movie);
    expect(identical(movie.withTitle(aliases.display(movie.title, kind: TitleKind.ofMedia(movie.kind))), movie), isTrue);
  });
}
