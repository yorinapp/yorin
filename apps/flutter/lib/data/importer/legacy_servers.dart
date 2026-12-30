/// The native Android app's server lists and their Keystore-encrypted passwords and tokens, moved where the Flutter
/// hubs read them (`features/servers/server_store.dart`, `features/novels/books/book_servers.dart`):
///
/// | Native (Android)                                                   | Flutter                                              |
/// | ------------------------------------------------------------------ | ---------------------------------------------------- |
/// | `__APP_STATE_pref_media_servers` (`JellyfinBindings.kt:39`)        | `media.servers` (`ServerKeys.jellyfin`)              |
/// | `__APP_STATE_jellyfin_device_id` (`JellyfinBindings.kt:40`)        | `media.servers.deviceID`                             |
/// | `jellyfin_tokens.xml`, `<sourceId>` (`JellyfinBindings.kt:49`)     | secure `servers.jellyfin.token.<sourceId>`           |
/// | `__APP_STATE_pref_media_shares` (`SharesBindings.kt:30`)           | `media.shares`                                       |
/// | `share_passwords.xml`, `<sourceId>` (`SharesBindings.kt:36`)       | secure `servers.share.password.<sourceId>`           |
/// | `__APP_STATE_pref_suwayomi_servers` (`SuwayomiBindings.kt:31`)     | `manga.suwayomi.servers`                             |
/// | `suwayomi_passwords.xml`, `suwayomi.password.<id>`                 | secure `servers.suwayomi.password.<id>`              |
/// | `__APP_STATE_pref_yorin_servers` (`YorinServerBindings.kt:62`)     | `yorin.servers`                                      |
/// | `yorin_server_tokens.xml`, `yorinServer.token.<id>`                | secure `servers.yorinserver.token.<id>`              |
/// | `__APP_STATE_pref_opds_servers` (`OpdsBindings.kt:23`)             | `novel.bookServers`                                  |
/// | `opds_passwords.xml`, `opds.password.<sourceId>`                   | secure `servers.novel.book.secret.<sourceId>`        |
///
/// The records are Kotlin `@Serializable` data classes (camelCase `sourceId`, `userId`, `baseUrl`, ...); Flutter keeps
/// the iOS spellings (`sourceID`, `userID`, `url`, ...), so each record goes through the Flutter model's `fromJson`
/// and `toJson`. Nothing the Flutter app already holds is overwritten: records merge by id, secrets are written only
/// when absent. A Yorin server's managed add-ons are not copied (their row keys belong to the add-on store); the
/// first check of the server on start re-syncs them (`YorinServerHub.refreshAll`).
library;

import 'dart:convert';

import '../../domain/novels/novel_ids.dart';
import '../../features/novels/books/book_servers.dart';
import '../../features/servers/server_records.dart';
import '../../features/servers/server_store.dart';
import '../../l10n/l10n.dart';
import '../../sources/runtime/yorin_server/yorin_server_rules.dart' show ServerState;
import 'android_importer.dart';
import 'legacy_secrets.dart';
import 'legacy_settings.dart' show LegacyPreferences, androidAppStatePrefix;
import 'shared_prefs_xml.dart';
import 'migration_issue.dart';

/// Jellyfin or Emby account: Kotlin `ServerRecord` -> the iOS-shaped record JSON; null when it is not one.
Map<String, Object?>? jellyfinRecordFromAndroid(Object? json) {
  if (json is! Map) return null;
  final id = json['sourceId'], url = json['url'];
  if (id is! num || url is! String) return null;
  return JellyfinServerRecord.fromJson({
    'sourceID': id,
    'kind': json['kind'],
    'serverID': json['serverId'],
    'name': json['name'],
    'url': url,
    'userID': json['userId'],
    'userName': json['userName'],
    'addedAt': json['addedAt'],
  })?.toJson();
}

/// WebDAV or SMB share: Kotlin `ShareRecord`.
Map<String, Object?>? shareRecordFromAndroid(Object? json) {
  if (json is! Map) return null;
  final id = json['sourceId'], url = json['url'];
  if (id is! num || url is! String) return null;
  return ShareRecord.fromJson({
    'sourceID': id,
    'kind': json['kind'],
    'name': json['name'],
    'url': url,
    'userName': json['userName'],
    'addedAt': json['addedAt'],
  })?.toJson();
}

/// Suwayomi server: Kotlin `SuwayomiServerRecord` (`yorinServerId` is Flutter's `managedBy`).
Map<String, Object?>? suwayomiRecordFromAndroid(Object? json) {
  if (json is! Map) return null;
  final id = json['serverId'], url = json['url'];
  if (id is! num || url is! String) return null;
  return SuwayomiServerRecord.fromJson({
    'serverID': id,
    'name': json['name'],
    'url': url,
    'userName': json['userName'],
    'addedAt': json['addedAt'],
    'sources': json['sources'],
    'managedBy': json['yorinServerId'],
  })?.toJson();
}

/// Yorin server: Kotlin `YorinServerRecord` (`baseUrl` is `url`). The state starts as "unreachable" until the first
/// check; the managed add-ons and Mihon sources are rebuilt by that check.
Map<String, Object?>? yorinServerRecordFromAndroid(Object? json) {
  if (json is! Map) return null;
  final id = json['serverId'], url = json['baseUrl'];
  if (id is! num || url is! String) return null;
  return YorinServerRecord.fromJson({
    'serverID': id,
    'remoteID': json['remoteId'],
    'name': json['name'],
    'url': url,
    'addedAt': json['addedAt'],
    'state': ServerState.unreachable.name,
    'engines': json['engines'],
  })?.toJson();
}

/// An Android OPDS record (`name`, `url` = the catalog's start page, `user`, `addedAt`) as a Flutter [BookServer],
/// with the Kavita API key when the address carries one. The preset is recognised from the start page so the edit
/// sheet shows the right fields; whatever the preset, the start page (and so the source id, which library entries
/// carry) comes out the same as Android's.
({BookServer server, String? key})? opdsRecordFromAndroid(Object? json) {
  if (json is! Map) return null;
  final url = json['url'], user = (json['user'] as String?) ?? '';
  if (url is! String || url.isEmpty) return null;
  final addedAt = (json['addedAt'] as num?)?.toInt() ?? 0;

  BookServerPreset preset = BookServerPreset.other;
  var address = url;
  String? key;
  if (url == BookServer.standardEbooksStart) {
    preset = BookServerPreset.standardEbooks;
  } else if (RegExp(r'^(.+)/api/opds/([^/]+)$').firstMatch(url) case final kavita?) {
    preset = BookServerPreset.kavita;
    address = kavita.group(1)!;
    key = kavita.group(2);
  } else if (url.endsWith('/opds/v1.2/catalog')) {
    preset = BookServerPreset.komga;
    address = url.substring(0, url.length - '/opds/v1.2/catalog'.length);
  } else if (url.endsWith('/opds') && url.length > '/opds'.length) {
    preset = BookServerPreset.calibreWeb;
    address = url.substring(0, url.length - '/opds'.length);
  }
  if (BookServer.startUrlFor(preset, address, key ?? '') != url) {
    preset = BookServerPreset.other;
    address = url;
    key = null;
  }
  final server = BookServer(
    sourceId: NovelIds.opdsSourceId(url, user: user),
    preset: preset,
    name: (json['name'] as String?)?.trim().isNotEmpty == true ? (json['name'] as String) : BookServer.defaultName(preset, address),
    address: address,
    userName: user,
    addedAt: addedAt,
  );
  return (server: server, key: key);
}

List<Object?> _list(String? text) {
  if (text == null || text.isEmpty) return const [];
  try {
    final decoded = jsonDecode(text);
    return decoded is List ? decoded : const [];
  } on FormatException {
    return const [];
  }
}

/// A preference of the old app that is app state (`__APP_STATE_` prefix), read with or without the prefix.
String? _appState(SharedPrefsFile file, String key) => file.string('$androidAppStatePrefix$key') ?? file.string(key);

/// A native server record's name, else its address without the sign-in part.
String legacyServerName(Object? item) {
  if (item is! Map) return '?';
  if (item['name'] case final String name when name.trim().isNotEmpty) return name;
  final url = Uri.tryParse('${item['url'] ?? item['baseUrl'] ?? ''}');
  return url == null || url.host.isEmpty ? '?' : url.host;
}

/// Moves the server lists and their secrets. Runs after the database and settings; failures are warnings.
class LegacyServersImport implements LegacyImportExtension {
  LegacyServersImport({required this.decryptor, required this.prefs, required this.secrets});

  final LegacySecretDecryptor decryptor;

  /// Where the Flutter server lists live (`SharedServerPrefs`).
  final ServerPrefs prefs;

  /// Where the Flutter server secrets live (`SecureServerSecretStore`, which adds the `servers.` prefix).
  final ServerSecretStore secrets;

  @override
  String get name => currentL10n().coreImportServersName;

  /// Records written, secrets written and secrets that could not be read, for tests and the notice.
  int records = 0;
  int secretsMoved = 0;

  @override
  Future<List<MigrationIssue>> apply(AndroidImportPaths paths) async {
    final main = LegacyPreferences.read(paths.sharedPrefsDir, packageName: paths.packageName).main;
    final lost = <String>[];
    final dropped = <String>[];

    /// The native list under [key]; a list that is not readable JSON is reported whole.
    List<Object?> records(String key, String kind) {
      final text = _appState(main, key);
      if (text == null || text.isEmpty) return const [];
      try {
        if (jsonDecode(text) case final List<Object?> list) return list;
      } on FormatException {
        // Reported below.
      }
      dropped.add(currentL10n().coreImportServerListOf(kind));
      return const [];
    }

    /// [item] converted, or named in [dropped].
    T? convert<T>(Object? item, T? Function(Object?) with_) {
      T? record;
      try {
        record = with_(item);
      } on Object {
        record = null;
      }
      if (record == null) dropped.add(legacyServerName(item));
      return record;
    }

    Future<List<Map<String, Object?>>> merge(String target, String native, String kind, Map<String, Object?>? Function(Object?) with_, String idField) async {
      final converted = [for (final item in records(native, kind)) ?convert(item, with_)];
      await _mergeInto(target, converted, idField);
      return converted;
    }

    Future<void> secret(String file, String nativeKey, String target, Object? server) async {
      final encrypted = SharedPrefsFile.read(paths.sharedPrefsDir, file).string(nativeKey);
      if (encrypted == null || encrypted.isEmpty || await secrets.read(target) != null) return;
      final plain = await decryptor.decrypt(alias: LegacySecretsImporter.keystoreAlias, base64: encrypted);
      if (plain == null || plain.isEmpty) {
        lost.add('${server ?? nativeKey}');
        return;
      }
      await secrets.write(target, plain);
      secretsMoved++;
    }

    // Jellyfin and Emby.
    final jellyfin = await merge(ServerKeys.jellyfin, 'pref_media_servers', 'Jellyfin', jellyfinRecordFromAndroid, 'sourceID');
    for (final record in jellyfin) {
      final id = (record['sourceID'] as num).toInt();
      await secret('jellyfin_tokens', '$id', ServerKeys.jellyfinToken(id), record['name']);
    }
    // A token is tied to the device id it was issued to: keep the id.
    final device = _appState(main, 'jellyfin_device_id');
    if (jellyfin.isNotEmpty && device != null && device.isNotEmpty && (prefs.read(ServerKeys.deviceId) ?? '').isEmpty) {
      await prefs.write(ServerKeys.deviceId, device);
    }

    // WebDAV and SMB shares.
    final shares = await merge(ServerKeys.shares, 'pref_media_shares', 'WebDAV', shareRecordFromAndroid, 'sourceID');
    for (final record in shares) {
      final id = (record['sourceID'] as num).toInt();
      await secret('share_passwords', '$id', ServerKeys.sharePassword(id), record['name']);
    }

    // Suwayomi.
    final suwayomi = await merge(ServerKeys.suwayomi, 'pref_suwayomi_servers', 'Suwayomi', suwayomiRecordFromAndroid, 'serverID');
    for (final record in suwayomi) {
      final id = (record['serverID'] as num).toInt();
      await secret('suwayomi_passwords', 'suwayomi.password.$id', ServerKeys.suwayomiPassword(id), record['name']);
    }

    // Yorin servers.
    final yorin = await merge(ServerKeys.yorin, 'pref_yorin_servers', 'Yorin', yorinServerRecordFromAndroid, 'serverID');
    for (final record in yorin) {
      final id = (record['serverID'] as num).toInt();
      await secret('yorin_server_tokens', 'yorinServer.token.$id', ServerKeys.yorinToken(id), record['name']);
    }

    // OPDS book servers.
    final opds = <Map<String, Object?>>[];
    for (final item in records('pref_opds_servers', 'OPDS')) {
      final converted = convert(item, opdsRecordFromAndroid);
      if (converted == null) continue;
      opds.add(converted.server.toJson());
      final id = converted.server.sourceId;
      final target = bookServerSecretKey(id);
      if (converted.key != null) {
        // Kavita: the API key is the end of the start page; Android has no separate password.
        if (await secrets.read(target) == null) {
          await secrets.write(target, converted.key!);
          secretsMoved++;
        }
      } else {
        await secret('opds_passwords', 'opds.password.$id', target, converted.server.name);
      }
    }
    await _mergeInto(bookServersKey, opds, 'sourceID');

    return [
      if (dropped.isNotEmpty)
        MigrationIssue(currentL10n().coreImportServersFailed(dropped.length), area: MigrationArea.servers, items: dropped),
      if (lost.isNotEmpty)
        MigrationIssue(currentL10n().coreImportServerSecretsFailed(lost.length), area: MigrationArea.servers, items: lost),
    ];
  }

  /// Merges the [converted] native records into the Flutter list at [key]; Flutter's own entries win.
  Future<void> _mergeInto(String key, List<Map<String, Object?>> converted, String idField) async {
    if (converted.isEmpty) return;
    final existing = [
      for (final item in _list(prefs.read(key)))
        if (item is Map) item.cast<String, Object?>(),
    ];
    final known = {for (final r in existing) r[idField]};
    final added = [
      for (final r in converted)
        if (known.add(r[idField])) r,
    ];
    if (added.isEmpty) return;
    records += added.length;
    await prefs.write(key, jsonEncode([...existing, ...added]));
  }
}
