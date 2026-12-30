/// What the media trackers need from the tracking logins (P9's `features/tracking`): whether a tracker is logged in,
/// a valid access token, the user ids, and the AniList score format. The default has nobody logged in; wiring
/// overrides [trackerLoginsProvider] with an adapter over the tracking package's session.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'media_track_rules.dart';
import 'tracker_models.dart';

abstract interface class TrackerLogins {
  /// Whether the tracker has a saved login (an expired one still counts as not logged in).
  bool isLoggedIn(MediaTracker tracker);

  /// A valid access token (AniList, MyAnimeList, Kitsu); [forceRefresh] after a 401 asks the login for a new one.
  /// Throws [NotLoggedInError] or [LoginExpiredError].
  Future<String> accessToken(MediaTracker tracker, {bool forceRefresh = false});

  /// AniList's user id (as a string) and Kitsu's user id.
  String? userId(MediaTracker tracker);

  /// The tracker rejected the login for good: mark it expired so Settings asks to log in again.
  void markExpired(MediaTracker tracker);

  /// Whether the login was found expired.
  bool isExpired(MediaTracker tracker);

  /// Forgets the expired mark after the user logs in or out themselves (iOS `clearExpiredLogin`).
  void clearExpired(MediaTracker tracker);

  AniListScoreFormat get aniListScoreFormat;
}

class NoTrackerLogins implements TrackerLogins {
  const NoTrackerLogins();

  @override
  bool isLoggedIn(MediaTracker tracker) => false;

  @override
  Future<String> accessToken(MediaTracker tracker, {bool forceRefresh = false}) async =>
      throw const NotLoggedInError();

  @override
  String? userId(MediaTracker tracker) => null;

  @override
  void markExpired(MediaTracker tracker) {}

  @override
  bool isExpired(MediaTracker tracker) => false;

  @override
  void clearExpired(MediaTracker tracker) {}

  @override
  AniListScoreFormat get aniListScoreFormat => AniListScoreFormat.point10;
}

/// The tracking logins for AniList, MyAnimeList and Kitsu. Override with the P9 adapter.
final trackerLoginsProvider = Provider<TrackerLogins>((ref) => const NoTrackerLogins());
