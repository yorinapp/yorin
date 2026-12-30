/// Discover's rows, their order and their hidden state (port of `DiscoverRow`, `DiscoverLayout` and
/// `DiscoverPreferences`).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/setting_value.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../l10n/l10n.dart';

enum DiscoverRow {
  featured('featured', 'Featured'),
  continueWatching('continue', 'Continue watching'),
  trending('trending', 'Trending now'),
  season('season', 'This season'),
  airingToday('airing_today', 'Airing today'),
  because('because', 'Because you watched'),
  popular('popular', 'Popular'),
  topRated('top_rated', 'Top rated'),
  genres('genres', 'Genres');

  const DiscoverRow(this.rawValue, this.englishTitle);
  final String rawValue;
  final String englishTitle;

  /// The row's name in the device's language.
  String get title => switch (this) {
        featured => currentL10n().mediaRowFeatured,
        continueWatching => currentL10n().mediaContinueWatching,
        trending => currentL10n().mediaRowTrendingNow,
        season => currentL10n().mediaRowThisSeason,
        airingToday => currentL10n().mediaRowAiringToday,
        because => currentL10n().mediaRowBecauseYouWatched,
        popular => currentL10n().mediaRowPopular,
        topRated => currentL10n().mediaRowTopRated,
        genres => currentL10n().mediaGenres,
      };

  static const catalogRows = [trending, season, popular, topRated];

  static DiscoverRow? parse(String raw) {
    for (final r in values) {
      if (r.rawValue == raw) return r;
    }
    return null;
  }
}

abstract final class DiscoverLayout {
  static const sourcePrefix = 'source:';

  static final defaultOrder = [for (final r in DiscoverRow.values) r.rawValue];

  static String sourceRowId(int sourceId) => '$sourcePrefix$sourceId';

  static int? sourceIdOf(String rowId) =>
      rowId.startsWith(sourcePrefix) ? int.tryParse(rowId.substring(sourcePrefix.length)) : null;

  /// The stored order, with rows that no longer exist dropped and new ones slotted after their default predecessor.
  static List<String> ordered({required List<String> stored, required List<String> available}) {
    final known = <String>[];
    for (final id in stored) {
      if (available.contains(id) && !known.contains(id)) known.add(id);
    }
    for (final id in available) {
      if (known.contains(id)) continue;
      final defaultIndex = defaultOrder.indexOf(id);
      if (defaultIndex == 0) {
        known.insert(0, id);
      } else if (defaultIndex > 0) {
        final before = defaultOrder.sublist(0, defaultIndex).lastWhere(known.contains, orElse: () => '');
        final position = known.indexOf(before);
        if (before.isNotEmpty && position >= 0) {
          known.insert(position + 1, id);
        } else {
          known.add(id);
        }
      } else {
        known.add(id);
      }
    }
    return known;
  }

  static List<String> visible({
    required List<String> stored,
    required Set<String> hidden,
    required List<String> available,
  }) =>
      [for (final id in ordered(stored: stored, available: available)) if (!hidden.contains(id)) id];

  /// Flutter's reorder semantics: [newIndex] counts before the removal.
  static List<String> move(List<String> order, int oldIndex, int newIndex) {
    final result = [...order];
    final item = result.removeAt(oldIndex);
    result.insert(newIndex > oldIndex ? newIndex - 1 : newIndex, item);
    return result;
  }

  static Set<String> toggle(Set<String> hidden, String id) =>
      hidden.contains(id) ? ({...hidden}..remove(id)) : {...hidden, id};

  static String encode(List<String> order) => order.join(',');

  static List<String> decode(String raw) =>
      [for (final p in raw.split(',')) if (p.trim().isNotEmpty) p.trim()];
}

/// Settings keys of Discover, the Schedule and the media onboarding (the iOS `DiscoverPreferences.Keys`).
abstract final class DiscoverKeys {
  static const order = StringKey('pref_discover_order', SettingKind.string, '');
  static const hidden = StringsKey('pref_discover_hidden', SettingKind.strings, []);
  static const adult = BoolKey('pref_discover_adult', SettingKind.bool, false);
  static const browseSegment = IntKey('pref_discover_browse_segment', SettingKind.int, 0);
  static const scheduleLibraryOnly = BoolKey('pref_schedule_library_only', SettingKind.bool, false);
  static const reminders = StringsKey('schedule_reminders', SettingKind.strings, []);
  static const onboarded = BoolKey('media_onboarded', SettingKind.bool, false);
  static const chipCoachShown = BoolKey('media_chip_coach', SettingKind.bool, false);
}

class DiscoverPrefs {
  const DiscoverPrefs({
    this.order = const [],
    this.hidden = const {},
    this.adult = false,
    this.browseSegment = 0,
    this.scheduleLibraryOnly = false,
    this.reminders = const {},
    this.onboarded = false,
    this.chipCoachShown = false,
  });

  final List<String> order;
  final Set<String> hidden;
  final bool adult;
  final int browseSegment;
  final bool scheduleLibraryOnly;
  final Set<String> reminders;
  final bool onboarded;
  final bool chipCoachShown;
}

/// Discover's preferences, following the settings store (restores and sync included).
final discoverPrefsProvider = NotifierProvider<DiscoverPrefsNotifier, DiscoverPrefs>(DiscoverPrefsNotifier.new);

class DiscoverPrefsNotifier extends Notifier<DiscoverPrefs> {
  static const _names = {
    'pref_discover_order', 'pref_discover_hidden', 'pref_discover_adult', 'pref_discover_browse_segment', //
    'pref_schedule_library_only', 'schedule_reminders', 'media_onboarded', 'media_chip_coach',
  };

  @override
  DiscoverPrefs build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return const DiscoverPrefs();
    final sub = store.changes.where(_names.contains).listen((_) => state = _read());
    ref.onDispose(sub.cancel);
    return _read();
  }

  DiscoverPrefs _read() {
    final store = ref.read(settingsStoreProvider).value;
    if (store == null) return const DiscoverPrefs();
    return DiscoverPrefs(
      order: DiscoverLayout.decode(store.get(DiscoverKeys.order)),
      hidden: store.get(DiscoverKeys.hidden).toSet(),
      adult: store.get(DiscoverKeys.adult),
      browseSegment: store.get(DiscoverKeys.browseSegment),
      scheduleLibraryOnly: store.get(DiscoverKeys.scheduleLibraryOnly),
      reminders: store.get(DiscoverKeys.reminders).toSet(),
      onboarded: store.get(DiscoverKeys.onboarded),
      chipCoachShown: store.get(DiscoverKeys.chipCoachShown),
    );
  }

  Future<void> _set<T extends Object>(SettingKey<T> key, T value) async {
    final store = ref.read(settingsStoreProvider).value;
    if (store != null) await store.set(key, value);
  }

  Future<void> setOrder(List<String> order) => _set(DiscoverKeys.order, DiscoverLayout.encode(order));
  Future<void> setHidden(Set<String> hidden) => _set(DiscoverKeys.hidden, (hidden.toList()..sort()));
  Future<void> setAdult(bool value) => _set(DiscoverKeys.adult, value);
  Future<void> setBrowseSegment(int value) => _set(DiscoverKeys.browseSegment, value);
  Future<void> setScheduleLibraryOnly(bool value) => _set(DiscoverKeys.scheduleLibraryOnly, value);
  Future<void> setReminders(Set<String> value) => _set(DiscoverKeys.reminders, (value.toList()..sort()));
  Future<void> setOnboarded(bool value) => _set(DiscoverKeys.onboarded, value);
  Future<void> setChipCoachShown(bool value) => _set(DiscoverKeys.chipCoachShown, value);

  Future<void> resetLayout() async {
    final store = ref.read(settingsStoreProvider).value;
    if (store == null) return;
    await store.reset(DiscoverKeys.order);
    await store.reset(DiscoverKeys.hidden);
  }
}
