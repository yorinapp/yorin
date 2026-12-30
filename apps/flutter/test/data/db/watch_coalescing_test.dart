// `YorinDatabase.watch` re-runs its query once per burst of writes, not once per write (the queries run on the UI
// isolate; iPhone feedback, 17 Dec: the app stalls).
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/yorin_database.dart';

void main() {
  late YorinDatabase db;

  setUp(() {
    db = YorinDatabase.wrap(sqlite3.openInMemory(), const <Migration>[]);
    db.raw.execute('CREATE TABLE a(x INTEGER); CREATE TABLE b(x INTEGER);');
  });
  tearDown(() => db.close());

  int count() => db.raw.select('SELECT COUNT(*) AS n FROM a').first['n'] as int;

  test('a burst of writes runs the query once and delivers the settled value', () async {
    var queries = 0;
    final values = <int>[];
    final sub = db.watch({'a'}, () {
      queries++;
      return count();
    }).listen(values.add);
    await pumpEventQueue();
    expect(values, [0]);

    for (var i = 0; i < 50; i++) {
      db.write({'a'}, (raw) => raw.execute('INSERT INTO a VALUES ($i)'));
    }
    await pumpEventQueue();
    expect(queries, 2);
    expect(values, [0, 50]);

    // A later write is seen again.
    db.write({'a'}, (raw) => raw.execute('INSERT INTO a VALUES (99)'));
    await pumpEventQueue();
    expect(values, [0, 50, 51]);
    await sub.cancel();
  });

  test('writes to other tables do not run the query', () async {
    var queries = 0;
    final sub = db.watch({'a'}, () => ++queries).listen((_) {});
    await pumpEventQueue();
    db.write({'b'}, (raw) => raw.execute('INSERT INTO b VALUES (1)'));
    await pumpEventQueue();
    expect(queries, 1);
    await sub.cancel();
  });

  test('a cancelled watch does not query after a pending change', () async {
    var queries = 0;
    final sub = db.watch({'a'}, () => ++queries).listen((_) {});
    await pumpEventQueue();
    db.write({'a'}, (raw) => raw.execute('INSERT INTO a VALUES (1)'));
    await sub.cancel();
    await pumpEventQueue();
    expect(queries, 1);
  });
}
