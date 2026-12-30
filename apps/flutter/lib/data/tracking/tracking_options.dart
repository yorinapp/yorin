/// The Tracking page's switches, ported from iOS `TrackingOptions`: J2K's keys where J2K has the option, so they
/// match Android. They are plain [SettingKey]s on the settings store; `SettingKeys.all` does not list them, so they
/// are not in backups until it does (see the P9 report).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/setting_keys.dart';
import '../settings/settings_providers.dart';
import '../settings/settings_store.dart' show SettingsStore;
import '../settings/setting_value.dart';
import 'tracker_models.dart';

abstract final class TrackingKeys {
  /// J2K's `Keys.autoUpdateTrack`: send progress to trackers when a chapter is finished in the reader. Default on.
  static const autoUpdateTrack = BoolKey('pref_auto_update_manga_sync_key', SettingKind.bool, true);

  /// J2K's `Keys.trackMarkedAsRead`: send progress when chapters are marked read outside the reader. Default off.
  static const trackMarkedAsRead = BoolKey('track_marked_as_read', SettingKind.bool, false);

  /// Android's `TrackPreferences.autoUpdateTrackOnMarkRead` (`pref_auto_update_manga_on_mark_read`): `ALWAYS`, `ASK`
  /// or `NEVER`. Unset until the user picks one (or the importer carries Android's): then [trackMarkedAsRead] decides.
  static const markedAsReadMode = StringKey('pref_auto_update_manga_on_mark_read', SettingKind.string, 'ALWAYS', synced: false);

  /// Aidoku's "sync history from trackers" as an on/off switch; read once to carry an older choice over.
  static const syncReadFromTrackers = BoolKey('tracker_sync_read_chapters', SettingKind.bool, false);

  /// Ask, always or never mark chapters read when a tracker is further along.
  static const readSyncMode = StringKey('tracker_read_sync_mode', SettingKind.string, 'ask');

  /// Tachiyomi's `auto_update_trackers`: refresh linked entries during library updates. Default off.
  static const refreshOnLibraryUpdate = BoolKey('auto_update_trackers', SettingKind.bool, false);

  /// Tracker ids whose saved login was rejected.
  static const expiredLogins = StringsKey('tracker_expired_logins', SettingKind.strings, [], synced: false);

  /// Trackers "Track your library" was already offered for, after their login.
  static const libraryTrackingOffered = StringsKey('library_tracking_offered', SettingKind.strings, [], synced: false);

  /// manga id to the progress the user said "not now" to, as `id:progress` strings.
  static const dismissedReadPrompts = StringsKey('tracker_read_prompt_dismissed', SettingKind.strings, [], synced: false);

  static const all = <SettingKey<Object>>[
    autoUpdateTrack,
    trackMarkedAsRead,
    syncReadFromTrackers,
    readSyncMode,
    refreshOnLibraryUpdate,
  ];
}

/// What "Update progress when marked as read" does: send at once, ask first, or leave it (Android's `AutoTrackState`).
enum MarkedReadUpdate {
  always('ALWAYS'),
  ask('ASK'),
  never('NEVER');

  const MarkedReadUpdate(this.raw);
  final String raw;

  static MarkedReadUpdate? fromRaw(String? raw) {
    for (final mode in values) {
      if (mode.raw == raw) return mode;
    }
    return null;
  }

  /// The mode in [store]: Android's choice when one is saved, else the older on/off switch (on is Always).
  static MarkedReadUpdate of(SettingsStore store) {
    final saved = store.isSet(TrackingKeys.markedAsReadMode) ? fromRaw(store.get(TrackingKeys.markedAsReadMode)) : null;
    if (saved != null) return saved;
    return store.get(TrackingKeys.trackMarkedAsRead) ? always : never;
  }
}

/// The read-sync mode, following the store (the old on/off switch carries over: on meant always).
class ReadSyncModeNotifier extends Notifier<TrackerReadSyncMode> {
  @override
  TrackerReadSyncMode build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return TrackerReadSyncMode.ask;
    final subscription = store.changes.where((name) => name == TrackingKeys.readSyncMode.name).listen((_) => state = _read());
    ref.onDispose(subscription.cancel);
    return _read();
  }

  TrackerReadSyncMode _read() {
    final store = ref.read(settingsStoreProvider).value;
    if (store == null) return TrackerReadSyncMode.ask;
    final saved = TrackerReadSyncMode.fromRaw(store.get(TrackingKeys.readSyncMode));
    if (store.isSet(TrackingKeys.readSyncMode) && saved != null) return saved;
    return store.get(TrackingKeys.syncReadFromTrackers) ? TrackerReadSyncMode.always : TrackerReadSyncMode.ask;
  }

  Future<void> set(TrackerReadSyncMode mode) async {
    final store = ref.read(settingsStoreProvider).value;
    if (store == null) return;
    await store.set(TrackingKeys.readSyncMode, mode.raw);
  }
}

final readSyncModeProvider = NotifierProvider<ReadSyncModeNotifier, TrackerReadSyncMode>(ReadSyncModeNotifier.new);

final autoUpdateTrackProvider = boolSettingProvider(TrackingKeys.autoUpdateTrack);
final trackMarkedAsReadProvider = boolSettingProvider(TrackingKeys.trackMarkedAsRead);

/// The mode of "Update progress when marked as read", following the store.
class MarkedReadUpdateNotifier extends Notifier<MarkedReadUpdate> {
  @override
  MarkedReadUpdate build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return MarkedReadUpdate.never;
    final subscription = store.changes
        .where((name) => name == TrackingKeys.markedAsReadMode.name || name == TrackingKeys.trackMarkedAsRead.name)
        .listen((_) => state = MarkedReadUpdate.of(store));
    ref.onDispose(subscription.cancel);
    return MarkedReadUpdate.of(store);
  }

  /// Saves the choice, and keeps the older switch (which other devices read) on for Always only.
  Future<void> set(MarkedReadUpdate mode) async {
    final store = ref.read(settingsStoreProvider).value;
    if (store == null) return;
    await store.set(TrackingKeys.markedAsReadMode, mode.raw);
    await store.set(TrackingKeys.trackMarkedAsRead, mode == MarkedReadUpdate.always);
  }
}

final markedReadUpdateProvider = NotifierProvider<MarkedReadUpdateNotifier, MarkedReadUpdate>(MarkedReadUpdateNotifier.new);
final refreshOnLibraryUpdateProvider = boolSettingProvider(TrackingKeys.refreshOnLibraryUpdate);
