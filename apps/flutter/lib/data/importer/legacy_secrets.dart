/// The native Android app's secrets moved into `flutter_secure_storage` (docs/flutter-rewrite.md section 3,
/// "Secrets"): the Yorin account session and the tracker logins.
///
/// The account session is AES-GCM encrypted with a key that never leaves the Android Keystore
/// (`AndroidKeystoreSecretCipher`, alias `shiori_media_source_settings`), so only native code can decrypt it: the
/// [LegacySecretDecryptor] runs over a method channel the Android embedding answers. Tracker logins are plain
/// private preferences (`__PRIVATE_pref_mangasync_*`, `__PRIVATE_track_token_*`); the ones whose stored form maps
/// cleanly move ([androidTrackerLogin]), the rest are marked expired so Settings asks for a new login instead of
/// failing quietly.
library;

import 'dart:convert';

import 'package:flutter/services.dart';

import '../account/account_session.dart';
import '../settings/settings_store.dart';
import '../tracking/tracker_credentials.dart';
import '../tracking/tracker_id.dart';
import '../tracking/tracking_options.dart' show TrackingKeys;
import 'legacy_settings.dart';
import '../../l10n/l10n.dart';
import 'migration_issue.dart';

/// Decrypts a value the old app encrypted with an Android Keystore key.
abstract interface class LegacySecretDecryptor {
  /// The plain text of [base64] (IV + ciphertext + tag) under the Keystore key [alias]; null when the key or the
  /// value is gone (a restored phone has a new Keystore), never a throw.
  Future<String?> decrypt({required String alias, required String base64});
}

/// [LegacySecretDecryptor] over the `app.yorin/legacy_import` channel (Android only; the Kotlin side is in the
/// integrator's wiring: method `decryptKeystore`, args `{alias, data}`, AES/GCM/NoPadding with a 12-byte IV and a
/// 128-bit tag, never generating a key).
class MethodChannelSecretDecryptor implements LegacySecretDecryptor {
  const MethodChannelSecretDecryptor([this.channel = const MethodChannel('app.yorin/legacy_import')]);

  final MethodChannel channel;

  @override
  Future<String?> decrypt({required String alias, required String base64}) async {
    try {
      return await channel.invokeMethod<String>('decryptKeystore', {'alias': alias, 'data': base64});
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}

/// What the secrets step did.
class SecretsImportResult {
  SecretsImportResult({required this.moved, required this.warnings, this.expiredTrackers = const {}});

  /// Secrets written to secure storage.
  final int moved;
  final List<MigrationIssue> warnings;

  /// Trackers that were logged in on Android and need a new login.
  final Set<TrackerId> expiredTrackers;
}

/// Moves the session and the tracker logins.
class LegacySecretsImporter {
  LegacySecretsImporter({
    required this.decryptor,
    required this.tokens,
    required this.credentials,
    required this.settings,
  });

  final LegacySecretDecryptor decryptor;
  final TokenStore tokens;
  final CredentialStore credentials;
  final SettingsStore settings;

  /// The Keystore alias of `AndroidKeystoreSecretCipher`.
  static const keystoreAlias = 'shiori_media_source_settings';

  Future<SecretsImportResult> apply(LegacyPreferences prefs) async {
    var moved = 0;
    final warnings = <MigrationIssue>[];

    // The Yorin account.
    final encrypted = prefs.account.string('session');
    if (encrypted != null && encrypted.isNotEmpty && await tokens.load() == null) {
      final plain = await decryptor.decrypt(alias: keystoreAlias, base64: encrypted);
      final session = plain == null ? null : androidSessionToFlutter(plain);
      if (session != null) {
        await tokens.save(session);
        moved++;
      } else {
        warnings.add(MigrationIssue(currentL10n().coreImportAccountFailed, area: MigrationArea.account));
      }
    }

    // Trackers (`TrackPreferences.kt:21-47`: `pref_mangasync_username|password|displayname_<id>`, `track_token_<id>`).
    final expired = <TrackerId>{};
    final p = prefs.main;
    for (final tracker in TrackerId.values) {
      final username = p.string('${androidPrivatePrefix}pref_mangasync_username_${tracker.id}') ?? '';
      final password = p.string('${androidPrivatePrefix}pref_mangasync_password_${tracker.id}') ?? '';
      final token = p.string('${androidPrivatePrefix}track_token_${tracker.id}') ?? '';
      final display = p.string('${androidPrivatePrefix}pref_mangasync_displayname_${tracker.id}') ?? '';
      if (username.isEmpty && password.isEmpty && token.isEmpty) continue;
      final key = 'tracker.${tracker.name}';
      if (await credentials.read('$key.token') != null ||
          await credentials.read('$key.oauth') != null ||
          await credentials.read('$key.session') != null) {
        continue;
      }
      final authExpired = p.boolean('${androidPrivatePrefix}pref_tracker_auth_expired_${tracker.id}') ?? false;
      final writes = authExpired
          ? null
          : androidTrackerLogin(tracker, username: username, password: password, display: display, token: token);
      if (writes == null) {
        expired.add(tracker);
        continue;
      }
      for (final MapEntry(:key, :value) in writes.entries) {
        await credentials.write(key, value);
      }
      if (tracker == TrackerId.aniList) {
        final format = p.string('anilist_score_type');
        if (format != null && format.isNotEmpty) await credentials.write('$key.score_type', format);
      }
      moved++;
    }
    if (expired.isNotEmpty) {
      final stored = settings.get(TrackingKeys.expiredLogins);
      final ids = {...stored, for (final t in expired) '${t.id}'}.toList()..sort();
      await settings.set(TrackingKeys.expiredLogins, ids);
      warnings.add(MigrationIssue(currentL10n().coreImportLogInAgain, area: MigrationArea.trackers, items: [for (final t in expired) t.title]));
    }
    return SecretsImportResult(moved: moved, warnings: warnings, expiredTrackers: expired);
  }
}

/// Android's `Session` JSON (`accessToken`, `refreshToken`, `expiresAt` in ms, `userId`, `email`, `name`,
/// `avatarUrl`) as the Flutter [AccountSession]; null when it isn't one.
AccountSession? androidSessionToFlutter(String json) {
  final Object? decoded;
  try {
    decoded = jsonDecode(json);
  } on FormatException {
    return null;
  }
  if (decoded is! Map) return null;
  final access = decoded['accessToken'], refresh = decoded['refreshToken'], user = decoded['userId'];
  final expires = decoded['expiresAt'];
  if (access is! String || refresh is! String || user is! String || expires is! num) return null;
  return AccountSession(
    accessToken: access,
    refreshToken: refresh,
    expiresAt: DateTime.fromMillisecondsSinceEpoch(expires.toInt()),
    userId: user,
    email: decoded['email'] as String?,
    providerName: decoded['name'] as String?,
    providerAvatar: decoded['avatarUrl'] as String?,
  );
}

Map<String, Object?>? _jsonObject(String text) {
  if (text.isEmpty) return null;
  try {
    final decoded = jsonDecode(text);
    return decoded is Map ? decoded.cast<String, Object?>() : null;
  } on FormatException {
    return null;
  }
}

num? _num(Object? v) => v is num ? v : (v is String ? num.tryParse(v) : null);

/// What the native Android tracker login becomes in the Flutter credential store: `tracker.<name>.<field>` to value;
/// null when it cannot move (the tracker then asks for a new login). [username], [password] and [display] are the
/// private `pref_mangasync_*` values of `BaseTracker.saveCredentials` / `saveDisplayUsername`, [token] the
/// `track_token_<id>` JSON of the tracker's own `*OAuth` class. What each tracker saves in them:
///
/// - AniList `Anilist.kt:246`: user id, access token. MAL `MyAnimeList.kt:157`: user name, access token (+ `MALOAuth`
///   with `created_at` in seconds; Flutter's `_MalOAuth.created_at` is milliseconds).
/// - Kitsu `Kitsu.kt:206`: login name, user id (+ `KitsuOAuth`, the same keys Flutter keeps). Shikimori
///   `Shikimori.kt:140`: user id, token (+ `SMOAuth`, `created_at` + `expires_in` become `expires_at`). Bangumi
///   `Bangumi.kt:123`: user name, token (+ `BGMOAuth`). Hikka `Hikka.kt:169`: reference, token (+ `HKOAuth`: `secret`,
///   `expiration`). MangaUpdates `MangaUpdates.kt:135`: user id, session token. MangaBaka `MangaBaka.kt:147` and
///   Comick `Comick.kt:110`: `user`, token (+ `MangaBakaOAuth`/`ComickOAuth`: `access_token`, `refresh_token`,
///   `expires_at`, the keys Flutter's `OAuthTokens` reads).
/// - Komga, Kavita and Suwayomi (`saveCredentials("user", "pass")`) hold no login of their own: they use the source
///   extension's server settings, which Flutter's server trackers do not read.
Map<String, String>? androidTrackerLogin(
  TrackerId tracker, {
  required String username,
  required String password,
  required String display,
  required String token,
}) {
  final key = 'tracker.${tracker.name}';
  final oauth = _jsonObject(token);
  final access = oauth?['access_token'];
  final name = display.isNotEmpty ? display : username;
  switch (tracker) {
    case TrackerId.aniList:
      final bearer = password.isNotEmpty ? password : (access is String ? access : '');
      if (bearer.isEmpty || int.tryParse(username) == null) return null;
      // `Anilist.login` saves (user id, access token); the token is a year-long implicit grant.
      return {'$key.token': bearer, '$key.user_id': username};
    case TrackerId.myAnimeList:
      final created = _num(oauth?['created_at']);
      final expiresIn = _num(oauth?['expires_in']);
      if (access is! String || created == null || expiresIn == null || username.isEmpty) return null;
      return {
        '$key.oauth': jsonEncode({
          'refresh_token': '${oauth!['refresh_token'] ?? ''}',
          'access_token': access,
          'token_type': 'Bearer',
          'created_at': created.toInt() * 1000,
          'expires_in': expiresIn.toInt(),
        }),
        '$key.user_name': username,
      };
    case TrackerId.kitsu:
      if (access is! String || password.isEmpty) return null;
      return {
        '$key.oauth': jsonEncode({
          'access_token': access,
          'refresh_token': oauth!['refresh_token'],
          'created_at': _num(oauth['created_at'])?.toInt(),
          'expires_in': _num(oauth['expires_in'])?.toInt(),
          'token_type': 'Bearer',
        }),
        '$key.user_id': password,
        '$key.user_name': name,
      };
    case TrackerId.shikimori:
    case TrackerId.bangumi:
      final created = _num(oauth?['created_at']);
      final expiresIn = _num(oauth?['expires_in']);
      if (access is! String || created == null || expiresIn == null) return null;
      final needsId = tracker == TrackerId.shikimori;
      if (username.isEmpty) return null;
      return {
        '$key.oauth': jsonEncode({
          'access_token': access,
          'refresh_token': oauth!['refresh_token'],
          'expires_at': created.toInt() + expiresIn.toInt(),
        }),
        if (needsId) '$key.user_id': username,
        '$key.user_name': name,
      };
    case TrackerId.hikka:
      final secret = oauth?['secret'];
      if (secret is! String || secret.isEmpty) return null;
      return {
        '$key.token': secret,
        '$key.expiration': '${_num(oauth!['expiration'])?.toInt() ?? 0}',
        '$key.user_name': name,
      };
    case TrackerId.mangaUpdates:
      if (password.isEmpty) return null;
      return {'$key.session': password, '$key.user_name': name};
    case TrackerId.mangaBaka:
    case TrackerId.comick:
      final expiresAt = _num(oauth?['expires_at']);
      if (access is! String || expiresAt == null) return null;
      return {
        '$key.oauth': jsonEncode({
          'access_token': access,
          'refresh_token': oauth!['refresh_token'],
          'expires_at': expiresAt.toInt(),
        }),
        '$key.user_name': name,
      };
    default:
      return null;
  }
}
