/// The session in the platform's secure storage (Keychain on iOS and macOS, EncryptedSharedPreferences / Keystore on
/// Android, libsecret on Linux, DPAPI on Windows), readable after the first unlock so a sync can run when the app
/// wakes, never synced to iCloud Keychain (iOS `KeychainTokenStore`).
///
/// On iOS and macOS the native app kept the session under its own Keychain item (service `<bundleId>.account`,
/// account `session`, Swift `JSONEncoder` JSON). The first load after the Flutter app replaces it reads that item once,
/// keeps it here and removes the old one, so an update keeps the user signed in.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../account_session.dart';

class SecureTokenStore implements TokenStore {
  SecureTokenStore({
    FlutterSecureStorage? storage,
    this.key = 'yorin.account.session',
    String? bundleId,
    FlutterSecureStorage? nativeStorage,
    this.nativeKey = 'session',
  }) : _storage = storage ?? const FlutterSecureStorage(iOptions: _iOptions, mOptions: _mOptions),
       _native = nativeStorage ?? (bundleId == null || !_isApple ? null : _nativeStorage('$bundleId.account'));

  static const _iOptions = IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device, synchronizable: false);
  static const _mOptions = MacOsOptions(accessibility: KeychainAccessibility.first_unlock_this_device, synchronizable: false);

  static bool get _isApple {
    try {
      return Platform.isIOS || Platform.isMacOS;
    } catch (_) {
      return false;
    }
  }

  /// The native `KeychainTokenStore` item: `kSecAttrService` is the plugin's `accountName`.
  static FlutterSecureStorage _nativeStorage(String service) => FlutterSecureStorage(
    iOptions: IOSOptions(accountName: service, accessibility: KeychainAccessibility.first_unlock_this_device, synchronizable: false),
    mOptions: MacOsOptions(accountName: service, accessibility: KeychainAccessibility.first_unlock_this_device, synchronizable: false),
  );

  final FlutterSecureStorage _storage;
  final FlutterSecureStorage? _native;
  final String key;
  final String nativeKey;

  @override
  Future<AccountSession?> load() async {
    try {
      final session = AccountSession.decode(await _storage.read(key: key));
      if (session != null) return session;
    } catch (_) {
      // A keychain that can't be read (locked, reset) is a signed-out device.
      return null;
    }
    return _migrateNative();
  }

  /// The native app's session, once: saved in this store, then its item removed.
  Future<AccountSession?> _migrateNative() async {
    final native = _native;
    if (native == null) return null;
    try {
      final session = decodeNative(await native.read(key: nativeKey));
      if (session == null) return null;
      await _storage.write(key: key, value: session.encode());
      await native.delete(key: nativeKey);
      return session;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(AccountSession? session) async {
    try {
      if (session == null) {
        await _storage.delete(key: key);
      } else {
        await _storage.write(key: key, value: session.encode());
      }
    } catch (_) {
      // Nothing to do: the session stays in memory for this run.
    }
    // A signed-out or newer session must never be replaced by the native one on the next launch.
    try {
      await _native?.delete(key: nativeKey);
    } catch (_) {}
  }

  /// Seconds between 1970 and 2001, Foundation's reference date.
  static const _referenceDateOffset = 978307200;

  /// The native `AccountSession` as Swift's default `JSONEncoder` wrote it: `expiresAt` in seconds since
  /// 2001-01-01, nil optionals left out. Null when it isn't one.
  static AccountSession? decodeNative(String? text) {
    if (text == null || text.isEmpty) return null;
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return null;
    }
    if (json is! Map) return null;
    final map = json;
    final access = map['accessToken'], refresh = map['refreshToken'], user = map['userID'];
    final expires = map['expiresAt'];
    if (access is! String || refresh is! String || user is! String || expires is! num) return null;
    String? optional(String name) => map[name] is String ? map[name] as String : null;
    return AccountSession(
      accessToken: access,
      refreshToken: refresh,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(((expires + _referenceDateOffset) * 1000).round()),
      userId: user,
      email: optional('email'),
      providerName: optional('providerName'),
      providerAvatar: optional('providerAvatar'),
    );
  }
}
