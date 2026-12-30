/// Where the trackers keep their tokens and account names: the platform keychain (iOS Keychain, Android Keystore
/// through `flutter_secure_storage`), never a backup and never logged. Mirrors iOS `Keychain` plus the
/// `UserDefaults` keys next to it.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class CredentialStore {
  Future<String?> read(String key);

  /// Null deletes the key.
  Future<void> write(String key, String? value);
}

class SecureCredentialStore implements CredentialStore {
  SecureCredentialStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> write(String key, String? value) async {
    try {
      if (value == null) {
        await _storage.delete(key: key);
      } else {
        await _storage.write(key: key, value: value);
      }
    } on Object {
      // A keychain that refuses means the login is not kept; the session still works until the app closes.
    }
  }
}

/// In memory, for tests and previews.
class MemoryCredentialStore implements CredentialStore {
  final Map<String, String> values = {};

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

final credentialStoreProvider = Provider<CredentialStore>((ref) => SecureCredentialStore());
