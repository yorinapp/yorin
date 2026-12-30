import 'sources/runtime/user_ca_trust.dart';
import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show SystemChrome, SystemUiMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';

import 'app/app.dart';
import 'app/background.dart';
import 'app/bootstrap.dart';
import 'app/perf_live_log.dart';
import 'data/importer/friends_session_import.dart';
import 'main.dart' show NewerDatabaseApp;
import 'social/friends_social_features.dart';
import 'social/state/friends_store.dart' show ProfileExtras;
import 'design/haptics.dart';

/// The Friends build (`app.yorin.friends`, `app.yorin.ios.friends`): the plain app with the social features
/// switched on through `socialFeaturesProvider` (docs/flutter-rewrite.md section 7). Build it with
/// `-t lib/main_friends.dart --dart-define=YORIN_SOCIAL=true --dart-define-from-file=<friends config>`, which carries
/// `FRIENDS_SUPABASE_URL` and `FRIENDS_SUPABASE_KEY` (never committed).
Future<void> main() async {
  // Flutter's binding, with the Haptics setting applied to every haptic.
  YorinBinding.ensureInitialized();
  // Android draws behind the status and navigation bars, as iOS does (MainActivity makes them transparent).
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  if (perfLiveLogEnabled) unawaited(PerfLiveLog.start());
  // Servers behind a certificate authority the user installed on Android (see `UserCaTrust`).
  await UserCaTrust.load();
  final result = await bootstrap(importExtensions: [friendsSessionImportExtension()]);
  if (result.newerSchema != null) {
    runApp(const NewerDatabaseApp());
    return;
  }
  await _useDeviceZone();
  await initializeBackgroundWork(friendsBackgroundDispatcher);
  runApp(ProviderScope(overrides: [...result.overrides, ...friendsSocialOverrides()], child: const YorinApp()));
}

/// The Friends build's background entry point: the app's work plus the Arena alerts.
@pragma('vm:entry-point')
void friendsBackgroundDispatcher() => runBackgroundDispatcher(extraOverrides: friendsSocialOverrides);

/// Published stats carry the device's IANA zone (`Europe/Berlin`), which Dart alone can't name.
Future<void> _useDeviceZone() async {
  try {
    final zone = (await FlutterTimezone.getLocalTimezone()).identifier;
    if (zone.isNotEmpty) ProfileExtras.deviceZoneIdentifier = () => zone;
  } catch (_) {}
}
