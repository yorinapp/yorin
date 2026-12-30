// Android's cover options (Mihon LibraryPreferences display_language_badge and display_continue_reading_button).
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/library/library_cells.dart';
import 'package:yorin/features/library/library_logic.dart' show LibraryContext;
import 'package:yorin/features/library/library_providers.dart';
import 'package:yorin/features/library/library_screen.dart';
import 'package:yorin/features/library/library_settings.dart';
import 'package:yorin/l10n/l10n.dart';

LibraryManga _item(int id, {int unread = 2}) => LibraryManga(
      manga: MangaRecord(id: id, source: 1, url: '/$id', title: 'T$id'),
      unread: unread,
      read: 0,
      bookmarks: 0,
      totalChapters: 3,
      lastRead: 0,
      latestFetch: 0,
      categoryIds: const [],
    );

Future<void> _pump(WidgetTester tester, TargetPlatform platform, Map<String, Object> stored, {List<LibraryManga>? items}) async {
  debugDefaultTargetPlatformOverride = platform;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  tester.view.physicalSize = const Size(430, 932);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final palette = AppTheme.tachiyomi.palette(dark: false);
  final backend = MemorySettingsBackend();
  final store = SettingsStore(backend);
  await store.set(LibrarySettingKeys.languageBadge, stored['lang'] == true);
  await store.set(LibrarySettingKeys.continueButton, stored['continue'] == true);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWithValue(AsyncData(store)),
        libraryProvider.overrideWith((ref) => Stream.value(items ?? [_item(1), _item(2, unread: 0)])),
        categoriesProvider.overrideWith((ref) => Stream.value(const <CategoryRecord>[])),
        libraryContextProvider.overrideWith((ref) => const LibraryContext(sourceLanguages: {1: 'ja'})),
      ],
      child: YorinTheme(
        palette: palette,
        dark: false,
        child: CupertinoApp(
          theme: cupertinoTheme(palette, dark: false),
          localizationsDelegates: l10nDelegates,
          supportedLocales: l10nLocales,
          home: const LibraryScreen(),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  test('the two keys are Android\'s own preference names and stay on the device', () {
    expect(LibrarySettingKeys.languageBadge.name, 'display_language_badge');
    expect(LibrarySettingKeys.continueButton.name, 'display_continue_reading_button');
    expect(LibrarySettingKeys.languageBadge.synced, isFalse);
    expect(LibrarySettingKeys.continueButton.synced, isFalse);
    expect(const LibrarySettings().languageBadge, isFalse);
    expect(const LibrarySettings().continueButton, isFalse);
  });

  test('a language shows as its uppercase code on the cover and in what VoiceOver reads', () {
    const data = CoverBadgeData(language: 'ja');
    expect(data.isEmpty, isFalse);
    expect(data.spokenLabel('Berserk'), contains('JA'));
    expect(const CoverBadgeData().isEmpty, isTrue);
  });

  testWidgets('Android with both switched on: the language on covers and a continue button on series with unread chapters', (tester) async {
    await _pump(tester, TargetPlatform.android, {'lang': true, 'continue': true});
    expect(find.text('JA'), findsWidgets);
    // Only the series with unread chapters has the button.
    expect(find.byType(ContinueReadingButton), findsOneWidget);
  });

  testWidgets('Android with both off shows neither', (tester) async {
    await _pump(tester, TargetPlatform.android, {});
    expect(find.text('JA'), findsNothing);
    expect(find.byType(ContinueReadingButton), findsNothing);
  });

  testWidgets('iPhone ignores them even when the preference is on', (tester) async {
    await _pump(tester, TargetPlatform.iOS, {'lang': true, 'continue': true});
    expect(find.text('JA'), findsNothing);
    expect(find.byType(ContinueReadingButton), findsNothing);
  });
}
