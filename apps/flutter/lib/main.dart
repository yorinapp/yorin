import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show SystemChrome, SystemUiMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/background.dart';
import 'app/bootstrap.dart';
import 'app/perf_live_log.dart';
import 'design/haptics.dart';
import 'features/settings/crash_log.dart';
import 'l10n/l10n.dart';
import 'sources/runtime/user_ca_trust.dart';

/// The plain build (`app.yorin`). The Friends build starts from `main_friends.dart` (Phase 3), which overrides
/// `socialFeaturesProvider`; this file never imports `lib/social/` (docs/flutter-rewrite.md section 7).
Future<void> main() async {
  // Flutter's binding, with the Haptics setting applied to every haptic.
  YorinBinding.ensureInitialized();
  CrashLog.install();
  // Android draws behind the status and navigation bars, as iOS does (MainActivity makes them transparent).
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  if (perfLiveLogEnabled) unawaited(PerfLiveLog.start());
  // Servers behind a certificate authority the user installed on Android (see `UserCaTrust`).
  await UserCaTrust.load();
  final result = await bootstrap();
  if (result.newerSchema != null) {
    runApp(const NewerDatabaseApp());
    return;
  }
  await initializeBackgroundWork(yorinAppBackgroundDispatcher);
  runApp(ProviderScope(overrides: result.overrides, child: const YorinApp()));
}

/// Shown instead of the app when the library database was migrated by a newer Yorin: opening it would lose data.
class NewerDatabaseApp extends StatelessWidget {
  const NewerDatabaseApp({super.key});

  @override
  Widget build(BuildContext context) => const CupertinoApp(
        debugShowCheckedModeBanner: false,
        localizationsDelegates: l10nDelegates,
        supportedLocales: l10nLocales,
        home: CupertinoPageScaffold(
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                'This library was last opened by a newer version of Yorin. Update Yorin to keep reading.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
}
