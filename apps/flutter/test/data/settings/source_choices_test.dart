// Pinned and hidden sources of every kind are the shared lists: books' old hidden key and the Modern layouts' media
// pins move into them once (iOS `adoptLegacySourceChoicesOnce`).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/data/settings/source_choices.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/novels/browse/novel_hub.dart' show NovelStateKeys;
import 'package:yorin/features/settings/browse_layout.dart';

void main() {
  test('book sources hidden before join the shared hidden list, once', () async {
    final store = SettingsStore(MemorySettingsBackend());
    await store.set(SettingKeys.hiddenSources, ['11']);
    await store.set(NovelStateKeys.hidden, ['11', '22', 'junk']);
    expect(await adoptLegacySourceChoices(store), {'22'});
    expect(store.get(SettingKeys.hiddenSources), ['11', '22']);
    expect(store.isSet(NovelStateKeys.hidden), isFalse);
    // A second run (the importers may write the old key again) only adds what is new.
    await store.set(NovelStateKeys.hidden, ['33']);
    expect(await adoptLegacySourceChoices(store), {'33'});
    expect(store.get(SettingKeys.hiddenSources), ['11', '22', '33']);
    expect(await adoptLegacySourceChoices(store), isEmpty);
  });

  test('media pins in the Modern layouts move to the shared pinned list and the layouts are emptied', () async {
    final store = SettingsStore(MemorySettingsBackend());
    await store.set(SettingKeys.pinnedSources, ['7']);
    final key = BrowseLayoutKeys.layout(LibraryMode.anime);
    await store.set(key, jsonEncode(BrowseLayout.defaultLayout.copyWith(pinned: const ['9', '7']).toJson()));
    final tv = BrowseLayoutKeys.layout(LibraryMode.moviesTV);
    await store.set(tv, jsonEncode(BrowseLayout.defaultLayout.copyWith(pinned: const ['addon.a']).toJson()));
    expect(await adoptLegacySourceChoices(store), {'9', 'addon.a'});
    expect(store.get(SettingKeys.pinnedSources), ['7', '9', 'addon.a']);
    expect(decodeBrowseLayout(store.get(key)).pinned, isEmpty);
    expect(decodeBrowseLayout(store.get(tv)).pinned, isEmpty);
  });

  test('nothing to move leaves the settings alone', () async {
    final store = SettingsStore(MemorySettingsBackend());
    expect(await adoptLegacySourceChoices(store), isEmpty);
    expect(store.isSet(SettingKeys.pinnedSources), isFalse);
    expect(store.isSet(SettingKeys.hiddenSources), isFalse);
  });
}
