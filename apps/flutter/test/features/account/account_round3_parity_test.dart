import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:yorin/app/services/plugins/device_plugins.dart' show qrCode;
import 'package:yorin/data/account/account_api.dart';
import 'package:yorin/data/account/account_session.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/account/account_platform.dart';
import 'package:yorin/features/account/account_providers.dart';
import 'package:yorin/features/account/account_settings_screen.dart';
import 'package:yorin/features/account/account_state.dart';
import 'package:yorin/features/account/widgets/account_widgets.dart';
import 'package:yorin/features/settings/widgets/settings_group.dart';

Widget _host(Widget child, {List<Override> overrides = const []}) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return ProviderScope(
    overrides: overrides,
    child: YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: child),
    ),
  );
}

Color? _colorOf(WidgetTester tester, String text) => tester.widget<Text>(find.text(text)).style?.color;

void main() {
  test('sync counts are grouped as Int.formatted() groups them', () {
    expect(groupedCount(7), '7');
    expect(groupedCount(1234), '1,234');
    expect(groupedCount(1234567), '1,234,567');
  });

  testWidgets('a large prominent button is 52 pt; Approve is a capsule, Done the default size', (tester) async {
    await tester.pumpWidget(
      _host(
        CupertinoPageScaffold(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ProminentButton(title: 'Sync now', onPressed: () {}),
                ProminentButton(title: 'Approve', capsule: true, onPressed: () {}),
                ProminentButton(title: 'Done', expand: false, regular: true, onPressed: () {}),
              ],
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.widgetWithText(CupertinoButton, 'Sync now')).height, 52);
    final approve = tester.widget<CupertinoButton>(find.widgetWithText(CupertinoButton, 'Approve'));
    expect(approve.borderRadius, BorderRadius.circular(100));
    final sync = tester.widget<CupertinoButton>(find.widgetWithText(CupertinoButton, 'Sync now'));
    expect(sync.borderRadius, BorderRadius.circular(Radii.button));
    expect(tester.getSize(find.widgetWithText(CupertinoButton, 'Done')).height, lessThan(40));
  });

  testWidgets('the Friends badge is a small capsule in onPrimary, not the 24 pt white count', (tester) async {
    await tester.pumpWidget(_host(const CupertinoPageScaffold(child: Center(child: FriendsBadge(count: 3)))));
    final palette = AppTheme.tachiyomi.palette(dark: false);
    expect(_colorOf(tester, '3'), palette.onPrimary);
    expect(tester.widget<Text>(find.text('3')).style?.fontSize, 13);
    expect(tester.getSize(find.byType(FriendsBadge)).height, lessThan(24));
  });

  testWidgets('the QR code fills the box less 10 pt, with correction level M and a one-module margin', (tester) async {
    const link = 'yorin://login?code=ABCDEFGHJKLMNPQRSTUV';
    await tester.pumpWidget(_host(Builder(builder: (context) => Center(child: qrCode(context, link, 244)))));
    final view = tester.widget<QrImageView>(find.byType(QrImageView));
    expect(view.size, 224);
    final code = QrCode.fromData(data: link, errorCorrectLevel: QrErrorCorrectLevel.M);
    expect(view.padding, EdgeInsets.all(224 / (code.moduleCount + 2)));
  });

  group('Settings › Yorin account, signed out', () {
    Future<Completer<Uri>> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = (await tester.runAsync(() async {
        final store = SettingsStore(MemorySettingsBackend());
        await store.set(AccountKeys.enabled, true);
        return store;
      }))!;
      final api = AccountApi(
        config: AccountConfig(baseUrl: Uri.parse('https://example.invalid'), key: 'k'),
        store: MemoryTokenStore(),
      );
      final pending = Completer<Uri>();
      await tester.pumpWidget(
        _host(
          const AccountSettingsScreen(),
          overrides: [
            settingsStoreProvider.overrideWithValue(AsyncData(store)),
            accountApiProvider.overrideWithValue(api),
            webAuthenticatorProvider.overrideWithValue((url, scheme) => pending.future),
          ],
        ),
      );
      await tester.pumpAndSettle();
      return pending;
    }

    testWidgets('the rows take the button tint, the providers grey out while one signs in', (tester) async {
      final pending = await pump(tester);
      final context = tester.element(find.text('Continue with Google'));
      final tint = buttonRowTint(context);
      expect(_colorOf(tester, 'Continue with Google'), tint);
      expect(_colorOf(tester, 'Continue with Discord'), tint);
      expect(_colorOf(tester, 'Sign in with another phone'), tint);
      expect(_colorOf(tester, "Scan a code with a phone that's signed in"), tint.withValues(alpha: 0.5));
      // The 28 pt mark plus the list insets: as tall as an icon row, less a point.
      final row = find.ancestor(of: find.text('Continue with Google'), matching: find.byType(AccountListRow));
      expect(tester.getSize(row).height, closeTo(SettingsMetrics.iconRowHeight - 1, 0.5));

      await tester.tap(find.text('Continue with Google'));
      await tester.pump();
      final grey = CupertinoColors.tertiaryLabel.resolveFrom(tester.element(find.text('Continue with Google')));
      expect(_colorOf(tester, 'Continue with Google'), grey);
      expect(_colorOf(tester, 'Continue with Discord'), grey);
      expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
      pending.completeError(const WebAuthCancelled());
      await tester.pumpAndSettle();
      expect(_colorOf(tester, 'Continue with Discord'), tint);
    });
  });
}
