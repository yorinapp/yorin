/// Where the Stremio feature keeps its small state (port of the `UserDefaults` and Keychain use in `StremioHub`,
/// `StremioAccount` and `TVDiscoverPreferences`). Secret add-on URLs and the account's session key live in the secure
/// store, never in the database, backups or sync.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keychain on iOS, Keystore-backed storage on Android.
abstract class StremioSecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);
}

class SecureStremioSecretStore implements StremioSecretStore {
  SecureStremioSecretStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String? value) =>
      value == null ? _storage.delete(key: key) : _storage.write(key: key, value: value);
}

class InMemoryStremioSecretStore implements StremioSecretStore {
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

/// The preference keys, as the iOS and Android apps name them.
abstract final class StremioKeys {
  static const seeded = 'stremio_defaults_seeded';
  static const lastRefresh = 'stremio_manifest_refresh';
  static const remembered = 'stremio_remembered_addon';
  static const discoverOrder = 'pref_tv_discover_order';
  static const discoverHidden = 'pref_tv_discover_hidden';
  static const authKey = 'stremio.account.authKey';
  static const email = 'stremio_import_email';
  static const lastMtime = 'stremio_import_last_mtime';
  static const lastImportAt = 'stremio_import_last_at';

  static String secretKey(String placeholder) => 'stremio.secret.$placeholder';
}

final stremioSecretStoreProvider = Provider<StremioSecretStore>((ref) => SecureStremioSecretStore());

/// Small state over `shared_preferences`; tests use `SharedPreferences.setMockInitialValues`.
final stremioPreferencesProvider = FutureProvider<SharedPreferences>((ref) => SharedPreferences.getInstance());

/// The add-on the user last picked per title, so Play starts on it.
class RememberedAddons {
  RememberedAddons(this._prefs);
  final SharedPreferences _prefs;

  Map<String, String> _all() {
    final raw = _prefs.getString(StremioKeys.remembered);
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map).cast<String, String>();
    } catch (_) {
      return {};
    }
  }

  String? forEntry(String entryUrl) => _all()[entryUrl];

  Future<void> remember(String addonName, String entryUrl) async {
    var all = _all();
    all.remove(entryUrl);
    all[entryUrl] = addonName;
    if (all.length > 500) {
      final keep = all.entries.toList().sublist(all.length - 400);
      all = {for (final e in keep) e.key: e.value};
    }
    await _prefs.setString(StremioKeys.remembered, jsonEncode(all));
  }
}
