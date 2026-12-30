import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/design/tv/tv.dart';
import 'package:yorin/features/tv/tv_pages.dart';
import 'package:yorin/features/tv/tv_widgets.dart';
import 'package:yorin/l10n/l10n.dart';

void main() {
  testWidgets('Browse sources opens the manga Browse on top of the page; Back returns to the button', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryProvider.overrideWith((ref) => Stream.value(const [])),
          tvMangaBrowseBuilderProvider.overrideWithValue((context) => const Center(child: Text('manga browse'))),
        ],
        child: CupertinoApp(
          home: TvShortcuts(
            child: TvAccent(color: const Color(0xFFFFC27A), child: TvPageFrame(child: const TvMangaPage())),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final browse = find.text(tester.element(find.byType(TvMangaPage)).l10n.tvBrowseSources);
    expect(browse, findsOneWidget);
    FocusScope.of(tester.element(browse)).nextFocus();
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(browse)).hasPrimaryFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('manga browse'), findsOneWidget);

    // The platform's Back pops the pushed page, and focus comes back to where it was.
    // ignore: invalid_use_of_protected_member
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('manga browse'), findsNothing);
    expect(Focus.of(tester.element(browse)).hasPrimaryFocus, isTrue);
  });
}
