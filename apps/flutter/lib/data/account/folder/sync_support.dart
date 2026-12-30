/// Shared by the media and novels parts of folder sync (iOS `MangaData/Sync/SyncSchema.swift`'s `SyncStamps`,
/// `SyncPosition.swift`): the change times a `*_sync_changes` table holds, the devices behind positions, and the
/// `[source \n url]` key. No Flutter imports.
library;

import 'package:sqlite3/sqlite3.dart' show Database;

import 'manga/sync_model.dart';

/// A `*_sync_changes` table, by entity, key and field.
class SyncStampTable {
  final entries = <String, Map<String, Map<String, Millis>>>{};

  Millis at(String entity, String key, String field) => entries[entity]?[key]?[field] ?? 0;

  static SyncStampTable read(Database db, String table) {
    final stamps = SyncStampTable();
    for (final r in db.select('SELECT entity, key, field, updated_at FROM $table')) {
      ((stamps.entries[r['entity'] as String] ??= {})[r['key'] as String] ??= {})[r['field'] as String] =
          (r['updated_at'] as num).toInt();
    }
    return stamps;
  }
}

/// The device recorded behind a position, and when.
class SyncPositionEntry {
  const SyncPositionEntry(this.device, this.updatedAt);
  final SyncPositionDevice? device;
  final Millis updatedAt;

  /// `*_sync_position_devices`, by key.
  static Map<String, SyncPositionEntry> read(Database db, String table) {
    final entries = <String, SyncPositionEntry>{};
    for (final r in db.select('SELECT key, device_id, device_name, updated_at FROM $table')) {
      final id = r['device_id'] as String;
      entries[r['key'] as String] = SyncPositionEntry(
        id.isEmpty ? null : SyncPositionDevice(id, r['device_name'] as String),
        (r['updated_at'] as num).toInt(),
      );
    }
    return entries;
  }

  /// The device behind a position stamped at [stamp]: another device's when the recorded entry is for that same
  /// change, else this device ([local]). Null when the position never changed.
  static SyncPositionDevice? deviceFor(SyncPositionEntry? entry, Millis stamp, SyncPositionDevice? local) {
    if (stamp <= 0) return null;
    if (entry != null && entry.updatedAt == stamp) return entry.device;
    return local;
  }
}

/// The device behind a merged position: the one whose position won. On a tie a known device beats an unknown one and
/// the smaller id breaks a clash, so every device picks the same.
SyncPositionDevice? mergedPositionDevice<T>(
  Stamped<T> left,
  SyncPositionDevice? leftDevice,
  Stamped<T> right,
  SyncPositionDevice? rightDevice,
  Stamped<T> merged,
) {
  if (left.at != right.at) return left.at > right.at ? leftDevice : rightDevice;
  if (left.canonical != right.canonical) return merged.canonical == left.canonical ? leftDevice : rightDevice;
  if (leftDevice != null && rightDevice != null) return leftDevice.id.compareTo(rightDevice.id) <= 0 ? leftDevice : rightDevice;
  return leftDevice ?? rightDevice;
}

int maxMillis(int a, int b) => a > b ? a : b;
