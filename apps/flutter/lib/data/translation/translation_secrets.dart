/// API keys for "My AI key": only in secure storage (Keychain / Android Keystore), one entry per provider. Never
/// logged, never in backups or sync; the UI shows [lastFour].
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class TranslationKeyStore {
  Future<String?> read(String providerId);
  Future<void> write(String providerId, String key);
  Future<void> delete(String providerId);
}

/// The last four characters of [key] for display, e.g. "••••a91F".
String translationKeyLastFour(String key) {
  final k = key.trim();
  if (k.isEmpty) return '';
  return '••••${k.length <= 4 ? k : k.substring(k.length - 4)}';
}

class SecureTranslationKeyStore implements TranslationKeyStore {
  SecureTranslationKeyStore([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device));

  final FlutterSecureStorage _storage;

  static String _name(String id) => 'yorin.translation.key.$id';

  @override
  Future<String?> read(String providerId) async {
    final v = await _storage.read(key: _name(providerId));
    return v == null || v.isEmpty ? null : v;
  }

  @override
  Future<void> write(String providerId, String key) => _storage.write(key: _name(providerId), value: key.trim());

  @override
  Future<void> delete(String providerId) => _storage.delete(key: _name(providerId));
}

class MemoryTranslationKeyStore implements TranslationKeyStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String providerId) async => _values[providerId];

  @override
  Future<void> write(String providerId, String key) async => _values[providerId] = key.trim();

  @override
  Future<void> delete(String providerId) async => _values.remove(providerId);
}
