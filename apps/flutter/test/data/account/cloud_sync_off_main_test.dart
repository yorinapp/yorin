// Account sync off the UI isolate (Android tester, 19 Dec: signing in and pulling a big account froze the app,
// "isn't responding", because each page of a thousand rows was applied on the UI isolate, which on Android is the
// main thread), and a first sync cut short resumes from its last page instead of pulling everything again.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/account/account_models.dart';
import 'package:yorin/data/account/cloud_database.dart';
import 'package:yorin/data/account/cloud_row.dart';
import 'package:yorin/data/account/cloud_sync_engine.dart';
import 'package:yorin/data/account/setup/setup_row.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/yorin_database.dart';

Future<YorinDatabase> _file() async {
  final dir = await Directory.systemTemp.createTemp('cloud_off_main');
  addTearDown(() => dir.delete(recursive: true));
  final db = YorinDatabase.open('${dir.path}/t.sqlite', loadMigrationsFromDirectory(migrationAssetDir));
  addTearDown(db.close);
  return db;
}

CloudRow _title(int i, {int at = 1765000000000}) => CloudRow(
  table: CloudTable.library,
  itemKey: 'media:1:/t$i',
  kind: 'anime',
  data: {'title': 'T$i', 'favorite': true},
  updatedAt: at,
);

int _count(YorinDatabase db, String sql) => db.raw.select(sql).first.values.first as int;

class _Remote implements CloudSyncRemote {
  _Remote(this.pages);
  final List<List<CloudRow>> pages;
  final pulledFrom = <int>[];
  var failAt = -1;

  @override
  Future<CloudPullPage> pull({required int cursor, required int limit}) async {
    pulledFrom.add(cursor);
    if (cursor == failAt) throw const AccountInvalidResponse();
    final index = cursor;
    return CloudPullPage(
      rows: index < pages.length ? pages[index] : const [],
      cursor: index < pages.length ? index + 1 : index,
      more: index + 1 < pages.length,
    );
  }

  @override
  Future<int> push(List<CloudRow> rows) async => rows.length;

  @override
  Future<void> pushSetup(List<SetupRow> rows) async {}

  @override
  Future<CloudPullPage> setupPull({required int cursor, required int limit}) async =>
      CloudPullPage(rows: const [], cursor: cursor, more: false);
}

void main() {
  test('pulled rows are applied on a background isolate, listeners hear once, nothing heard for a no-op page', () async {
    final db = await _file();
    final cloud = CloudDatabase(db);
    final heard = <Set<String>>[];
    final sub = db.changes.listen(heard.add);
    addTearDown(sub.cancel);

    final rows = [for (var i = 0; i < 300; i++) _title(i)];
    final report = await cloud.apply(rows, offset: 0);
    expect(report.added + report.library, greaterThan(0));
    expect(_count(db, 'SELECT COUNT(*) FROM media WHERE favorite = 1'), 300);
    expect(_count(db, 'SELECT COUNT(*) FROM cloud_sync_rows'), 300);
    expect(heard, hasLength(1));
    expect(heard.single, CloudDatabase.appliedTables);

    // The same rows again lose the merge: nothing is written, so the screens' queries are not run again.
    await cloud.apply(rows, offset: 0);
    expect(heard, hasLength(1));

    // Nothing pending: the retry tells nobody.
    await cloud.retryPending(offset: 0);
    expect(heard, hasLength(1));

    // Everything here is known to the server: nothing to push.
    expect(await cloud.changedRows(since: null, offset: 0), isEmpty);
    final counts = await cloud.counts();
    expect(counts.library, 300);
  });

  test('a first sync cut short resumes after its last applied page', () async {
    final db = await _file();
    final cloud = CloudDatabase(db);
    final remote = _Remote([
      for (var p = 0; p < 4; p++) [for (var i = 0; i < 5; i++) _title(p * 5 + i)],
    ])..failAt = 2;
    CloudSyncState? saved;
    CloudSyncEngine engine() => CloudSyncEngine(local: cloud, remote: remote, onPulled: (s) async => saved = s);

    await expectLater(engine().sync(CloudSyncState()), throwsA(isA<AccountInvalidResponse>()));
    expect(saved?.cursor, 2);
    expect(saved?.pushedUntil, isNull);
    expect(_count(db, 'SELECT COUNT(*) FROM media'), 10);

    remote
      ..failAt = -1
      ..pulledFrom.clear();
    final (state, summary) = await engine().sync(saved!);
    expect(remote.pulledFrom.first, 2);
    expect(summary.pulled, 10);
    expect(state.cursor, 4);
    expect(state.pushedUntil, isNotNull);
    expect(_count(db, 'SELECT COUNT(*) FROM media'), 20);
  });
}
