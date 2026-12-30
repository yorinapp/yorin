import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../runtime/json_file_store.dart';
import 'media_models.dart';

/// Where secret setting values go: the platform's secure storage in the app, memory in tests.
abstract interface class MediaSecretStore {
  Future<String?> secret(String account);
  Future<void> setSecret(String account, String? value);
}

/// Keychain on iOS, Keystore-backed storage on Android: the `media.settings` service, never synced or backed up.
class SecureMediaSecretStore implements MediaSecretStore {
  SecureMediaSecretStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static String _key(String account) => 'media.settings.$account';

  @override
  Future<String?> secret(String account) => _storage.read(key: _key(account));

  @override
  Future<void> setSecret(String account, String? value) =>
      value == null ? _storage.delete(key: _key(account)) : _storage.write(key: _key(account), value: value);
}

class InMemoryMediaSecretStore implements MediaSecretStore {
  final values = <String, String>{};

  @override
  Future<String?> secret(String account) async => values[account];

  @override
  Future<void> setSecret(String account, String? value) async {
    if (value == null) {
      values.remove(account);
    } else {
      values[account] = value;
    }
  }
}

/// Per-source setting values (MangaKit `MediaSettingsStore`). Plain values are JSON under `media.settings.<sourceId>`;
/// secrets (`type: "secret"` or `secret: true`) go to the [MediaSecretStore] under `<sourceId>.<key>` and never touch
/// the plain store.
class MediaSettingsStore {
  MediaSettingsStore(this._plain, this._secrets);

  MediaSettingsStore.memory() : _plain = JsonFileStore.memory(), _secrets = InMemoryMediaSecretStore();

  final JsonFileStore _plain;
  final MediaSecretStore _secrets;

  /// The values to inject as `__settings[id]`: stored plain values plus secrets for the keys [definitions] marks
  /// secret.
  Future<Map<String, Object?>> values(int sourceId, List<MediaSettingDef> definitions) async {
    final values = _plainValues(sourceId);
    for (final definition in definitions.where((d) => d.isSecret)) {
      final secret = await _secrets.secret(_account(sourceId, definition.key));
      if (secret == null) {
        values.remove(definition.key);
      } else {
        values[definition.key] = secret;
      }
    }
    return values;
  }

  /// Stores (or with null, clears) one value.
  Future<void> set(Object? value, {required String key, required bool secret, required int sourceId}) async {
    final plain = _plainValues(sourceId);
    if (secret) {
      await _secrets.setSecret(_account(sourceId, key), value is String ? value : value?.toString());
      if (plain.remove(key) != null) _savePlain(sourceId, plain);
      return;
    }
    if (value == null) {
      plain.remove(key);
    } else {
      plain[key] = value;
    }
    _savePlain(sourceId, plain);
  }

  /// Forgets every value of a source (on uninstall).
  Future<void> removeAll(int sourceId, List<MediaSettingDef> definitions) async {
    _plain.remove(_key(sourceId));
    for (final definition in definitions.where((d) => d.isSecret)) {
      await _secrets.setSecret(_account(sourceId, definition.key), null);
    }
  }

  /// A one-off flag in the same store (the manager's "default repo added").
  bool flag(String key) => _plain[key] == true;

  void setFlag(String key) => _plain[key] = true;

  Map<String, Object?> _plainValues(int sourceId) {
    final text = _plain[_key(sourceId)];
    if (text is! String) return {};
    try {
      final decoded = jsonDecode(text);
      return decoded is Map<String, Object?> ? {...decoded} : {};
    } on FormatException {
      return {};
    }
  }

  void _savePlain(int sourceId, Map<String, Object?> values) =>
      _plain[_key(sourceId)] = values.isEmpty ? null : jsonEncode(values);

  static String _key(int sourceId) => 'media.settings.$sourceId';

  static String _account(int sourceId, String key) => '$sourceId.$key';
}
