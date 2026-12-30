import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/setting_value.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../data/settings/settings_store.dart';

/// Settings › Watching › Torrent streaming (port of `TorrentSettings`), stored under the iOS UserDefaults keys. On by
/// default, "Only with a VPN" off by default (when on, torrent streams stay hidden without a VPN); a one-time
/// explanation (P2P, your IP address) before the first torrent a viewer picks; no upload; a 2 GB cache cap.
abstract final class TorrentKeys {
  static const enabled = SettingKey<bool>('torrent_streaming', SettingKind.bool, true, synced: false);

  /// The explanation sheet was accepted, the first time a torrent stream was picked.
  static const acknowledged = SettingKey<bool>('torrent_streaming_acknowledged', SettingKind.bool, false, synced: false);

  /// Torrent streams are offered and start only while a VPN is detected (off by default).
  static const requireVpn = SettingKey<bool>('torrent_require_vpn', SettingKind.bool, false, synced: false);

  /// KB/s shared back while a torrent plays; 0 is no upload at all. One of [TorrentSettings.uploadChoices].
  static const uploadKbps = SettingKey<int>('torrent_upload_kbps', SettingKind.int, 0, synced: false);

  /// The cache cap in GB. One of [TorrentSettings.cacheChoices].
  static const cacheGb = SettingKey<int>('torrent_cache_gb', SettingKind.int, 2, synced: false);
}

class TorrentSettings {
  const TorrentSettings({
    this.enabled = true,
    this.acknowledged = false,
    this.requireVpn = false,
    this.uploadKbps = 0,
    this.cacheGb = 2,
  });

  static const uploadChoices = [0, 1, 5, 10, 20];
  static const cacheChoices = [1, 2, 5, 10];

  final bool enabled;
  final bool acknowledged;
  final bool requireVpn;
  final int uploadKbps;
  final int cacheGb;

  TorrentSettings copyWith({bool? enabled, bool? acknowledged, bool? requireVpn, int? uploadKbps, int? cacheGb}) =>
      TorrentSettings(
        enabled: enabled ?? this.enabled,
        acknowledged: acknowledged ?? this.acknowledged,
        requireVpn: requireVpn ?? this.requireVpn,
        uploadKbps: uploadKbps ?? this.uploadKbps,
        cacheGb: cacheGb ?? this.cacheGb,
      );

  static TorrentSettings read(SettingsStore store) {
    final upload = store.get(TorrentKeys.uploadKbps);
    final cache = store.get(TorrentKeys.cacheGb);
    return TorrentSettings(
      enabled: store.get(TorrentKeys.enabled),
      acknowledged: store.get(TorrentKeys.acknowledged),
      requireVpn: store.get(TorrentKeys.requireVpn),
      uploadKbps: uploadChoices.contains(upload) ? upload : 0,
      cacheGb: cacheChoices.contains(cache) ? cache : 2,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TorrentSettings &&
      other.enabled == enabled &&
      other.acknowledged == acknowledged &&
      other.requireVpn == requireVpn &&
      other.uploadKbps == uploadKbps &&
      other.cacheGb == cacheGb;

  @override
  int get hashCode => Object.hash(enabled, acknowledged, requireVpn, uploadKbps, cacheGb);
}

/// The torrent settings, following the store (restores and other windows write to it too).
final torrentSettingsProvider = NotifierProvider<TorrentSettingsNotifier, TorrentSettings>(TorrentSettingsNotifier.new);

class TorrentSettingsNotifier extends Notifier<TorrentSettings> {
  SettingsStore? get _store => ref.read(settingsStoreProvider).value;

  @override
  TorrentSettings build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return const TorrentSettings();
    final names = {
      TorrentKeys.enabled.name,
      TorrentKeys.acknowledged.name,
      TorrentKeys.requireVpn.name,
      TorrentKeys.uploadKbps.name,
      TorrentKeys.cacheGb.name,
    };
    final subscription = store.changes.where(names.contains).listen((_) => state = TorrentSettings.read(store));
    ref.onDispose(subscription.cancel);
    return TorrentSettings.read(store);
  }

  Future<void> setEnabled(bool value) => _write(TorrentKeys.enabled, value, state.copyWith(enabled: value));
  Future<void> setAcknowledged(bool value) => _write(TorrentKeys.acknowledged, value, state.copyWith(acknowledged: value));
  Future<void> setRequireVpn(bool value) => _write(TorrentKeys.requireVpn, value, state.copyWith(requireVpn: value));
  Future<void> setUploadKbps(int value) => _write(TorrentKeys.uploadKbps, value, state.copyWith(uploadKbps: value));
  Future<void> setCacheGb(int value) => _write(TorrentKeys.cacheGb, value, state.copyWith(cacheGb: value));

  Future<void> _write<T extends Object>(SettingKey<T> key, T value, TorrentSettings next) async {
    state = next;
    await _store?.set(key, value);
  }
}
