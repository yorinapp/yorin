/// The Browse settings (iOS `BrowseSourcesKeys`, `AppPreferences` pinned, hidden, last used and languages), as
/// providers that follow the settings store. They fall back to their defaults until the store is open.
library;

import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../data/settings/settings_providers.dart';
import '../../domain/sources/source_language_groups.dart';
import '../sources/language_defaults.dart';

/// "Show in Sources" and the other switches of Browse › Sources. Device settings, as on iOS (`UserDefaults`).
abstract final class BrowseKeys {
  static const showLastUsed = BoolKey('browse_sources_show_last_used', SettingKind.bool, true, synced: false);
  static const showPinned = BoolKey('browse_sources_show_pinned', SettingKind.bool, true, synced: false);
  /// No longer offered (one row per source); kept for what native settings bring.
  static const groupByLanguage = BoolKey('browse_sources_group_by_language', SettingKind.bool, true, synced: false);

  /// Also Settings › Browse › "Get more below your sources".
  static const showGetMore = BoolKey('browse_sources_show_get_more', SettingKind.bool, true, synced: false);

  /// Settings › Browse › "Show every type as tabs".
  static const everyTypeAsTabs = BoolKey('browse_sources_every_type_as_tabs', SettingKind.bool, false, synced: false);

  /// The Discover | Sources segment (0 Discover, 1 Sources) of Traditional and Modern Browse.
  static const traditionalSegment = IntKey('browse_sources_segment_traditional', SettingKind.int, 1, synced: false);
  static const modernSegment = IntKey('browse_sources_segment_modern', SettingKind.int, 0, synced: false);

  /// Last used source of the media and novel modes (manga uses [SettingKeys.lastUsedSource]); iOS's key names.
  static const lastMedia = IntKey('browse_last_used_media_source', SettingKind.int, -1, synced: false);
  static const lastNovel = IntKey('browse_last_used_novel_source', SettingKind.int, -1, synced: false);

  /// J2K's "migrate" flags: what a migration carries over (bit 0 chapters, 1 categories, 2 tracking).
  static const migrateFlags = IntKey('migrate_flags', SettingKind.int, 7, synced: false);

  /// The sources migration searches, enabled ones in order ("id/id/id"; iOS `migrate_sources`).
  static const migrationSources = StringKey('migrate_sources', SettingKind.string, '', synced: false);

  /// Android's migration options (`SourcePreferences`): "Advanced search mode", "Match based on chapter number", "Hide
  /// entries without a match", "Hide entries without newer chapters".
  static const migrationDeepSearch = BoolKey('migration_deep_search', SettingKind.bool, false, synced: false);
  static const migrationPrioritizeByChapters = BoolKey('migration_prioritize_by_chapters', SettingKind.bool, false, synced: false);
  static const migrationHideUnmatched = BoolKey('migration_hide_unmatched', SettingKind.bool, false, synced: false);
  static const migrationHideWithoutUpdates = BoolKey('migration_hide_without_updates', SettingKind.bool, false, synced: false);

  /// Android's sorting of the migration sources list: `ALPHABETICAL` or `TOTAL`, `ASCENDING` or `DESCENDING`.
  static const migrationSorting = StringKey('pref_migration_sorting', SettingKind.string, 'ALPHABETICAL', synced: false);
  static const migrationDirection = StringKey('pref_migration_direction', SettingKind.string, 'ASCENDING', synced: false);

  /// Batch migration: Migrate (true, the old entries leave the library) rather than Copy (iOS `migrate_replace`).
  static const migrateReplace = BoolKey('migrate_replace', SettingKind.bool, true, synced: false);

  /// Batch migration with Migrate: also delete the downloads of the old entries (iOS `migrate_delete_downloads`).
  static const migrateDeleteDownloads = BoolKey('migrate_delete_downloads', SettingKind.bool, false, synced: false);
}

/// The switches as one value, as iOS `BrowseSourcesOptions`.
class BrowseSourcesOptions {
  const BrowseSourcesOptions({
    this.showLastUsed = true,
    this.showPinned = true,
    this.showGetMore = true,
  });

  final bool showLastUsed;
  final bool showPinned;
  final bool showGetMore;
}

/// A setting of any stored type that follows the store.
class SettingNotifier<T extends Object> extends Notifier<T> {
  SettingNotifier(this.key);
  final SettingKey<T> key;

  @override
  T build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return key.defaultValue;
    final subscription = store.changes.where((name) => name == key.name).listen((_) => state = store.get(key));
    ref.onDispose(subscription.cancel);
    return store.get(key);
  }

  Future<void> set(T value) async {
    final store = ref.read(settingsStoreProvider).value;
    if (store == null) {
      state = value;
      return;
    }
    await store.set(key, value);
  }
}

final stringsSettingProvider = NotifierProvider.family<SettingNotifier<List<String>>, List<String>, StringsKey>(
  SettingNotifier<List<String>>.new,
);
final intSettingProvider = NotifierProvider.family<SettingNotifier<int>, int, IntKey>(SettingNotifier<int>.new);
final boolPrefProvider = NotifierProvider.family<SettingNotifier<bool>, bool, BoolKey>(SettingNotifier<bool>.new);

/// Pinned source ids (as strings, J2K's `pinned_catalogues`).
final pinnedSourcesProvider = Provider<Set<String>>((ref) => ref.watch(stringsSettingProvider(SettingKeys.pinnedSources)).toSet());
final hiddenSourcesProvider = Provider<Set<String>>((ref) => ref.watch(stringsSettingProvider(SettingKeys.hiddenSources)).toSet());

/// The device's language code (native `Locale.getDefault().language`). Tests override it.
final deviceLanguageProvider = Provider<String>((ref) => PlatformDispatcher.instance.locale.languageCode);

/// Source languages in the user's order ("source_languages"). Until the user chooses, the device's language, "en"
/// and "all"; an empty choice filters nothing.
final languageOrderProvider = Provider<List<String>>((ref) {
  final stored = ref.watch(stringsSettingProvider(SettingKeys.enabledLanguages));
  final store = ref.watch(settingsStoreProvider).value;
  if (store == null || store.isSet(SettingKeys.enabledLanguages)) return stored;
  return defaultEnabledLanguages(ref.watch(deviceLanguageProvider)).toList();
});

final enabledLanguagesProvider = Provider<Set<String>>((ref) => ref.watch(languageOrderProvider).toSet());

final showEveryLanguageProvider = Provider<bool>((ref) => ref.watch(boolPrefProvider(SettingKeys.showEveryLanguage)));

/// The languages that filter lists; empty means no filter.
final filterLanguagesProvider =
    Provider<Set<String>>((ref) => ref.watch(showEveryLanguageProvider) ? const {} : ref.watch(enabledLanguagesProvider));

/// The language order for the rows: your languages, or none when every language shows.
bool showsLanguage(Set<String> filter, String lang) => SourceLanguageGroups.isVisible(lang, filter);

final lastUsedSourceProvider = Provider<int>((ref) => ref.watch(intSettingProvider(SettingKeys.lastUsedSource)));

final browseOptionsProvider = Provider<BrowseSourcesOptions>(
  (ref) => BrowseSourcesOptions(
    showLastUsed: ref.watch(boolPrefProvider(BrowseKeys.showLastUsed)),
    showPinned: ref.watch(boolPrefProvider(BrowseKeys.showPinned)),
    showGetMore: ref.watch(boolPrefProvider(BrowseKeys.showGetMore)),
  ),
);

/// Pin, hide and last-used writes, in one place.
class SourcePrefs {
  SourcePrefs(this.ref);
  final Ref ref;

  Future<void> _toggle(StringsKey key, int id, bool on) => setKey(key, '$id', on);

  /// Adds or removes one key (a decimal source id, or a Stremio add-on's key) in a pinned or hidden list.
  Future<void> setKey(StringsKey key, String value, bool on) async {
    final notifier = ref.read(stringsSettingProvider(key).notifier);
    final list = [...ref.read(stringsSettingProvider(key))]..remove(value);
    if (on) list.add(value);
    await notifier.set(list);
  }

  /// Pins or unpins sources of any kind (manga, media, novel) or add-ons by their Browse keys.
  Future<void> setKeysPinned(Iterable<String> keys, bool pinned) async {
    for (final key in keys) {
      await setKey(SettingKeys.pinnedSources, key, pinned);
    }
  }

  /// Hides or shows sources of any kind or add-ons in Browse by their keys.
  Future<void> setKeysHidden(Iterable<String> keys, bool hidden) async {
    for (final key in keys) {
      await setKey(SettingKeys.hiddenSources, key, hidden);
    }
  }

  Future<void> setPinned(int id, bool pinned) => _toggle(SettingKeys.pinnedSources, id, pinned);
  Future<void> setHidden(int id, bool hidden) => _toggle(SettingKeys.hiddenSources, id, hidden);
  Future<void> setLastUsed(int id) => ref.read(intSettingProvider(SettingKeys.lastUsedSource).notifier).set(id);

  Future<void> setLanguage(String code, bool on) async {
    final notifier = ref.read(stringsSettingProvider(SettingKeys.enabledLanguages).notifier);
    final list = [...ref.read(stringsSettingProvider(SettingKeys.enabledLanguages))]..remove(code);
    if (on) list.add(code);
    await notifier.set(list);
  }
}

final sourcePrefsProvider = Provider<SourcePrefs>(SourcePrefs.new);

/// The one-time "Try the new Browse" hint on Traditional (iOS `BrowseStyleStore.showsHint`): from the third launch
/// with a Browse visit, never in the first day (counted from the first visit), and only during one visit.
abstract final class BrowseHintKeys {
  static const dismissed = BoolKey('pref_browse_modern_hint_dismissed', SettingKind.bool, false, synced: false);
  static const visits = IntKey('pref_browse_visits', SettingKind.int, 0, synced: false);
  static const shownAtVisit = IntKey('pref_browse_hint_shown_at', SettingKind.int, 0, synced: false);
  static const firstVisit = IntKey('pref_browse_first_visit', SettingKind.int, 0, synced: false);
}

class BrowseHintState {
  const BrowseHintState({required this.shows});
  final bool shows;
}

/// iOS `BrowseLayoutLogic.showsHint` without the style (the screen checks it).
bool browseHintShows({required bool dismissed, required int visits, required int shownAtVisit, DateTime? firstVisit, required DateTime now}) {
  if (dismissed || visits < 3) return false;
  if (shownAtVisit != 0 && shownAtVisit != visits) return false;
  if (firstVisit != null && now.difference(firstVisit) < const Duration(hours: 24)) return false;
  return true;
}

class BrowseHintNotifier extends Notifier<BrowseHintState> {
  static bool _countedThisLaunch = false;

  @override
  BrowseHintState build() {
    final first = ref.watch(intSettingProvider(BrowseHintKeys.firstVisit));
    return BrowseHintState(
      shows: browseHintShows(
        dismissed: ref.watch(boolPrefProvider(BrowseHintKeys.dismissed)),
        visits: ref.watch(intSettingProvider(BrowseHintKeys.visits)),
        shownAtVisit: ref.watch(intSettingProvider(BrowseHintKeys.shownAtVisit)),
        firstVisit: first == 0 ? null : DateTime.fromMillisecondsSinceEpoch(first),
        now: DateTime.now(),
      ),
    );
  }

  /// Counts a launch with a Browse visit, once per launch (up to 100).
  Future<void> recordVisit() async {
    if (_countedThisLaunch || ref.read(settingsStoreProvider).value == null) return;
    _countedThisLaunch = true;
    final visits = ref.read(intSettingProvider(BrowseHintKeys.visits));
    final shownAt = ref.read(intSettingProvider(BrowseHintKeys.shownAtVisit));
    if (ref.read(intSettingProvider(BrowseHintKeys.firstVisit)) == 0) {
      await ref.read(intSettingProvider(BrowseHintKeys.firstVisit).notifier).set(DateTime.now().millisecondsSinceEpoch);
    }
    if (shownAt > 0 && shownAt < visits + 1) await dismiss();
    await ref.read(intSettingProvider(BrowseHintKeys.visits).notifier).set(visits + 1 > 100 ? 100 : visits + 1);
  }

  /// The hint is on screen: it shows during this visit only.
  Future<void> shown() async {
    if (ref.read(intSettingProvider(BrowseHintKeys.shownAtVisit)) == 0) {
      await ref.read(intSettingProvider(BrowseHintKeys.shownAtVisit).notifier).set(ref.read(intSettingProvider(BrowseHintKeys.visits)));
    }
  }

  Future<void> dismiss() => ref.read(boolPrefProvider(BrowseHintKeys.dismissed).notifier).set(true);
}

final browseHintProvider = NotifierProvider<BrowseHintNotifier, BrowseHintState>(BrowseHintNotifier.new);
