/// Reads that run on a background isolate against their own read-only connection, so big queries and their row
/// decoding stay off the UI thread.
library;

import 'dart:async';
import 'dart:isolate';

import 'package:sqlite3/sqlite3.dart' show OpenMode, sqlite3;

import 'yorin_database.dart';

/// The file behind [db], or null for an in-memory one (tests), from `PRAGMA database_list`.
String? databaseFilePath(YorinDatabase db) {
  final known = _paths[db];
  if (known != null) return known == _none ? null : known as String;
  final path = _filePath(db);
  _paths[db] = path ?? _none;
  return path;
}

final _paths = Expando<Object>('databaseFilePath');
const _none = Object();

String? _filePath(YorinDatabase db) {
  try {
    for (final r in db.raw.select('PRAGMA database_list')) {
      if (r['name'] == 'main') {
        final file = r['file'] as String?;
        return file == null || file.isEmpty ? null : file;
      }
    }
  } catch (_) {}
  return null;
}

/// Runs [body] on a background isolate against its own read-only connection to the file at [path] (WAL lets it read
/// alongside the app's connection), so big queries and their row decoding stay off the UI thread. Without a file (an
/// in-memory database) it runs on [db] here. [body] must be a top-level function: only [args] cross over.
Future<T> readOffMainIsolate<A, T>(
  YorinDatabase db,
  String? path,
  A args,
  T Function(YorinDatabase db, A args) body,
) async {
  if (path == null) return body(db, args);
  try {
    return await Isolate.run(() => _readAt(path, args, body), debugName: 'db-read');
  } catch (_) {
    // A connection that cannot open (the file moved, a locked store): read here as before.
    return body(db, args);
  }
}

T _readAt<A, T>(String path, A args, T Function(YorinDatabase db, A args) body) {
  final raw = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    raw.execute('PRAGMA busy_timeout = 5000');
    return body(YorinDatabase.wrap(raw, const []), args);
  } finally {
    raw.close();
  }
}

/// [YorinDatabase.watch] with the query on a background isolate: [body] now and again after changes to one of
/// [tables], each run on its own read-only connection, so a big query (the library's counts over every chapter) no
/// longer stalls the UI thread after every write (reading progress writes every few seconds). Changes made while a
/// read runs start one more read when it ends. Without a file (an in-memory database) it is [YorinDatabase.watch].
/// [body] must be a top-level function: only [args] cross over.
Stream<T> watchOffMainIsolate<A, T>(
  YorinDatabase db,
  Set<String> tables,
  A args,
  T Function(YorinDatabase db, A args) body,
) {
  final path = databaseFilePath(db);
  if (path == null) return db.watch(tables, () => body(db, args));
  late final StreamController<T> controller;
  StreamSubscription<Set<String>>? sub;
  var running = false;
  var again = false;

  Future<void> run() async {
    if (running) {
      again = true;
      return;
    }
    running = true;
    try {
      do {
        again = false;
        try {
          final value = await readOffMainIsolate(db, path, args, body);
          if (!controller.isClosed && sub != null) controller.add(value);
        } catch (e, s) {
          if (!controller.isClosed && sub != null) controller.addError(e, s);
        }
      } while (again && sub != null);
    } finally {
      running = false;
    }
  }

  controller = StreamController<T>(
    onListen: () {
      sub = db.changes.where((changed) => changed.any(tables.contains)).listen((_) => unawaited(run()));
      unawaited(run());
    },
    onCancel: () {
      sub?.cancel();
      sub = null;
    },
  );
  return controller.stream;
}

/// Runs [body] in one write transaction on a background isolate, against its own connection to [db]'s file (WAL and
/// the busy timeout let it write alongside the app's connection), then tells [db]'s listeners that [tables] changed.
/// A big write (an account sync applying a page of a thousand rows, a library's first push being recorded) stalls
/// the UI isolate for seconds on a slow phone, and on Android, where the UI isolate runs on the main thread, that is
/// "isn't responding". Without a file (an in-memory database) it is [YorinDatabase.write] here. [body] must be a
/// top-level function or a closure over sendable values only: only [args] and the result cross over. With
/// [changed], listeners hear of it only when it says the result changed something.
Future<T> writeOffMainIsolate<A, T>(
  YorinDatabase db,
  Set<String> tables,
  A args,
  T Function(YorinDatabase db, A args) body, {
  bool Function(T result)? changed,
}) async {
  final path = databaseFilePath(db);
  if (path == null) {
    final result = db.write(const {}, (_) => body(db, args));
    if (changed?.call(result) ?? true) db.notifyChanged(tables);
    return result;
  }
  final result = await _writeOnIsolate(path, args, body);
  if (changed?.call(result) ?? true) db.notifyChanged(tables);
  return result;
}

/// Apart from [writeOffMainIsolate] so the closure sent to the isolate captures only sendable values.
Future<T> _writeOnIsolate<A, T>(String path, A args, T Function(YorinDatabase db, A args) body) =>
    Isolate.run(() => _writeAt(path, args, body), debugName: 'db-write');

T _writeAt<A, T>(String path, A args, T Function(YorinDatabase db, A args) body) {
  final raw = sqlite3.open(path);
  try {
    final db = YorinDatabase.wrap(raw, const []);
    return db.write(const {}, (_) => body(db, args));
  } finally {
    raw.close();
  }
}
