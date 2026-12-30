/// Pin reads and writes on the library tables (`mangas`, `media`, `novel`: `pinned_at` ms, 0 = not pinned), shared by
/// the repositories, backups and sync. Mirrors iOS `LibraryPinStore`. No Flutter imports.
library;

import 'package:sqlite3/sqlite3.dart';

import '../../domain/library_pins.dart';

/// Which library table a pin belongs to (iOS `LibraryPinKind`).
enum LibraryPinKind {
  manga('mangas'),
  media('media'),
  novel('novel');

  const LibraryPinKind(this.table);
  final String table;
}

abstract final class LibraryPinStore {
  static int pinnedAt(Database raw, LibraryPinKind kind, int id) {
    final rows = raw.select('SELECT pinned_at FROM ${kind.table} WHERE _id = ?', [id]);
    return rows.isEmpty ? 0 : LibraryPins.pinnedAt((rows.first['pinned_at'] as num?)?.toInt() ?? 0);
  }

  static void set(Database raw, LibraryPinKind kind, int id, int pinnedAt) {
    final value = LibraryPins.pinnedAt(pinnedAt);
    raw.execute('UPDATE ${kind.table} SET pinned_at = ? WHERE _id = ? AND pinned_at IS NOT ?', [value, id, value]);
  }

  /// Pins (at [at]) or unpins library titles. Titles not in the library are never pinned.
  static void setPinned(Database raw, LibraryPinKind kind, Iterable<int> ids, bool pinned, int at) {
    for (final id in ids) {
      final rows = raw.select('SELECT favorite FROM ${kind.table} WHERE _id = ?', [id]);
      final favorite = rows.isNotEmpty && ((rows.first['favorite'] as num?)?.toInt() ?? 0) != 0;
      set(raw, kind, id, pinned && favorite ? (at < 1 ? 1 : at) : 0);
    }
  }

  /// A restore's pin for a favorite: the later of the device's and the backup's.
  static void restore(Database raw, LibraryPinKind kind, int id, {required bool isNew, required int backup}) {
    final local = pinnedAt(raw, kind, id);
    final pin = LibraryPins.restored(local: isNew ? null : local, backup: backup);
    if (pin != local) set(raw, kind, id, pin);
  }
}
