import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/account/setup/setup_overview.dart';
import 'package:yorin/data/account/setup/setup_mirror.dart' show SetupStatus;
import 'package:yorin/design/widgets/detent_sheet.dart';
import 'package:yorin/features/account/continue_on/missing_source_sheet.dart';
import 'package:yorin/features/account/setup/setup_sync_controller.dart';
import 'package:yorin/features/account/setup/setup_sync_sources_slot.dart';
import 'package:yorin/features/account/sync/folder_sync_screen.dart' show peerSymbol;

SetupOverview _overview({int ready = 14, int total = 17, int needsYou = 2, int failed = 0}) {
  SetupOverviewItem item(String key) =>
      SetupOverviewItem(key: key, kind: 'repo', name: key, status: SetupStatus.values.first, reason: 'secret');
  final overview = SetupOverview()
    ..ready = ready
    ..total = total;
  overview.needsYou.addAll([for (var i = 0; i < needsYou; i++) item('n$i')]);
  overview.failed.addAll([for (var i = 0; i < failed; i++) item('f$i')]);
  return overview;
}

void main() {
  group('Sources › Yorin account slot (iOS SetupSyncSourcesSlot)', () {
    test('a summary only while signed in, with setup sync on and something in the account', () {
      final setup = SetupSyncState(overview: _overview());
      final summary = setupSyncSourcesSlot(signedIn: true, setup: setup)!;
      expect(summary.subtitle, '14 of 17 set up · 2 need you');
      expect(summary.count, 17);
      expect(summary.needsYou, isTrue);

      expect(setupSyncSourcesSlot(signedIn: false, setup: setup), isNull);
      expect(setupSyncSourcesSlot(signedIn: true, setup: SetupSyncState(enabled: false, overview: _overview())), isNull);
      expect(setupSyncSourcesSlot(signedIn: true, setup: SetupSyncState(overview: _overview(ready: 0, total: 0, needsYou: 0))), isNull);
      expect(setupSyncSourcesSlot(signedIn: true, setup: const SetupSyncState()), isNull);
    });

    test('the subtitle says "set up", as iOS SetupSyncStatus', () {
      expect(SetupSyncState(overview: _overview(needsYou: 1, failed: 3)).subtitle, '14 of 17 set up · 1 needs you · 3 failed');
      expect(SetupSyncState(overview: _overview(needsYou: 0)).subtitle, '14 of 17 set up');
    });
  });

  test('another device is an iPad or an iPhone by its model (iOS SyncSettingsView)', () {
    expect(peerSymbol('iPad14,3'), 'ipad');
    expect(peerSymbol('iPhone16,1'), 'iphone');
    expect(peerSymbol('Pixel 8'), 'iphone');
  });

  testWidgets('the missing-source sheet has native buttons, caption and detent', (tester) async {
    MissingSourceChoice? picked = MissingSourceChoice.notNow;
    await tester.pumpWidget(
      CupertinoApp(
        home: Builder(
          builder: (context) => CupertinoButton(
            onPressed: () async => picked = await showMissingSourceSheet(
              context,
              sourceName: 'MangaDex',
              deviceName: 'iPad',
              unitLabel: 'Chapter 12',
              position: 4,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('MangaDex isn’t installed here'), findsOneWidget);
    expect(
      find.text(
        'Your iPad read Chapter 12 from this source. Install it to continue at page 5, or find the same title on a '
        'source you have.',
      ),
      findsOneWidget,
    );
    expect(find.text('Find on another source'), findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);
    expect(find.textContaining('Shows and movies never stop here'), findsOneWidget);
    // `.height(420)`: the sheet opens 420 points tall, not at half the screen.
    final sheet = tester.getRect(
      find.descendant(of: find.byType(DetentSheet), matching: find.byType(ClipRSuperellipse)).first,
    );
    // The floating sheet's 8-point gap below it is the rest of the detent.
    expect(sheet.height + DetentSheetMetrics.inset, closeTo(420, 1));

    await tester.tap(find.text('Install MangaDex'));
    await tester.pumpAndSettle();
    expect(picked, MissingSourceChoice.install);
  });
}
