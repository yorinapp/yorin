/// Pinned and hidden sources of every kind (manga, anime, movies and TV add-ons, books) are the shared, synced
/// `pinned_catalogues` and `hidden_catalogues` lists (iOS `AppPreferences.adoptLegacySourceChoicesOnce`).
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/novels/browse/novel_hub.dart' show NovelStateKeys;
import '../../features/settings/browse_layout.dart' show BrowseLayoutKeys, decodeBrowseLayout;
import '../../features/library/library_modes.dart' show LibraryMode;
import 'setting_keys.dart';
import 'settings_providers.dart';
import 'settings_store.dart';

/// Books used to keep their hidden sources in `novels_hidden_sources`, and Modern Browse its media pins in the mode
/// layouts, on this device only (the iOS and Android importers still write both). Moves them into the shared
/// `hidden_catalogues` and `pinned_catalogues` so every kind pins and hides the same way and the choice syncs; then
/// forgets the old values. Safe to run again: it only ever adds ids and clears what it moved.
///
/// Returns the ids moved.
Future<Set<String>> adoptLegacySourceChoices(SettingsStore store) async {
  final moved = <String>{};
  // Media pins used to live in each mode's Modern Browse layout (`pinned`), on this device only.
  final layoutPins = <String>[];
  for (final mode in LibraryMode.values) {
    final key = BrowseLayoutKeys.layout(mode);
    if (!store.isSet(key)) continue;
    final layout = decodeBrowseLayout(store.get(key));
    if (layout.pinned.isEmpty) continue;
    layoutPins.addAll(layout.pinned);
    await store.set(key, jsonEncode(layout.copyWith(pinned: const []).toJson()));
  }
  final pinned = store.get(SettingKeys.pinnedSources);
  final newPins = layoutPins.toSet().difference(pinned.toSet());
  if (newPins.isNotEmpty) {
    await store.set(SettingKeys.pinnedSources, [...pinned, ...newPins]);
    moved.addAll(newPins);
  }

  if (store.isSet(NovelStateKeys.hidden)) {
    final legacy = store.get(NovelStateKeys.hidden).where((id) => int.tryParse(id) != null).toSet();
    final hidden = store.get(SettingKeys.hiddenSources);
    final added = legacy.difference(hidden.toSet());
    if (added.isNotEmpty) await store.set(SettingKeys.hiddenSources, [...hidden, ...added]);
    await store.reset(NovelStateKeys.hidden);
    moved.addAll(added);
  }
  return moved;
}

/// Runs [adoptLegacySourceChoices] once the settings are open; the app watches it at launch.
final sourceChoicesMigrationProvider = FutureProvider<Set<String>>((ref) async {
  final store = await ref.watch(settingsStoreProvider.future);
  return adoptLegacySourceChoices(store);
});
