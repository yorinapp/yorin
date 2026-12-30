/// A saved OAuth token set, as the Android trackers keep theirs (JSON in the secure store).
library;

import '../tracker_models.dart';

class OAuthTokens {
  const OAuthTokens({required this.accessToken, this.refreshToken, required this.expiresAtSeconds});

  /// Builds from a token response with `expires_in` (seconds from now) and optional `created_at`.
  factory OAuthTokens.fromTokenResponse(Map<String, dynamic> json, {int? nowSeconds}) {
    final now = nowSeconds ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final created = toInt(json['created_at']) ?? now;
    return OAuthTokens(
      accessToken: '${json['access_token']}',
      refreshToken: json['refresh_token'] as String?,
      expiresAtSeconds: toInt(json['expires_at']) ?? created + (toInt(json['expires_in']) ?? 0),
    );
  }

  factory OAuthTokens.fromJson(Map<String, dynamic> json) => OAuthTokens(
        accessToken: '${json['access_token']}',
        refreshToken: json['refresh_token'] as String?,
        expiresAtSeconds: toInt(json['expires_at']) ?? 0,
      );

  final String accessToken;
  final String? refreshToken;
  final int expiresAtSeconds;

  /// Expired, or about to be within [marginSeconds].
  bool isExpired({int marginSeconds = 60, int? nowSeconds}) =>
      (nowSeconds ?? DateTime.now().millisecondsSinceEpoch ~/ 1000) + marginSeconds >= expiresAtSeconds;

  Map<String, dynamic> toJson() =>
      {'access_token': accessToken, 'refresh_token': refreshToken, 'expires_at': expiresAtSeconds};
}
