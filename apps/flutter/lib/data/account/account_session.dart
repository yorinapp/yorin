/// The account's configuration, session, token store, PKCE and providers (iOS `YorinAccount/AccountSession.swift`).
/// No Flutter imports.
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Where the app's Yorin account lives: the `yorin` project's URL and publishable key (public by design) and the
/// OAuth redirect. Both come from the build (`--dart-define-from-file=dart_defines.local.json`, which
/// `tool/build_defines.sh` writes from the iOS app's git-ignored `Config/Account.local.xcconfig`), never from source.
class AccountConfig {
  const AccountConfig({required this.baseUrl, required this.key, this.redirect = defaultRedirect});

  final Uri baseUrl;
  final String key;
  final String redirect;

  static const redirectScheme = 'yorin';
  static const defaultRedirect = 'yorin://auth-callback';

  static const _urlDefine = String.fromEnvironment('YORIN_ACCOUNT_URL');
  static const _keyDefine = String.fromEnvironment('YORIN_ACCOUNT_KEY');

  /// From the build's dart-defines; null while they are empty (accounts aren't set up in this build).
  static AccountConfig? fromEnvironment() => parse(_urlDefine, _keyDefine);

  /// From a URL (a bare host gets `https://`) and a key; null when either is empty. A value copied straight from an
  /// xcconfig (`https:/$()/host`, where `$()` keeps `//` from starting a comment) reads as Xcode expands it.
  static AccountConfig? parse(String url, String key) {
    var text = url.replaceAll(r'$()', '').trim();
    if (text.isEmpty || key.trim().isEmpty) return null;
    if (!text.contains('://')) text = 'https://$text';
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty) return null;
    return AccountConfig(baseUrl: uri, key: key.trim());
  }

  /// `path` under the base URL (keeps a base path, if any).
  Uri endpoint(String path, [Map<String, String>? query]) {
    final base = baseUrl.path.endsWith('/') ? baseUrl.path.substring(0, baseUrl.path.length - 1) : baseUrl.path;
    return baseUrl.replace(path: '$base/$path', queryParameters: query == null || query.isEmpty ? null : query);
  }

  @override
  bool operator ==(Object other) =>
      other is AccountConfig && other.baseUrl == baseUrl && other.key == key && other.redirect == redirect;

  @override
  int get hashCode => Object.hash(baseUrl, key, redirect);
}

/// A signed-in session. Only ever kept in secure storage.
class AccountSession {
  const AccountSession({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.userId,
    this.email,
    this.providerName,
    this.providerAvatar,
  });

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;
  final String userId;
  final String? email;

  /// The Google or Discord name and picture, the profile's defaults.
  final String? providerName;
  final String? providerAvatar;

  AccountSession withProvider({String? name, String? avatar}) => AccountSession(
    accessToken: accessToken,
    refreshToken: refreshToken,
    expiresAt: expiresAt,
    userId: userId,
    email: email,
    providerName: name,
    providerAvatar: avatar,
  );

  Map<String, Object?> toJson() => {
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'expiresAt': expiresAt.millisecondsSinceEpoch,
    'userID': userId,
    'email': email,
    'providerName': providerName,
    'providerAvatar': providerAvatar,
  };

  static AccountSession? fromJson(Object? json) {
    if (json is! Map) return null;
    final access = json['accessToken'], refresh = json['refreshToken'], user = json['userID'];
    final expires = json['expiresAt'];
    if (access is! String || refresh is! String || user is! String || expires is! num) return null;
    return AccountSession(
      accessToken: access,
      refreshToken: refresh,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(expires.toInt()),
      userId: user,
      email: json['email'] as String?,
      providerName: json['providerName'] as String?,
      providerAvatar: json['providerAvatar'] as String?,
    );
  }

  String encode() => jsonEncode(toJson());

  static AccountSession? decode(String? text) {
    if (text == null || text.isEmpty) return null;
    try {
      return fromJson(jsonDecode(text));
    } on FormatException {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is AccountSession &&
      other.accessToken == accessToken &&
      other.refreshToken == refreshToken &&
      other.expiresAt == expiresAt &&
      other.userId == userId &&
      other.email == email &&
      other.providerName == providerName &&
      other.providerAvatar == providerAvatar;

  @override
  int get hashCode => Object.hash(accessToken, refreshToken, expiresAt, userId, email, providerName, providerAvatar);
}

/// Keeps the session between launches.
abstract interface class TokenStore {
  Future<AccountSession?> load();
  Future<void> save(AccountSession? session);
}

/// A session kept in memory only (tests, previews).
class MemoryTokenStore implements TokenStore {
  MemoryTokenStore([this._session]);

  AccountSession? _session;

  @override
  Future<AccountSession?> load() async => _session;

  @override
  Future<void> save(AccountSession? session) async => _session = session;
}

/// OAuth PKCE (RFC 7636) with S256.
class Pkce {
  Pkce(this.verifier) : challenge = challengeFor(verifier);

  final String verifier;
  final String challenge;

  /// A fresh verifier: 32 random bytes, base64url (43 characters).
  factory Pkce.random([Random? random]) {
    final rng = random ?? Random.secure();
    return Pkce(base64Url(List<int>.generate(32, (_) => rng.nextInt(256))));
  }

  static String challengeFor(String verifier) => base64Url(sha256.convert(utf8.encode(verifier)).bytes);

  static String base64Url(List<int> bytes) => base64Encode(bytes).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
}

/// OAuth providers set up on the project.
enum AccountProvider {
  google('Google'),
  discord('Discord');

  const AccountProvider(this.title);
  final String title;
}
