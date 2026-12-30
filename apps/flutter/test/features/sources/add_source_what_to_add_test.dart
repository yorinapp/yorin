// The Add sheet's folded "What can I add here?" (iOS SourceListsView DisclosureGroup, Android repo_what_to_add_*).
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/sources/add_source_sheet.dart';
import 'package:yorin/l10n/l10n.dart';

Future<void> _pump(WidgetTester tester, TargetPlatform platform) async {
  debugDefaultTargetPlatformOverride = platform;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  tester.view.physicalSize = const Size(900, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final palette = AppTheme.tachiyomi.palette(dark: false);
  await tester.pumpWidget(
    ProviderScope(
      child: YorinTheme(
        palette: palette,
        dark: false,
        child: CupertinoApp(
          theme: cupertinoTheme(palette, dark: false),
          localizationsDelegates: l10nDelegates,
          supportedLocales: l10nLocales,
          home: CupertinoPageScaffold(child: AddSourceSheet(openServer: (_) {}, openRepo: (_, _) {})),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  testWidgets('Android: folded by default, then the three lines of Android\'s text', (tester) async {
    await _pump(tester, TargetPlatform.android);
    expect(find.text('What can I add here?'), findsOneWidget);
    expect(find.text('Mihon and Tachiyomi extension repositories'), findsNothing);
    await tester.tap(find.text('What can I add here?'));
    await tester.pump();
    expect(find.text('Mihon and Tachiyomi extension repositories'), findsOneWidget);
    expect(find.text('Aniyomi anime extension repositories'), findsOneWidget);
    expect(find.text('Aidoku source lists: use Yorin on iPhone or the desktop app'), findsOneWidget);
    await tester.tap(find.text('What can I add here?'));
    await tester.pump();
    expect(find.text('Aniyomi anime extension repositories'), findsNothing);
  });

  testWidgets('iPhone: names the Suwayomi route and that Aniyomi needs Android', (tester) async {
    await _pump(tester, TargetPlatform.iOS);
    await tester.tap(find.text('What can I add here?'));
    await tester.pump();
    expect(find.text('Aidoku source lists (index.min.json)'), findsOneWidget);
    expect(find.textContaining('run through a Suwayomi server'), findsOneWidget);
    expect(find.text('Aniyomi anime repositories work only in Yorin for Android.'), findsOneWidget);
    expect(find.text('Mihon and Tachiyomi extension repositories'), findsNothing);
  });
}
