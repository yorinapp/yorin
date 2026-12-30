import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'setting_keys.dart';
import 'settings_store.dart';
import 'theme_settings_repository.dart';

/// The settings store, opened once. Bootstrap opens it before the first frame and overrides this provider with
/// the value (`settingsStoreProvider.overrideWithValue(AsyncData(store))`), so reads are synchronous from then on.
final settingsStoreProvider = FutureProvider<SettingsStore>((ref) => SettingsStore.open());

/// The theme's persistence, once the store is open; null before that.
final themeSettingsRepositoryProvider = Provider<ThemeSettingsRepository?>((ref) {
  final store = ref.watch(settingsStoreProvider).value;
  return store == null ? null : ThemeSettingsRepository(store);
});

/// A bool setting that follows the store, including restores and sync writing to it. Its default until the
/// store is open; [set] does nothing before that.
final boolSettingProvider = NotifierProvider.family<BoolSettingNotifier, bool, SettingKey<bool>>(
  BoolSettingNotifier.new,
);

class BoolSettingNotifier extends Notifier<bool> {
  BoolSettingNotifier(this.key);

  final SettingKey<bool> key;

  SettingsStore? get _store => ref.read(settingsStoreProvider).value;

  @override
  bool build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return key.defaultValue;
    final subscription = store.changes.where((name) => name == key.name).listen((_) => state = store.get(key));
    ref.onDispose(subscription.cancel);
    return store.get(key);
  }

  Future<void> set(bool value) async {
    final store = _store;
    if (store == null) return;
    await store.set(key, value);
  }
}
