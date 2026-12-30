import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../data/settings/settings_providers.dart';
import '../../data/settings/settings_store.dart';
import '../browse/browse_prefs.dart' show deviceLanguageProvider;
import '../sources/language_defaults.dart';
import 'search_logic.dart';

/// Recent browse and global searches, newest first (iOS `AppPreferences.searchHistory`, key `browse_search_history`).
const searchHistoryKey = StringsKey('browse_search_history', SettingKind.strings, [], synced: false);

/// The settings Search reads: its history and which sources global search uses.
class SearchPreferences {
  const SearchPreferences({
    this.history = const [],
    this.pinned = const {},
    this.hidden = const {},
    this.languages = const {'all', 'en'},
    this.onlyPinned = false,
  });

  final List<String> history;
  final Set<String> pinned;
  final Set<String> hidden;
  final Set<String> languages;
  final bool onlyPinned;

  factory SearchPreferences.read(SettingsStore store, {String deviceLanguage = ''}) => SearchPreferences(
        history: store.get(searchHistoryKey),
        pinned: store.get(SettingKeys.pinnedSources).toSet(),
        hidden: store.get(SettingKeys.hiddenSources).toSet(),
        languages: store.get(SettingKeys.showEveryLanguage) ? const <String>{} : effectiveEnabledLanguages(store, deviceLanguage),
        onlyPinned: store.get(SettingKeys.onlySearchPinned),
      );
}

class SearchPreferencesNotifier extends Notifier<SearchPreferences> {
  static const _names = {'browse_search_history', 'pinned_catalogues', 'hidden_catalogues', 'source_languages', 'only_search_pinned', 'sources_show_every_language'};

  SettingsStore? get _store => ref.read(settingsStoreProvider).value;

  @override
  SearchPreferences build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return const SearchPreferences();
    final subscription = store.changes.where(_names.contains).listen((_) => state = SearchPreferences.read(store, deviceLanguage: ref.read(deviceLanguageProvider)));
    ref.onDispose(subscription.cancel);
    return SearchPreferences.read(store, deviceLanguage: ref.read(deviceLanguageProvider));
  }

  Future<void> _setHistory(List<String> history) async {
    final store = _store;
    if (store == null) {
      // No store yet (tests, early start): keep it in memory.
      state = SearchPreferences(
        history: history,
        pinned: state.pinned,
        hidden: state.hidden,
        languages: state.languages,
        onlyPinned: state.onlyPinned,
      );
      return;
    }
    await store.set(searchHistoryKey, history);
  }

  Future<void> recordSearch(String query) => _setHistory(SearchHistory.adding(query, state.history));
  Future<void> removeSearch(String query) => _setHistory(SearchHistory.removing(query, state.history));
  Future<void> clearHistory() => _setHistory(const []);

  Future<void> setOnlyPinned(bool value) async {
    final store = _store;
    if (store == null) {
      state = SearchPreferences(
        history: state.history,
        pinned: state.pinned,
        hidden: state.hidden,
        languages: state.languages,
        onlyPinned: value,
      );
      return;
    }
    await store.set(SettingKeys.onlySearchPinned, value);
  }
}

final searchPreferencesProvider = NotifierProvider<SearchPreferencesNotifier, SearchPreferences>(
  SearchPreferencesNotifier.new,
);
