/// The saved-server records: no secrets in them (tokens and passwords live in the secure store). Port of the
/// `Codable` records of `JellyfinHub`, `ShareHub`, `SuwayomiHub` and `YorinServerHub`.
library;

import '../../sources/runtime/suwayomi/suwayomi_models.dart';
import '../../sources/runtime/yorin_server/yorin_server_rules.dart';
import 'jellyfin_models.dart';
import 'share_models.dart';

int _now() => DateTime.now().millisecondsSinceEpoch;

String _hostOf(String url) => Uri.tryParse(url)?.host ?? url;

String _afterScheme(String url) {
  final i = url.indexOf('://');
  return i >= 0 ? url.substring(i + 3) : url;
}

/// A Jellyfin or Emby account.
class JellyfinServerRecord {
  const JellyfinServerRecord({
    required this.sourceId,
    required this.kind,
    required this.serverId,
    required this.name,
    required this.url,
    required this.userId,
    required this.userName,
    required this.addedAt,
  });

  final int sourceId;
  final JellyfinServerKind kind;
  final String serverId;
  final String name;
  final String url;
  final String userId;
  final String userName;
  final int addedAt;

  String get host => _hostOf(url);

  /// "Jellyfin · host · user".
  String get subtitle => [kind.title, host, userName].where((s) => s.isNotEmpty).join(' · ');

  Map<String, Object?> toJson() => {
        'sourceID': sourceId,
        'kind': kind.name,
        'serverID': serverId,
        'name': name,
        'url': url,
        'userID': userId,
        'userName': userName,
        'addedAt': addedAt,
      };

  static JellyfinServerRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['sourceID'];
    final url = json['url'];
    if (id is! num || url is! String) return null;
    return JellyfinServerRecord(
      sourceId: id.toInt(),
      kind: JellyfinServerKind.fromRaw(json['kind'] as String?),
      serverId: (json['serverID'] as String?) ?? '',
      name: (json['name'] as String?) ?? _hostOf(url),
      url: url,
      userId: (json['userID'] as String?) ?? '',
      userName: (json['userName'] as String?) ?? '',
      addedAt: (json['addedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// A WebDAV or SMB shared folder.
class ShareRecord {
  const ShareRecord({
    required this.sourceId,
    required this.kind,
    required this.name,
    required this.url,
    required this.userName,
    required this.addedAt,
  });

  final int sourceId;
  final ShareKind kind;
  final String name;

  /// WebDAV: the normalised base URL. SMB: `smb://host[:port]/share[/folder]`.
  final String url;
  final String userName;
  final int addedAt;

  /// Host and path, without the scheme.
  String get location => ShareUrl.decodePercent(_afterScheme(url));

  /// "WebDAV · host/path · user".
  String get subtitle => [kind.title, location, userName].where((s) => s.isNotEmpty).join(' · ');

  Map<String, Object?> toJson() => {
        'sourceID': sourceId,
        'kind': kind.name,
        'name': name,
        'url': url,
        'userName': userName,
        'addedAt': addedAt,
      };

  static ShareRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['sourceID'];
    final url = json['url'];
    if (id is! num || url is! String) return null;
    return ShareRecord(
      sourceId: id.toInt(),
      kind: ShareKind.fromRaw(json['kind'] as String?),
      name: (json['name'] as String?) ?? ShareUrl.shareName(url),
      url: url,
      userName: (json['userName'] as String?) ?? '',
      addedAt: (json['addedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// A Suwayomi server. Its sources are remembered too, so library titles from it keep their source while the server
/// is offline.
class SuwayomiServerRecord {
  const SuwayomiServerRecord({
    required this.serverId,
    required this.name,
    required this.url,
    required this.userName,
    required this.addedAt,
    this.sources = const [],
    this.managedBy,
  });

  final int serverId;
  final String name;
  final String url;
  final String userName;
  final int addedAt;
  final List<SuwayomiSourceInfo> sources;

  /// The Yorin server connection ([YorinServerRecord.serverId]) that added this record; its URL carries no token
  /// (the connection's secure-store token is added when the client is built).
  final int? managedBy;

  /// Host and path, without the scheme.
  String get location => _afterScheme(url);

  /// "Suwayomi · host · user".
  String get subtitle => ['Suwayomi', location, userName].where((s) => s.isNotEmpty).join(' · ');

  SuwayomiServerRecord copyWith({String? name, List<SuwayomiSourceInfo>? sources}) => SuwayomiServerRecord(
        serverId: serverId,
        name: name ?? this.name,
        url: url,
        userName: userName,
        addedAt: addedAt,
        sources: sources ?? this.sources,
        managedBy: managedBy,
      );

  Map<String, Object?> toJson() => {
        'serverID': serverId,
        'name': name,
        'url': url,
        'userName': userName,
        'addedAt': addedAt,
        'sources': [for (final s in sources) s.toJson()],
        'managedBy': ?managedBy,
      };

  static SuwayomiServerRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['serverID'];
    final url = json['url'];
    if (id is! num || url is! String) return null;
    return SuwayomiServerRecord(
      serverId: id.toInt(),
      name: (json['name'] as String?) ?? _hostOf(url),
      url: url,
      userName: (json['userName'] as String?) ?? '',
      addedAt: (json['addedAt'] as num?)?.toInt() ?? 0,
      sources: [
        for (final s in (json['sources'] as List?) ?? const [])
          if (s is Map) SuwayomiSourceInfo.fromJson(s.cast<String, Object?>()),
      ],
      managedBy: (json['managedBy'] as num?)?.toInt(),
    );
  }
}

/// A connected Yorin server. The access key is not here: it lives in the secure store (this device only), so it
/// never reaches backups, sync or logs.
class YorinServerRecord {
  const YorinServerRecord({
    required this.serverId,
    this.remoteId,
    required this.name,
    required this.url,
    required this.addedAt,
    this.version,
    required this.state,
    this.engines = const [],
    this.cloudStreamExtensions,
    this.engineText = const {},
    this.addons = const {},
    this.addonNames = const {},
    this.suwayomiServerId,
    this.animeAddons = const {},
  });

  /// `md5("yorin/<url>")`; the server's own UUID is [remoteId].
  final int serverId;
  final String? remoteId;
  final String name;

  /// Token-free base, `http://host:4610`.
  final String url;
  final int addedAt;
  final String? version;

  /// The state of the last check ([ServerState.name]).
  final String state;

  /// Engines that were usable at the last good check, in `yorin.json` order.
  final List<String> engines;
  final int? cloudStreamExtensions;

  /// Each known engine's line from the last check ("Running", "Downloading (183 MB)"), by engine id.
  final Map<String, String> engineText;

  /// Managed add-on key (`yorin-server://<serverId>/<internalName>`) to the add-on's row key in the add-on store.
  final Map<String, String> addons;

  /// Managed add-on key to its display name.
  final Map<String, String> addonNames;

  /// The Suwayomi record's id (`md5("suwayomi/<url>/suwayomi/")`) once Suwayomi runs.
  final int? suwayomiServerId;

  /// Manifest URL to how the CloudStream extension behind it is anime (`only` or `also`,
  /// [YorinServerRules.animeKind]), from the extensions' types; missing for the ones that aren't.
  final Map<String, String> animeAddons;

  ServerState get parsedState => ServerState.values.asNameMap()[state] ?? ServerState.unreachable;

  bool get isPaused => parsedState.paused;

  /// Yorin Server's CloudStream engine in this iPhone's own extension runtime (iOS `LocalExtensionsHub.cloudStreamURL`),
  /// not another computer. This app has no such runtime, so only a record carried over from the native app matches.
  bool get isOnThisIPhone => YorinServerEnginePort.isEngineLoopback(url);

  /// iOS `LocalExtensionsHub.cloudStreamPort`.
  static const onThisIPhonePort = YorinServerEnginePort.first;

  /// The CloudStream add-on on this phone (Android), not a server the user connected: its record is made by the app,
  /// never saved, and [YorinServerHub.companionBackend] answers for it.
  bool get isCompanion => serverId == companionId;

  /// The fixed id of the add-on's record, beside [onThisIPhonePort]'s: the add-on's own address changes every start.
  static const companionId = 46105;

  /// `host:port`.
  String get location => _afterScheme(url);

  YorinServerRecord copyWith({
    String? remoteId,
    String? name,
    String? version,
    String? state,
    List<String>? engines,
    int? cloudStreamExtensions,
    Map<String, String>? engineText,
    Map<String, String>? addons,
    Map<String, String>? addonNames,
    int? suwayomiServerId,
    Map<String, String>? animeAddons,
  }) =>
      YorinServerRecord(
        serverId: serverId,
        remoteId: remoteId ?? this.remoteId,
        name: name ?? this.name,
        url: url,
        addedAt: addedAt,
        version: version ?? this.version,
        state: state ?? this.state,
        engines: engines ?? this.engines,
        cloudStreamExtensions: cloudStreamExtensions ?? this.cloudStreamExtensions,
        engineText: engineText ?? this.engineText,
        addons: addons ?? this.addons,
        addonNames: addonNames ?? this.addonNames,
        suwayomiServerId: suwayomiServerId ?? this.suwayomiServerId,
        animeAddons: animeAddons ?? this.animeAddons,
      );

  Map<String, Object?> toJson() => {
        'serverID': serverId,
        'remoteID': ?remoteId,
        'name': name,
        'url': url,
        'addedAt': addedAt,
        'version': ?version,
        'state': state,
        'engines': engines,
        'cloudStreamExtensions': ?cloudStreamExtensions,
        'engineText': engineText,
        'addons': addons,
        'addonNames': addonNames,
        'suwayomiServerID': ?suwayomiServerId,
        'animeAddons': animeAddons,
      };

  static Map<String, String> _strings(Object? json) =>
      json is Map ? {for (final e in json.entries) if (e.value is String) '${e.key}': e.value as String} : const {};

  static YorinServerRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['serverID'];
    final url = json['url'];
    if (id is! num || url is! String) return null;
    return YorinServerRecord(
      serverId: id.toInt(),
      remoteId: json['remoteID'] as String?,
      name: (json['name'] as String?) ?? YorinServerRules.defaultName,
      url: url,
      addedAt: (json['addedAt'] as num?)?.toInt() ?? 0,
      version: json['version'] as String?,
      state: (json['state'] as String?) ?? ServerState.unreachable.name,
      engines: [
        for (final e in (json['engines'] as List?) ?? const [])
          if (e is String) e,
      ],
      cloudStreamExtensions: (json['cloudStreamExtensions'] as num?)?.toInt(),
      engineText: _strings(json['engineText']),
      addons: _strings(json['addons']),
      addonNames: _strings(json['addonNames']),
      suwayomiServerId: (json['suwayomiServerID'] as num?)?.toInt(),
      animeAddons: _strings(json['animeAddons']),
    );
  }
}

/// The time a record was made, for [JellyfinServerRecord.addedAt] and friends.
int recordNow() => _now();
