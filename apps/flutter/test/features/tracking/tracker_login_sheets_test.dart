import 'dart:async';
import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/widgets/yorin_alert.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/features/account/widgets/account_widgets.dart';
import 'package:yorin/features/media_tracking/media_tracking_providers.dart';
import 'package:yorin/features/media_tracking/media_tracking_settings.dart';
import 'package:yorin/features/media_tracking/simkl_client.dart';
import 'package:yorin/features/media_tracking/tracker_http.dart';
import 'package:yorin/features/media_tracking/tracker_storage.dart';
import 'package:yorin/features/tracking/tracker_login_sheet.dart';
import 'package:yorin/features/tracking/tracking_widgets.dart';

class _Harness extends ConsumerWidget {
  const _Harness(this.home);
  final Widget home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = ref.watch(themeSettingsProvider).theme.palette(dark: false, amoled: false);
    return YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: home),
    );
  }
}

Future<void> _pump(WidgetTester tester, Widget home, {List overrides = const []}) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
        ...overrides.cast(),
      ],
      child: _Harness(home),
    ),
  );
  await tester.pump();
}

/// The CupertinoButton around [label] (the sheet's toolbar action).
CupertinoButton _button(WidgetTester tester, String label) =>
    tester.widget<CupertinoButton>(find.ancestor(of: find.text(label), matching: find.byType(CupertinoButton)).first);

void main() {
  testWidgets('log-out confirmations are action sheets with the title and message', (tester) async {
    late BuildContext context;
    await _pump(tester, Builder(builder: (c) {
      context = c;
      return const SizedBox();
    }));
    final result = confirmTracker(
      context,
      title: 'Log out of AniList?',
      message: 'Linked series stay linked here, but stop syncing until you log in again.',
      action: 'Log out',
    );
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoActionSheet), findsOneWidget);
    expect(find.byType(YorinAlertDialog), findsNothing);
    expect(find.text('Linked series stay linked here, but stop syncing until you log in again.'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    expect(await result, isTrue);
  });

  testWidgets('the account alert without a message shows only its title', (tester) async {
    late BuildContext context;
    await _pump(tester, Builder(builder: (c) {
      context = c;
      return const SizedBox();
    }));
    unawaited(showAccountError(context, '', title: "Yorin account isn't available in this build"));
    await tester.pumpAndSettle();
    final dialog = tester.widget<YorinAlertDialog>(find.byType(YorinAlertDialog));
    expect(dialog.content, isNull);
    expect(find.text("Yorin account isn't available in this build"), findsOneWidget);
  });

  testWidgets('Hardcover: "Log in to Hardcover" with the token link, and Log in waits for a token', (tester) async {
    await _pump(tester, const HardcoverTokenSheet());
    expect(find.text('Log in to Hardcover'), findsOneWidget);
    expect(find.text('Get your token'), findsOneWidget);
    expect(
      find.text(
        'Hardcover opens its key form with read:me, read:library, write:library and read:catalog ticked. Make the '
        'token, copy it and paste it below.',
      ),
      findsOneWidget,
    );
    expect(_button(tester, 'Log in').onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('hardcover-token')), '   ');
    await tester.pump();
    expect(_button(tester, 'Log in').onPressed, isNull, reason: 'blank after cleanToken');
    await tester.enterText(find.byKey(const ValueKey('hardcover-token')), 'Bearer abc');
    await tester.pump();
    expect(_button(tester, 'Log in').onPressed, isNotNull);
  });

  testWidgets('Trakt: "Paste a code instead" sheet', (tester) async {
    await _pump(tester, const TraktCodeLoginSheet());
    expect(find.text('Log in to Trakt'), findsOneWidget);
    expect(find.text('Open Trakt to get a code'), findsOneWidget);
    expect(find.text('Allow access on Trakt, then copy the code it shows and paste it here.'), findsOneWidget);
    expect(_button(tester, 'Log in').onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('trakt-code')), 'ABC123');
    await tester.pump();
    expect(_button(tester, 'Log in').onPressed, isNotNull);
  });

  group('Simkl device login', () {
    TrackerResponse json(Object body, [int status = 200]) => TrackerResponse.text(status, jsonEncode(body));

    Future<(List<String>, SimklClient)> client(List<String> polls) async {
      final calls = <String>[];
      var codes = 0;
      final client = SimklClient(
        transport: (request) async {
          if (request.url.path.endsWith('/oauth2/device')) {
            codes++;
            calls.add('code');
            return json({
              'device_code': 'dev$codes',
              'user_code': 'PIN$codes',
              'verification_uri': 'https://simkl.com/pin',
              'expires_in': 900,
              'interval': 1,
            });
          }
          calls.add('poll');
          return json({'error': polls.isEmpty ? 'authorization_pending' : polls.removeAt(0)}, 400);
        },
        values: MemoryTrackerValues(),
        secrets: MemoryTrackerSecrets(),
      );
      return (calls, client);
    }

    testWidgets('shows the code, waits, and starts again with a new code when it expires', (tester) async {
      final (calls, simkl) = await client(['authorization_pending', 'expired_token']);
      await _pump(
        tester,
        const SimklDeviceLoginSheet(),
        overrides: [
          simklClientProvider.overrideWith((ref) async => simkl),
          mediaTrackingManagerProvider.overrideWithValue(null),
        ],
      );
      await tester.pump();
      expect(find.text('Log in to Simkl'), findsOneWidget);
      expect(find.text('Approve this code on Simkl'), findsOneWidget);
      expect(find.text('PIN1'), findsOneWidget);
      expect(find.text('Open simkl.com/pin'), findsOneWidget);
      expect(find.text('Waiting for Simkl…'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('PIN2'), findsOneWidget);
      expect(calls.where((c) => c == 'code'), hasLength(2));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('a declined code says so and stops', (tester) async {
      final (calls, simkl) = await client(['access_denied']);
      await _pump(
        tester,
        const SimklDeviceLoginSheet(),
        overrides: [
          simklClientProvider.overrideWith((ref) async => simkl),
          mediaTrackingManagerProvider.overrideWithValue(null),
        ],
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('The Simkl login was declined.'), findsOneWidget);
      expect(find.text('PIN1'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      expect(calls, ['code', 'poll']);
    });
  });
}
