import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/tracking/tracker_config.dart';
import 'package:yorin/data/tracking/tracker_id.dart';

void main() {
  test('iOS uses the native app clients, whose redirects the sign-in sheet waits for', () {
    const ios = TrackerConfig.ios;
    expect(ios.aniListClientId, '56585');
    expect(ios.malClientId, '28e86daacfeb9c1e58fe0003b06fa31a');
    expect(ios.callbackScheme(TrackerId.aniList), 'tachiyomi-ios');
    expect(ios.callbackScheme(TrackerId.myAnimeList), 'tachiyomi');
    const android = TrackerConfig();
    expect(android.callbackScheme(TrackerId.aniList), 'mihon');
  });

  test('the provider picks the iOS clients on iOS', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(trackerConfigProvider).aniListClientId, '56585');
  });

  test('Settings › Tracking offers the trackers native offers, the rest are coming soon', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final offered = [for (final t in TrackerId.mangaTrackers) if (t.offersLogin) t];
    expect(offered.toSet(), {TrackerId.aniList, TrackerId.myAnimeList, TrackerId.kitsu, TrackerId.mangaUpdates});
  });

  test('Android also offers Comick', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(TrackerId.comick.offersLogin, isTrue);
  });
}
