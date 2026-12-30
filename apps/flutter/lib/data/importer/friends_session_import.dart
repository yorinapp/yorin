/// The Friends build's part of the Android import: the League session the native app kept in plain private
/// preferences (`shared_prefs/friends_league.xml`, `FriendsSessionStore`), moved into secure storage under the key
/// the Flutter Friends code reads (`yorin.friends.session`, as `{accessToken, refreshToken, expiresAt, userID}`).
///
/// Only `main_friends.dart` passes this to the importer, so the plain build never reaches it.
library;

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'android_importer.dart';
import 'shared_prefs_xml.dart';
import '../../l10n/l10n.dart';
import 'migration_issue.dart';

/// Writes one secret (secure storage); returns whether a value was already there.
abstract interface class SecretSlot {
  Future<String?> read();
  Future<void> write(String value);
}

class FriendsSessionImport implements LegacyImportExtension {
  FriendsSessionImport(this.slot);

  final SecretSlot slot;

  @override
  String get name => currentL10n().coreImportFriendsSessionName;

  @override
  Future<List<MigrationIssue>> apply(AndroidImportPaths paths) async {
    final prefs = SharedPrefsFile.read(paths.sharedPrefsDir, 'friends_league');
    final json = friendsSessionJson(prefs);
    if (json == null || await slot.read() != null) return const [];
    await slot.write(json);
    return const [];
  }
}

/// The session as the Flutter Friends code stores it; null when the old app had none.
String? friendsSessionJson(SharedPrefsFile prefs) {
  final user = prefs.string('user_id');
  final refresh = prefs.string('refresh_token');
  if (user == null || user.isEmpty || refresh == null || refresh.isEmpty) return null;
  return jsonEncode({
    'accessToken': prefs.string('access_token') ?? '',
    'refreshToken': refresh,
    'expiresAt': prefs.integer('expires_at') ?? 0,
    'userID': user,
  });
}

/// The Friends build's extension: the League session into `yorin.friends.session`.
LegacyImportExtension friendsSessionImportExtension({FlutterSecureStorage storage = const FlutterSecureStorage()}) =>
    FriendsSessionImport(_SecureSlot(storage, 'yorin.friends.session'));

class _SecureSlot implements SecretSlot {
  _SecureSlot(this.storage, this.key);

  final FlutterSecureStorage storage;
  final String key;

  @override
  Future<String?> read() async {
    try {
      return await storage.read(key: key);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> write(String value) => storage.write(key: key, value: value);
}
