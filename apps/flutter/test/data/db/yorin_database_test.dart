import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/yorin_database.dart';

/// [YorinDatabase.write], change events and [YorinDatabase.watch].
void main() {
  late YorinDatabase db;
  late List<Set<String>> events;

  setUp(() {
    db = YorinDatabase.wrap(sqlite3.openInMemory(), const <Migration>[]);
    db.raw.execute('CREATE TABLE a(x INTEGER); CREATE TABLE b(x INTEGER);');
    events = [];
    db.changes.listen(events.add);
  });
  tearDown(() => db.close());

  int count(String table) => db.raw.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int;

  test('a write commits and reports its tables once', () {
    db.write({'a'}, (raw) => raw.execute('INSERT INTO a VALUES (1)'));
    expect(count('a'), 1);
    expect(events, [
      {'a'},
    ]);
  });

  test('a nested write joins the outer transaction and is reported with it, after commit', () {
    db.write({'a'}, (raw) {
      raw.execute('INSERT INTO a VALUES (1)');
      db.write({'b'}, (raw) => raw.execute('INSERT INTO b VALUES (1)'));
      expect(events, isEmpty);
    });
    expect(events, [
      {'a', 'b'},
    ]);
  });

  test('a failing write rolls back everything and reports nothing', () {
    expect(
      () => db.write({'a'}, (raw) {
        raw.execute('INSERT INTO a VALUES (1)');
        db.write({'b'}, (raw) => raw.execute('INSERT INTO b VALUES (1)'));
        throw StateError('boom');
      }),
      throwsStateError,
    );
    expect(count('a'), 0);
    expect(count('b'), 0);
    expect(events, isEmpty);
    expect(db.raw.autocommit, isTrue);

    db.write({'a'}, (raw) => raw.execute('INSERT INTO a VALUES (2)'));
    expect(events, [
      {'a'},
    ]);
  });

  test('watch emits now, after writes to its tables only, and stops when cancelled', () async {
    final seen = <int>[];
    final sub = db.watch({'a'}, () => count('a')).listen(seen.add);
    await pumpEventQueue();
    db.write({'b'}, (raw) => raw.execute('INSERT INTO b VALUES (1)'));
    db.write({'a'}, (raw) => raw.execute('INSERT INTO a VALUES (1)'));
    db.notifyChanged({'a'});
    await pumpEventQueue();
    // The write and the notice in one go run the query once (watch_coalescing_test.dart).
    expect(seen, [0, 1]);
    db.notifyChanged({'a'});
    await pumpEventQueue();
    expect(seen, [0, 1, 1]);

    await sub.cancel();
    db.write({'a'}, (raw) => raw.execute('INSERT INTO a VALUES (2)'));
    await pumpEventQueue();
    expect(seen, [0, 1, 1]);
  });

  test('watch delivers query errors on the stream', () async {
    final errors = <Object>[];
    final sub = db.watch({'a'}, () => db.raw.select('SELECT * FROM missing')).listen(null, onError: errors.add);
    addTearDown(sub.cancel);
    await pumpEventQueue();
    expect(errors.single, isA<SqliteException>());
  });
}
