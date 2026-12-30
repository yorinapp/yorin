import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/l10n/l10n.dart';

import '../../tool/merge_arb.dart';

void main() {
  test('lib/l10n/app_en.arb is lib/l10n/parts/*.arb merged (run `dart run tool/merge_arb.dart`)', () {
    final merged = mergeArbParts(Directory('lib/l10n/parts'));
    expect(File('lib/l10n/app_en.arb').readAsStringSync(), merged);
  });

  test('a key in two parts with different text fails the merge', () {
    final dir = Directory.systemTemp.createTempSync('arb');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/a.arb').writeAsStringSync('{"aKey": "One", "@aKey": {"description": "d"}}');
    File('${dir.path}/b.arb').writeAsStringSync('{"aKey": "Two", "@aKey": {"description": "d"}}');
    expect(() => mergeArbParts(dir), throwsA(isA<ArbMergeException>()));
    File('${dir.path}/b.arb').writeAsStringSync('{"aKey": "One", "@aKey": {"description": "d"}}');
    expect(mergeArbParts(dir), contains('"aKey": "One"'));
    File('${dir.path}/b.arb').writeAsStringSync('{"bKey": "Two"}');
    expect(() => mergeArbParts(dir), throwsA(isA<ArbMergeException>()));
  });

  testWidgets('context.l10n reads the delegates, and falls back to English without them', (tester) async {
    late L10n withDelegates;
    late L10n without;
    await tester.pumpWidget(CupertinoApp(
      localizationsDelegates: l10nDelegates,
      supportedLocales: l10nLocales,
      home: Builder(builder: (context) {
        withDelegates = context.l10n;
        return const SizedBox();
      }),
    ));
    await tester.pumpWidget(CupertinoApp(
      home: Builder(builder: (context) {
        without = context.l10n;
        return const SizedBox();
      }),
    ));
    expect(withDelegates.backupKeepCount(1), 'Keep 1 backup');
    expect(withDelegates.backupKeepCount(3), 'Keep 3 backups');
    expect(without.backupOnThisDevice('iPhone'), 'On this iPhone');
    expect(without.backupOnThisDevice('device'), 'On this device');
    expect(currentL10n().backupTitle, 'Backup and restore');
  });
}
