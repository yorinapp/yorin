/// Where the saved servers live: records as JSON in `shared_preferences` (the iOS `UserDefaults` keys), secrets (access
/// tokens, passwords) in the platform's secure storage, and the shared HTTP pieces the hubs use.
library;

import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/media/media_http.dart';
import '../../sources/runtime/suwayomi/suwayomi_client.dart';
import 'jellyfin_models.dart';

/// Plain, synchronous key-value storage for the server lists.
abstract interface class ServerPrefs {
  String? read(String key);
  Future<void> write(String key, String value);
}

class SharedServerPrefs implements ServerPrefs {
  SharedServerPrefs(this._prefs);
  final SharedPreferences _prefs;

  static Future<SharedServerPrefs> open() async => SharedServerPrefs(await SharedPreferences.getInstance());

  @override
  String? read(String key) => _prefs.getString(key);

  @override
  Future<void> write(String key, String value) async {
    await _prefs.setString(key, value);
  }
}

class MemoryServerPrefs implements ServerPrefs {
  MemoryServerPrefs([Map<String, String>? initial]) : values = {...?initial};
  final Map<String, String> values;

  @override
  String? read(String key) => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}

/// Secrets: Keychain on iOS and macOS (this device only), Keystore-backed storage on Android. Never synced or backed up.
abstract interface class ServerSecretStore {
  Future<String?> read(String key);

  /// A null [value] deletes the secret.
  Future<void> write(String key, String? value);
}

class SecureServerSecretStore implements ServerSecretStore {
  SecureServerSecretStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage(iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device));

  final FlutterSecureStorage _storage;

  static String _key(String key) => 'servers.$key';

  @override
  Future<String?> read(String key) => _storage.read(key: _key(key));

  @override
  Future<void> write(String key, String? value) =>
      value == null ? _storage.delete(key: _key(key)) : _storage.write(key: _key(key), value: value);
}

class MemoryServerSecretStore implements ServerSecretStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String? value) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}

/// The secrets in memory, so the sync parts (sign-in state, sources) don't wait on secure storage. Filled with
/// [preload] when a hub starts; [set] writes through.
class ServerSecrets {
  ServerSecrets(this._store);

  final ServerSecretStore _store;
  final _values = <String, String>{};
  final _loaded = <String>{};

  Future<void> preload(Iterable<String> keys) async {
    for (final key in keys) {
      if (!_loaded.add(key)) continue;
      final value = await _store.read(key);
      if (value != null) _values[key] = value;
    }
  }

  String? get(String key) => _values[key];

  bool has(String key) => _values.containsKey(key);

  Future<void> set(String key, String? value) async {
    _loaded.add(key);
    if (value == null) {
      _values.remove(key);
    } else {
      _values[key] = value;
    }
    await _store.write(key, value);
  }
}

/// Storage for the server lists; the app overrides it with `SharedServerPrefs.open()` in bootstrap.
final serverPrefsProvider = Provider<ServerPrefs>(
  (ref) => throw StateError('serverPrefsProvider is not overridden: use serverOverrides(...) in bootstrap'),
);

final serverSecretStoreProvider = Provider<ServerSecretStore>((ref) => SecureServerSecretStore());

final serverSecretsProvider = Provider<ServerSecrets>((ref) => ServerSecrets(ref.watch(serverSecretStoreProvider)));

/// The HTTP the Jellyfin and share clients use: no cookies, a 20 second timeout, every status returned.
final serverHttpProvider = Provider<MediaHttp>((ref) {
  final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 20), receiveTimeout: const Duration(seconds: 20)));
  return DioMediaHttp(dio);
});

final suwayomiTransportProvider = Provider<SuwayomiTransport>((ref) => HttpSuwayomiTransport());

/// The app version Jellyfin servers see (their device list shows it). The app overrides it with the real one.
final serverClientVersionProvider = Provider<String>((ref) => '1.0');

String get _deviceName {
  if (Platform.isIOS) return 'Yorin iOS';
  if (Platform.isAndroid) return 'Yorin Android';
  if (Platform.isMacOS) return 'Yorin macOS';
  if (Platform.isWindows) return 'Yorin Windows';
  return 'Yorin';
}

/// One random id per install (Jellyfin ties a token to it). Not a secret.
final serverDeviceIdProvider = Provider<String>((ref) {
  final prefs = ref.watch(serverPrefsProvider);
  final stored = prefs.read(ServerKeys.deviceId);
  if (stored != null && stored.isNotEmpty) return stored;
  final random = Random.secure();
  final id = [for (var i = 0; i < 16; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  prefs.write(ServerKeys.deviceId, id);
  return id;
});

final jellyfinClientInfoProvider = Provider<JellyfinClientInfo>((ref) => JellyfinClientInfo(
      device: _deviceName,
      deviceId: ref.watch(serverDeviceIdProvider),
      version: ref.watch(serverClientVersionProvider),
    ));

/// The storage keys. The record keys are the ones iOS uses in `UserDefaults`.
abstract final class ServerKeys {
  static const jellyfin = 'media.servers';
  static const deviceId = 'media.servers.deviceID';
  static const shares = 'media.shares';
  static const suwayomi = 'manga.suwayomi.servers';
  static const yorin = 'yorin.servers';

  /// The CloudStream repositories each Yorin server listed last (iOS `yorin.repoCache`).
  static const yorinRepoCache = 'yorin.repoCache';

  /// The CloudStream repositories added for the add-on on this phone (native `filesDir/cloudstream/repos.json`).
  static const cloudStreamCompanionRepos = 'cloudstream.companion.repos';

  /// The add-on version code the latest release's manifest asked for, when it was read (ms), and whether an update was
  /// being waited for (native `cloudstream_addon_remote_code`, `_remote_fetched_at`, `_awaiting_update`).
  static const cloudStreamAddonRemoteCode = 'cloudstream.addon.remoteCode';
  static const cloudStreamAddonRemoteFetchedAt = 'cloudstream.addon.remoteFetchedAt';
  static const cloudStreamAddonAwaitingUpdate = 'cloudstream.addon.awaitingUpdate';

  static String jellyfinToken(int sourceId) => 'jellyfin.token.$sourceId';
  static String sharePassword(int sourceId) => 'share.password.$sourceId';
  static String suwayomiPassword(int serverId) => 'suwayomi.password.$serverId';
  static String yorinToken(int serverId) => 'yorinserver.token.$serverId';
}

/// The records of one hub, with a counter that changes when its secrets finish loading (so sign-in states refresh).
class ServerList<T> {
  const ServerList(this.records, {this.revision = 0});
  final List<T> records;
  final int revision;

  ServerList<T> with_(List<T> records) => ServerList(records, revision: revision + 1);
  ServerList<T> touched() => ServerList(records, revision: revision + 1);
}

List<T> loadRecords<T>(ServerPrefs prefs, String key, T? Function(Object?) fromJson) {
  final raw = prefs.read(key);
  if (raw == null) return [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    return [
      for (final item in decoded) ?fromJson(item),
    ];
  } on FormatException {
    return [];
  }
}

Future<void> saveRecords(ServerPrefs prefs, String key, List<Map<String, Object?>> json) =>
    prefs.write(key, jsonEncode(json));
