// The Anime and Movies & TV library bar: no trailing buttons while the library is empty, so the shell draws no empty
// glass pill at the top right (iOS `MediaLibraryView` shows nothing there until titles exist).
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/media_library/media_library.dart';

MediaLibraryItem _item(int id) =>
    MediaLibraryItem(id: id, title: 'T$id', seen: 0, unseen: 0, total: 0, status: 0, kind: MediaKind.anime);

Future<List<Widget>> _actions(WidgetTester tester, MediaLibraryData data) async {
  final container = ProviderContainer(overrides: [
    settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
    mediaLibraryDataProvider(LibraryMode.anime).overrideWithValue(data),
  ]);
  addTearDown(container.dispose);
  late List<Widget> actions;
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: Consumer(builder: (context, ref, _) {
      actions = mediaLibraryActionsFor(LibraryMode.anime)(context, ref);
      return const SizedBox();
    }),
  ));
  return actions;
}

void main() {
  testWidgets('an empty media library has no bar buttons', (tester) async {
    expect(await _actions(tester, const MediaLibraryData(loaded: true)), isEmpty);
  });

  testWidgets('a media library with titles has the options button', (tester) async {
    final actions = await _actions(tester, MediaLibraryData(loaded: true, items: [_item(1)]));
    expect(actions.single, isA<MediaLibraryBarActions>());
  });
}
