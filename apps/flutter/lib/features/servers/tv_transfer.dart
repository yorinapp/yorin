/// Send to TV: the phone side of "Set up from your phone" (port of `MangaCore/TVTransfer.swift` and
/// `SendToTVView.swift`'s sender). The Android TV app shows a QR code with
/// `yorin-transfer://<ip>:<port>?t=<token>&k=<base64url key>&v=1`; the phone posts one payload to
/// `http://<ip>:<port>/transfer`, sealed with AES-256-GCM (`nonce || ciphertext || tag`, the AAD
/// `yorin-transfer/v1:<token>`) and the token in `X-Yorin-Token`. The JSON names are the Android `TransferPayload`'s;
/// fields only get added, never renamed.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import 'lan_crypto.dart';

/// A parsed `yorin-transfer://` code.
class TvTransferInvite {
  const TvTransferInvite({required this.host, required this.port, required this.token, required this.key});

  static const scheme = 'yorin-transfer';
  static const version = '1';
  static const tokenHeader = 'X-Yorin-Token';

  final String host;
  final int port;
  final String token;
  final Uint8List key;

  /// Null for anything that isn't a version-1 Yorin transfer code.
  static TvTransferInvite? parse(String text) {
    final uri = Uri.tryParse(text.trim());
    if (uri == null || uri.scheme != scheme || uri.host.isEmpty || !uri.hasPort || uri.port < 1 || uri.port > 65535) return null;
    final query = uri.queryParameters;
    final token = query['t'];
    final key = query['k'] == null ? null : decodeBase64Url(query['k']!);
    if (query['v'] != version || token == null || token.isEmpty || key == null || key.length != 32) return null;
    return TvTransferInvite(host: uri.host, port: uri.port, token: token, key: key);
  }

  static Uint8List? decodeBase64Url(String text) {
    var value = text.replaceAll('-', '+').replaceAll('_', '/').replaceAll('=', '');
    value += '=' * ((4 - value.length % 4) % 4);
    try {
      return base64.decode(value);
    } on FormatException {
      return null;
    }
  }

  Uri get endpoint => Uri(scheme: 'http', host: host, port: port, path: '/transfer');

  Uint8List seal(List<int> plain, {List<int>? nonce}) => TvTransferCrypto.seal(plain, key: key, token: token, nonce: nonce);
}

abstract final class TvTransferCrypto {
  static List<int> aad(String token) => utf8.encode('yorin-transfer/v1:$token');

  /// `nonce || ciphertext || tag`.
  static Uint8List seal(List<int> plain, {required List<int> key, required String token, List<int>? nonce}) {
    final random = Random.secure();
    final n = nonce ?? List<int>.generate(12, (_) => random.nextInt(256));
    final box = AesGcm(key).seal(plain, nonce: n, aad: aad(token));
    return Uint8List(12 + box.length)
      ..setRange(0, 12, n)
      ..setRange(12, 12 + box.length, box);
  }

  static Uint8List? open(List<int> sealed, {required List<int> key, required String token}) {
    if (sealed.length < 28) return null;
    return AesGcm(key).open(sealed.sublist(12), nonce: sealed.sublist(0, 12), aad: aad(token));
  }
}

/// A tracker login. `expiresAt` in milliseconds since 1970; `createdAt` and `expiresIn` in seconds.
class TvTransferTracker {
  const TvTransferTracker({
    required this.id,
    required this.accessToken,
    this.refreshToken,
    this.expiresAt,
    this.createdAt,
    this.expiresIn,
    this.tokenType,
    this.userId,
    this.userName,
    this.redirect,
  });

  /// "anilist", "kitsu", "mangaupdates", "trakt", "simkl".
  final String id;
  final String accessToken;
  final String? refreshToken;
  final int? expiresAt;
  final int? createdAt;
  final int? expiresIn;
  final String? tokenType;
  final String? userId;
  final String? userName;
  final String? redirect;

  Map<String, Object?> toJson() => {
        'id': id,
        'accessToken': accessToken,
        if (refreshToken != null) 'refreshToken': refreshToken,
        if (expiresAt != null) 'expiresAt': expiresAt,
        if (createdAt != null) 'createdAt': createdAt,
        if (expiresIn != null) 'expiresIn': expiresIn,
        if (tokenType != null) 'tokenType': tokenType,
        if (userId != null) 'userId': userId,
        if (userName != null) 'userName': userName,
        if (redirect != null) 'redirect': redirect,
      };
}

/// A Stremio add-on in the user's order.
class TvTransferAddon {
  const TvTransferAddon({required this.url, required this.manifest, required this.enabled, this.animeUse});
  final String url;

  /// The manifest JSON as fetched.
  final String manifest;
  final bool enabled;
  final bool? animeUse;

  Map<String, Object?> toJson() => {'url': url, 'manifest': manifest, 'enabled': enabled, if (animeUse != null) 'animeUse': animeUse};
}

class TvTransferMangaSource {
  const TvTransferMangaSource({required this.id, required this.name});
  final int id;
  final String name;
  Map<String, Object?> toJson() => {'id': id, 'name': name};
}

class TvTransferMediaRepo {
  const TvTransferMediaRepo({required this.url, required this.name, required this.kind, this.signingKey});
  final String url;
  final String name;
  final String kind;
  final String? signingKey;
  Map<String, Object?> toJson() => {'url': url, 'name': name, 'kind': kind, if (signingKey != null) 'signingKey': signingKey};
}

/// A setting's value as JSON text; secret ones stay encrypted on the TV.
class TvTransferSetting {
  const TvTransferSetting({required this.key, required this.value, required this.secret});
  final String key;
  final String value;
  final bool secret;
  Map<String, Object?> toJson() => {'key': key, 'value': value, 'secret': secret};
}

class TvTransferMediaSource {
  const TvTransferMediaSource({required this.sourceId, required this.key, required this.name, required this.repoUrl, this.settings = const []});
  final int sourceId;

  /// The source's id in its repo.
  final String key;
  final String name;
  final String repoUrl;
  final List<TvTransferSetting> settings;
  Map<String, Object?> toJson() => {
        'sourceId': sourceId,
        'key': key,
        'name': name,
        'repoUrl': repoUrl,
        'settings': [for (final s in settings) s.toJson()],
      };
}

/// The payload, as the Android app's `TransferPayload`.
class TvTransferPayload {
  const TvTransferPayload({
    required this.from,
    required this.device,
    this.backup,
    this.trackers = const [],
    this.addons = const [],
    this.needsLogin = const [],
    this.mangaSources = const [],
    this.mediaSourceRepos = const [],
    this.mediaSources = const [],
    this.skipped = const [],
  });

  /// "ios" for an iPhone, "flutter" elsewhere: neutral logins and a backup, no Android preferences.
  final String from;
  final String device;

  /// The full backup (gzipped `.tachibk`).
  final Uint8List? backup;
  final List<TvTransferTracker> trackers;
  final List<TvTransferAddon> addons;

  /// Trackers whose login can't move to the TV (log in there).
  final List<String> needsLogin;
  final List<TvTransferMangaSource> mangaSources;
  final List<TvTransferMediaRepo> mediaSourceRepos;
  final List<TvTransferMediaSource> mediaSources;
  final List<String> skipped;

  Map<String, Object?> toJson() => {
        'v': 1,
        'from': from,
        'device': device,
        'backup': backup == null ? null : base64.encode(backup!),
        'settings': false,
        'trackers': [for (final t in trackers) t.toJson()],
        'addons': [for (final a in addons) a.toJson()],
        'needsLogin': needsLogin,
        'mangaSources': [for (final s in mangaSources) s.toJson()],
        'mediaSourceRepos': [for (final r in mediaSourceRepos) r.toJson()],
        'mediaSources': [for (final s in mediaSources) s.toJson()],
        'skipped': skipped,
      };

  Uint8List encoded() => Uint8List.fromList(utf8.encode(jsonEncode(toJson())));
}

/// What the user picked on the choose step.
class TvTransferChoice {
  const TvTransferChoice({
    this.library = true,
    this.trackers = true,
    this.addons = true,
    this.mediaSources = true,
    this.mangaSources = true,
  });
  final bool library;
  final bool trackers;
  final bool addons;
  final bool mediaSources;
  final bool mangaSources;

  bool get isEmpty => !library && !trackers && !addons && !mediaSources && !mangaSources;

  TvTransferChoice copyWith({bool? library, bool? trackers, bool? addons, bool? mediaSources, bool? mangaSources}) => TvTransferChoice(
        library: library ?? this.library,
        trackers: trackers ?? this.trackers,
        addons: addons ?? this.addons,
        mediaSources: mediaSources ?? this.mediaSources,
        mangaSources: mangaSources ?? this.mangaSources,
      );
}

/// The app's data the transfer reads. The integrator implements it over the backup service, the tracker stores, the
/// Stremio hub, the media source manager and the manga source list, and overrides [tvTransferSourceProvider].
abstract interface class TvTransferSource {
  /// This device's name for the TV's summary.
  String get deviceName;

  /// "ios" or "flutter" (the payload's `from`).
  String get platform;

  /// The full backup (gzipped `.tachibk`, as the backup export writes it).
  Future<Uint8List> backup();

  /// The tracker logins that can move, and the names of those that can't (MyAnimeList's belong to this app's client
  /// ID; Android can't refresh them).
  Future<({List<TvTransferTracker> logins, List<String> needsLogin})> trackerLogins();

  /// Stremio add-ons that are set up, in the user's order.
  Future<List<TvTransferAddon>> addons();

  /// The anime / video source repositories and the installed sources with their settings.
  Future<({List<TvTransferMediaRepo> repos, List<TvTransferMediaSource> sources})> mediaSources();

  Future<List<TvTransferMangaSource>> mangaSources();

  /// Which logins stay behind, for the choose step's footer.
  Future<String> footer();
}

final tvTransferSourceProvider = Provider<TvTransferSource?>((ref) => null);

class TvTransferError implements Exception {
  const TvTransferError(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract final class TvTransferSender {
  /// The footer text of the choose step.
  static String footerText({required bool malLoggedIn}) {
    final l10n = currentL10n();
    var text = l10n.serversTvFooterBackup;
    if (malLoggedIn) text += ' ${l10n.serversTvFooterMal}';
    text += ' ${l10n.serversTvFooterSources}';
    return text;
  }

  static Future<TvTransferPayload> payload(TvTransferSource source, TvTransferChoice choice) async {
    final backup = choice.library ? await source.backup() : null;
    var trackers = <TvTransferTracker>[];
    var needsLogin = <String>[];
    if (choice.trackers) {
      final result = await source.trackerLogins();
      trackers = result.logins;
      needsLogin = result.needsLogin;
    }
    final addons = choice.addons ? await source.addons() : const <TvTransferAddon>[];
    var repos = <TvTransferMediaRepo>[];
    var sources = <TvTransferMediaSource>[];
    if (choice.mediaSources) {
      final result = await source.mediaSources();
      repos = result.repos;
      sources = result.sources;
    }
    final manga = choice.mangaSources ? await source.mangaSources() : const <TvTransferMangaSource>[];
    return TvTransferPayload(
      from: source.platform,
      device: source.deviceName,
      backup: backup,
      trackers: trackers,
      addons: addons,
      needsLogin: needsLogin,
      mangaSources: manga,
      mediaSourceRepos: repos,
      mediaSources: sources,
    );
  }

  /// Posts the sealed payload; throws [TvTransferError] when the TV refuses or can't be reached.
  static Future<void> send(TvTransferPayload payload, TvTransferInvite invite, {HttpClient? client}) async {
    final http = client ?? HttpClient();
    http.connectionTimeout = const Duration(seconds: 15);
    try {
      final body = invite.seal(payload.encoded());
      final request = await http.postUrl(invite.endpoint).timeout(const Duration(seconds: 20));
      request.headers
        ..set(TvTransferInvite.tokenHeader, invite.token)
        ..set(HttpHeaders.contentTypeHeader, 'application/octet-stream');
      request.contentLength = body.length;
      request.add(body);
      final response = await request.close().timeout(const Duration(seconds: 120));
      await response.drain<void>();
      if (response.statusCode != 200) {
        throw TvTransferError(currentL10n().serversTvRefused(response.statusCode));
      }
    } on TimeoutException {
      throw TvTransferError(currentL10n().serversTvNoAnswer);
    } on SocketException catch (error) {
      throw TvTransferError(currentL10n().serversTvCantReach(error.message));
    } finally {
      if (client == null) http.close(force: true);
    }
  }
}
