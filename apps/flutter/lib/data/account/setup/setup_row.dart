/// One setup row and its merge rule (iOS `YorinAccount/Setup/SetupRow.swift`). No Flutter imports.
library;

import '../cloud_json.dart';
import '../cloud_row.dart';

/// One setup row (`{setup_key, kind, data, updated_at, deleted}`), pushed as `p_changes.setup` and pulled as
/// `setup`. `data` keeps fields this app doesn't know, which go back unchanged.
class SetupRow {
  SetupRow({required this.key, String? kind, JsonMap? data, this.updatedAt = 0, this.deleted = false})
    : kind = kind ?? _firstSegment(key),
      data = data ?? <String, Object?>{};

  final String key;
  final String kind;
  JsonMap data;
  Millis updatedAt;
  bool deleted;

  static String _firstSegment(String key) {
    final colon = key.indexOf(':');
    return colon < 0 ? key : key.substring(0, colon);
  }

  SetupRow copy({JsonMap? data, Millis? updatedAt, bool? deleted}) => SetupRow(
    key: key,
    kind: kind,
    data: data ?? Map.of(this.data),
    updatedAt: updatedAt ?? this.updatedAt,
    deleted: deleted ?? this.deleted,
  );

  /// A row as the server sends it; null without its key or time.
  static SetupRow? fromJson(JsonMap json) {
    final key = Cj.string(json['setup_key']);
    final time = CloudTime.parse(Cj.string(json['updated_at']) ?? '');
    if (key == null || key.isEmpty || time == null) return null;
    return SetupRow(
      key: key,
      kind: Cj.string(json['kind']),
      data: Map.of(Cj.object(json['data']) ?? const {}),
      updatedAt: time,
      deleted: Cj.boolean(json['deleted']) ?? false,
    );
  }

  JsonMap toJson() => {
    'setup_key': key,
    'kind': kind,
    'data': data,
    'updated_at': CloudTime.format(updatedAt),
    'deleted': deleted,
  };

  /// The local file's encoding (the mirror's JSON).
  JsonMap toStorage() => {'key': key, 'kind': kind, 'data': data, 'updatedAt': updatedAt, 'deleted': deleted};

  static SetupRow? fromStorage(Object? json) {
    final map = Cj.object(json);
    if (map == null) return null;
    final key = Cj.string(map['key']);
    if (key == null) return null;
    return SetupRow(
      key: key,
      kind: Cj.string(map['kind']),
      data: Map.of(Cj.object(map['data']) ?? const {}),
      updatedAt: Cj.integer(map['updatedAt']) ?? 0,
      deleted: Cj.boolean(map['deleted']) ?? false,
    );
  }

  /// The row's `data` string at [field], "" when missing.
  String text(String field) => Cj.string(data[field]) ?? '';

  @override
  bool operator ==(Object other) =>
      other is SetupRow &&
      other.key == key &&
      other.kind == kind &&
      other.updatedAt == updatedAt &&
      other.deleted == deleted &&
      Cj.equals(other.data, data);

  @override
  int get hashCode => Object.hash(key, kind, updatedAt, deleted, Cj.hash(data));
}

enum SetupMergeOutcome {
  takeIncoming,
  keepLocal,

  /// First sign-in: a tombstone at least as new as the live local row. The device keeps the row, gives it the
  /// current server-offset time and pushes it, so the account gets it back.
  keepAndRestamp,
}

/// How an incoming row meets the local one (`README`, "Setup › Merge").
abstract final class SetupMerge {
  /// The library rule: newer wins, equal keeps local, a tombstone without a local row is ignored.
  static bool incomingWins(SetupRow? local, SetupRow incoming) {
    if (local == null) return !incoming.deleted;
    return incoming.updatedAt > local.updatedAt;
  }

  static SetupMergeOutcome resolve(SetupRow? local, SetupRow incoming, {required bool firstSync}) {
    if (firstSync && incoming.deleted && local != null && !local.deleted && incoming.updatedAt >= local.updatedAt) {
      return SetupMergeOutcome.keepAndRestamp;
    }
    return incomingWins(local, incoming) ? SetupMergeOutcome.takeIncoming : SetupMergeOutcome.keepLocal;
  }
}
