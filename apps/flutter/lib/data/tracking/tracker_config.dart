/// The tracker apps' client ids. They come from the build (`--dart-define=ANILIST_CLIENT_ID=...`), with the public
/// ids the Android app ships (`apps/android/.../data/track/*Api.kt`, redirect `mihon://<tracker>-auth`) as defaults;
/// on iOS, [TrackerConfig.ios] has the native iPhone app's ids (`AniListAPI.clientID`, `MyAnimeListAPI.clientID`), whose
/// redirects the in-app sign-in sheet catches.
/// Client secrets (Shikimori, Bangumi, Hikka) have no default: pass them with `--dart-define=SHIKIMORI_CLIENT_SECRET=...`
/// (values: the Android sources); a tracker without them offers no login and says so.
library;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'tracker_id.dart';

class TrackerConfig {
  const TrackerConfig({
    this.aniListClientId = const String.fromEnvironment('ANILIST_CLIENT_ID', defaultValue: '16329'),
    this.malClientId = const String.fromEnvironment('MAL_CLIENT_ID', defaultValue: 'c46c9e24640a64dad5be5ca7a1a53a0f'),
    this.kitsuClientId = const String.fromEnvironment(
      'KITSU_CLIENT_ID',
      defaultValue: 'dd031b32d2f56c990b1425efe6c42ad847e7fe3ab46bf1299f05ecd856bdb7dd',
    ),
    this.kitsuClientSecret = const String.fromEnvironment(
      'KITSU_CLIENT_SECRET',
      defaultValue: '54d7307928f63414defd96399fc31ba847961ceaecef3a5fd93144e960c0e151',
    ),
    this.shikimoriClientId = const String.fromEnvironment('SHIKIMORI_CLIENT_ID', defaultValue: 'PB9dq8DzI405s7wdtwTdirYqHiyVMh--djnP7lBUqSA'),
    this.shikimoriClientSecret = const String.fromEnvironment('SHIKIMORI_CLIENT_SECRET'),
    this.bangumiClientId = const String.fromEnvironment('BANGUMI_CLIENT_ID', defaultValue: 'bgm291665acbd06a4c28'),
    this.bangumiClientSecret = const String.fromEnvironment('BANGUMI_CLIENT_SECRET'),
    this.hikkaClientId = const String.fromEnvironment('HIKKA_CLIENT_ID', defaultValue: '598ef1f5-b9d2-4e66-8b65-06949d5e14fc'),
    this.hikkaClientSecret = const String.fromEnvironment('HIKKA_CLIENT_SECRET'),
    this.mangaBakaClientId = const String.fromEnvironment('MANGABAKA_CLIENT_ID', defaultValue: 'zEZYMHXLWsLsafgbvJHXqzGvqQNOdkpo'),
    this.redirectScheme = const String.fromEnvironment('TRACKER_REDIRECT_SCHEME', defaultValue: 'mihon'),
    this.aniListRedirectScheme,
    this.malRedirectScheme,
  });

  /// The native iPhone app's AniList and MyAnimeList clients: AniList 56585 redirects to `tachiyomi-ios://`, MAL
  /// `28e86…` to `tachiyomi://myanimelist-auth` (iOS `AniList.swift`, `MyAnimeList.swift`).
  static const ios = TrackerConfig(
    aniListClientId: '56585',
    malClientId: '28e86daacfeb9c1e58fe0003b06fa31a',
    aniListRedirectScheme: 'tachiyomi-ios',
    malRedirectScheme: 'tachiyomi',
  );

  /// MyAnimeList's redirect for the iOS client, which its API settings must list (the hint after a cancelled login).
  static const iosMalRedirectUri = 'tachiyomi://myanimelist-auth';

  final String aniListClientId;
  final String malClientId;
  final String kitsuClientId;
  final String kitsuClientSecret;
  final String shikimoriClientId;
  final String shikimoriClientSecret;
  final String bangumiClientId;
  final String bangumiClientSecret;
  final String hikkaClientId;
  final String hikkaClientSecret;
  final String mangaBakaClientId;

  /// The scheme of `<scheme>://<tracker>-auth`, registered in the Android manifest and iOS Info.plist.
  final String redirectScheme;

  /// AniList's and MAL's own schemes when their client redirects elsewhere (iOS), else [redirectScheme].
  final String? aniListRedirectScheme;
  final String? malRedirectScheme;

  String redirectUri(String host) => '$redirectScheme://$host';

  /// The scheme the sign-in sheet waits for after [tracker]'s login.
  String callbackScheme(TrackerId tracker) => switch (tracker) {
    TrackerId.aniList => aniListRedirectScheme ?? redirectScheme,
    TrackerId.myAnimeList => malRedirectScheme ?? redirectScheme,
    TrackerId.comick => 'app.mihon',
    _ => redirectScheme,
  };
}

final trackerConfigProvider = Provider<TrackerConfig>(
  (ref) => defaultTargetPlatform == TargetPlatform.iOS ? TrackerConfig.ios : const TrackerConfig(),
);
