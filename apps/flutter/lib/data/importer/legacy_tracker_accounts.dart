/// The tracker logins of the native Android app that do not live in the `pref_mangasync_*` preferences
/// ([LegacySecretsImporter] moves those): Hardcover, Novel Updates, NovelList, Trakt and Simkl.
///
/// | Native (Android)                                                              | Flutter                                       |
/// | ----------------------------------------------------------------------------- | --------------------------------------------- |
/// | `hardcover_account.xml` `token` (Keystore), `user_id` (long), `username` (`HardcoverTracker.kt:26-59`) | `tracker.hardcover.token`, `.user_id`, `.user_name` |
/// | `novelupdates_account.xml` `secret` (Keystore) (`WebLoginAccount.kt:17-39`)   | `tracker.novelUpdates.secret`                 |
/// | `novellist_account.xml` `secret` (Keystore), `novellist_ids.xml` uuids (`NovelListApi.kt:277`) | `tracker.novelList.secret`, `.ids` (JSON) |
/// | `__PRIVATE_trakt_access_token`, `_refresh_token`, `_expires_at` (ms), `_username`, `_login_redirect` (`TraktAccount.kt:13-19`) | secure `tracker.trakt.oauth` (JSON), `trakt_user_name`, `trakt_login_redirect` in the preferences |
/// | `__PRIVATE_simkl_access_token`, `_username` (`SimklAccount.kt:10-11`)         | secure `tracker.simkl.token`, `simkl_user_name` |
///
/// Never overwrites a login the Flutter app already holds.
library;

import 'dart:convert';

import '../../features/servers/server_store.dart' show ServerPrefs;
import '../../l10n/l10n.dart';
import '../tracking/tracker_credentials.dart';
import 'android_importer.dart';
import 'legacy_secrets.dart';
import 'legacy_settings.dart' show LegacyPreferences, androidPrivatePrefix;
import 'shared_prefs_xml.dart';
import 'migration_issue.dart';

class LegacyTrackerAccountsImport implements LegacyImportExtension {
  LegacyTrackerAccountsImport({required this.decryptor, required this.credentials, required this.prefs});

  final LegacySecretDecryptor decryptor;
  final CredentialStore credentials;

  /// The Flutter `shared_preferences` (raw keys), where the Trakt and Simkl user names live.
  final ServerPrefs prefs;

  @override
  String get name => currentL10n().coreImportTrackerLoginsName;

  /// Logins written (for tests).
  int moved = 0;

  @override
  Future<List<MigrationIssue>> apply(AndroidImportPaths paths) async {
    final main = LegacyPreferences.read(paths.sharedPrefsDir, packageName: paths.packageName).main;
    final lost = <String>[];

    Future<String?> decrypted(String file, String key) async {
      final encrypted = SharedPrefsFile.read(paths.sharedPrefsDir, file).string(key);
      if (encrypted == null || encrypted.isEmpty) return null;
      final plain = await decryptor.decrypt(alias: LegacySecretsImporter.keystoreAlias, base64: encrypted);
      return plain == null || plain.isEmpty ? '' : plain;
    }

    Future<bool> write(String key, String value) async {
      if (await credentials.read(key) != null) return false;
      await credentials.write(key, value);
      return true;
    }

    // Hardcover.
    final hardcover = SharedPrefsFile.read(paths.sharedPrefsDir, 'hardcover_account');
    final hardcoverToken = await decrypted('hardcover_account', 'token');
    if (hardcoverToken == '') lost.add('Hardcover');
    if (hardcoverToken != null && hardcoverToken.isNotEmpty && await write('tracker.hardcover.token', hardcoverToken)) {
      final id = hardcover.values['user_id'];
      if (id is int && id > 0) await credentials.write('tracker.hardcover.user_id', '$id');
      final user = hardcover.string('username');
      if (user != null && user.isNotEmpty) await credentials.write('tracker.hardcover.user_name', user);
      moved++;
    }

    // Novel Updates and NovelList: the site's session secret.
    for (final (file, key, title) in const [
      ('novelupdates_account', 'tracker.novelUpdates.secret', 'Novel Updates'),
      ('novellist_account', 'tracker.novelList.secret', 'NovelList'),
    ]) {
      final secret = await decrypted(file, 'secret');
      if (secret == '') lost.add(title);
      if (secret != null && secret.isNotEmpty && await write(key, secret)) moved++;
    }
    // The uuids behind NovelList's numeric ids: plain, `remoteId` -> uuid.
    final ids = SharedPrefsFile.read(paths.sharedPrefsDir, 'novellist_ids');
    if (ids.values.isNotEmpty && await credentials.read('tracker.novelList.ids') == null) {
      await credentials.write('tracker.novelList.ids', jsonEncode({
        for (final e in ids.values.entries)
          if (e.value is String && int.tryParse(e.key) != null) e.key: e.value,
      }));
    }

    // Trakt (`TraktAccount`).
    String? priv(String key) => main.string('$androidPrivatePrefix$key') ?? main.string(key);
    final traktAccess = priv('trakt_access_token');
    if (traktAccess != null && traktAccess.isNotEmpty) {
      final expires = main.values['${androidPrivatePrefix}trakt_expires_at'] ?? main.values['trakt_expires_at'];
      final stored = await write(
        'tracker.trakt.oauth',
        jsonEncode({
          'accessToken': traktAccess,
          'refreshToken': priv('trakt_refresh_token') ?? '',
          'expiresAt': expires is num ? expires.toInt() : 0,
        }),
      );
      if (stored) {
        moved++;
        await _putRaw('trakt_user_name', priv('trakt_username'));
        await _putRaw('trakt_login_redirect', priv('trakt_login_redirect'));
      }
    }

    // Simkl (`SimklAccount`).
    final simklToken = priv('simkl_access_token');
    if (simklToken != null && simklToken.isNotEmpty && await write('tracker.simkl.token', simklToken)) {
      moved++;
      await _putRaw('simkl_user_name', priv('simkl_username'));
    }

    return [if (lost.isNotEmpty) MigrationIssue(currentL10n().coreImportLogInAgain, area: MigrationArea.trackers, items: [...lost])];
  }

  Future<void> _putRaw(String key, String? value) async {
    if (value == null || value.isEmpty || (prefs.read(key) ?? '').isNotEmpty) return;
    await prefs.write(key, value);
  }
}
