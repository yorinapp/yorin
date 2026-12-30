// Extensions parity, round 1: the health words, the on-device repository refresh, the Add sheet's own navigation
// stack and the server removal confirmation, each as the native iPhone app does it.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/servers/server_widgets.dart';
import 'package:yorin/features/sources/sheet_frame.dart';
import 'package:yorin/features/sources/source_health.dart';
import 'package:yorin/sources/mihon/mihon_sources.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

class _Host implements ExtensionHost {
  final calls = <(String, Map<String, Object?>)>[];

  @override
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args) async {
    calls.add((method, args));
    return {
      'result': {
        'store': {'indexUrl': args['url'], 'name': 'Keiyoushi'},
        'extensions': const <Object?>[],
      },
    };
  }

  @override
  Stream<HostEvent> events() => const Stream.empty();
}

Widget _app(Widget child) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return ProviderScope(
    child: YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: CupertinoPageScaffold(child: Center(child: child))),
    ),
  );
}

void main() {
  test('iOS SourceHealthWords.line: needs link, broken, unreachable, signed out, in that order', () {
    final link = SourceHealthLine.of(needsLink: true, brokenReason: 'x', unreachable: true);
    expect(link.text, 'Needs its private link on this device');
    expect(link.tone, HealthTone.warn);
    expect(link.action, HealthAction.addLink);
    expect(SourceHealthLine.of(brokenReason: 'x', unreachable: true).text, 'Not loading · x');
    final unreachable = SourceHealthLine.of(unreachable: true, signedOut: true, status: SourceHealthStatus.failing);
    expect(unreachable.text, "Can't reach it");
    expect(unreachable.tone, HealthTone.bad);
    expect(unreachable.action, HealthAction.retry);
    final signedOut = SourceHealthLine.of(signedOut: true, status: SourceHealthStatus.needsCloudflare);
    expect(signedOut.text, 'Signed out');
    expect(signedOut.action, HealthAction.signIn);
    expect(HealthAction.addLink.title, 'Add link');
    expect(HealthAction.signIn.title, 'Sign in');
  });

  test('an on-device repository refresh asks the host for a fresh index', () async {
    final host = _Host();
    final extensions = MihonExtensions(host, onChanged: () {});
    await extensions.repository('https://a.example/index.min.json');
    await extensions.repository('https://a.example/index.min.json', fresh: true);
    expect(host.calls.first.$2.containsKey('fresh'), isFalse);
    expect(host.calls.last.$1, 'repo');
    expect(host.calls.last.$2['fresh'], isTrue);
  });

  test('removing a book catalog says the titles stay', () {
    const target = ServerRemovalTarget(kind: ServerRemovalKind.book, id: 7, name: 'Calibre');
    expect(target.message, 'Titles in your library stay.');
  });

  testWidgets('a navigating sheet pushes inside itself, and the root navigator closes it from there', (tester) async {
    late BuildContext pageContext;
    await tester.pumpWidget(_app(Builder(
      builder: (context) => CupertinoButton(
        onPressed: () => showSourcesSheet<void>(
          context,
          title: 'Add',
          navigates: true,
          builder: (_) => Builder(
            builder: (sheet) => CupertinoButton(
              onPressed: () => Navigator.of(sheet).push(CupertinoPageRoute<void>(builder: (page) {
                pageContext = page;
                return const CupertinoPageScaffold(child: Center(child: Text('All sources')));
              })),
              child: const Text('3 more in these languages'),
            ),
          ),
        ),
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3 more in these languages'));
    await tester.pumpAndSettle();
    // The list is pushed inside the sheet: the sheet's bar ("Add") is still in the tree under it.
    expect(find.text('All sources'), findsOneWidget);
    expect(find.text('Add', skipOffstage: false), findsOneWidget);
    // iOS `dismiss()` from the pushed page closes the whole sheet.
    Navigator.of(pageContext, rootNavigator: true).pop();
    await tester.pumpAndSettle();
    expect(find.text('All sources'), findsNothing);
    expect(find.text('Add', skipOffstage: false), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('server removal asks in an action sheet: Remove server and Cancel', (tester) async {
    bool? removed;
    await tester.pumpWidget(_app(Consumer(
      builder: (context, ref, _) => CupertinoButton(
        onPressed: () async => removed = await confirmServerRemoval(
          context,
          ref,
          const ServerRemovalTarget(kind: ServerRemovalKind.yorinServer, id: 1, name: 'Desk'),
        ),
        child: const Text('remove'),
      ),
    )));
    await tester.tap(find.text('remove'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoActionSheet), findsOneWidget);
    expect(find.byType(CupertinoAlertDialog), findsNothing);
    expect(find.text('Remove Desk?'), findsOneWidget);
    expect(find.text('Remove server'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(removed, isFalse);
  });
}
