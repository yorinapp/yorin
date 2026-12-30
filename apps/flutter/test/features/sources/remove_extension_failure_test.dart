import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/sources/install_queue.dart';
import 'package:yorin/features/sources/source_sheet.dart';
import 'package:yorin/features/sources/sources_catalog.dart';
import 'package:yorin/l10n/l10n.dart';

class _Queue extends InstallQueueNotifier {
  _Queue(this.fail);
  final bool fail;
  final removed = <String>[];

  @override
  Future<void> uninstall(InstalledExtensionItem item) async {
    if (fail) throw StateError('The file could not be deleted');
    removed.add(item.pkg);
  }
}

const _item = InstalledExtensionItem(
  id: 'mihon:org.example',
  runtime: CatalogRuntime.mihon,
  pkg: 'org.example',
  name: 'Example Reader',
  lang: 'en',
  versionName: '1',
  sourceIds: [],
  sourceNames: [],
  tabs: {SourcesTab.manga},
);

Future<(ProviderContainer, bool Function())> _pump(WidgetTester tester, {required bool fail}) async {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  final queue = _Queue(fail);
  final container = ProviderContainer(overrides: [installQueueProvider.overrideWith(() => queue)]);
  addTearDown(container.dispose);
  late BuildContext captured;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: YorinTheme(
        palette: palette,
        dark: false,
        child: CupertinoApp(
          theme: cupertinoTheme(palette, dark: false),
          localizationsDelegates: l10nDelegates,
          supportedLocales: l10nLocales,
          home: Builder(builder: (context) {
            captured = context;
            return const SizedBox();
          }),
        ),
      ),
    ),
  );
  bool? result;
  removeExtension(captured, container, _item).then((v) => result = v);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return (container, () => result ?? false);
}

void main() {
  testWidgets('a failed removal shows an alert that names the extension and says why', (tester) async {
    final (_, removed) = await _pump(tester, fail: true);
    expect(removed(), isFalse);
    expect(find.text('Couldn’t remove Example Reader'), findsOneWidget);
    expect(find.text('The file could not be deleted'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t remove Example Reader'), findsNothing);
  });

  testWidgets('a removal that works shows nothing', (tester) async {
    final (_, removed) = await _pump(tester, fail: false);
    expect(removed(), isTrue);
    expect(find.textContaining('Couldn’t remove'), findsNothing);
  });
}
