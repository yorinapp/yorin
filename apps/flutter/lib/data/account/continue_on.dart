/// Continue on: now-playing records and the card choice rules, the same on every platform (iOS
/// `YorinAccount/ContinueOn.swift` and `NowPlaying.swift`; `continueOn` in `contracts/fixtures/logic-cases.json`).
/// No Flutter imports.
library;

import 'dart:math' as math;

import 'cloud_json.dart';
import 'cloud_row.dart';

enum NowPlayingKind {
  manga,
  media,
  novel;

  static NowPlayingKind? fromName(String? name) {
    for (final k in values) {
      if (k.name == name) return k;
    }
    return null;
  }
}

enum NowPlayingState {
  playing,
  paused,
  finished;

  static NowPlayingState? fromName(String? name) {
    for (final s in values) {
      if (s.name == name) return s;
    }
    return null;
  }
}

class NowPlayingOrigin {
  const NowPlayingOrigin({required this.id, required this.name});
  final String id;
  final String name;

  @override
  bool operator ==(Object other) => other is NowPlayingOrigin && other.id == id && other.name == name;
  @override
  int get hashCode => Object.hash(id, name);
}

/// One device's now-playing record (`README`, "Now playing (Continue on)"): the row's `data` plus its `deviceId`
/// and the device's name.
class NowPlayingRecord {
  const NowPlayingRecord({
    required this.deviceId,
    required this.deviceName,
    required this.kind,
    required this.itemKey,
    this.title,
    this.cover,
    required this.unitKey,
    this.unitLabel,
    required this.position,
    required this.length,
    this.source,
    this.provider,
    required this.state,
    required this.at,
  });

  final String deviceId;
  final String deviceName;
  final NowPlayingKind kind;
  final String itemKey;
  final String? title;
  final String? cover;
  final String unitKey;
  final String? unitLabel;

  /// Media: milliseconds; reading: the 0-based page index.
  final int position;

  /// Media: duration in ms; reading: page count; 0 when unknown.
  final int length;
  final NowPlayingOrigin? source;

  /// Media only: the add-on or server that played it.
  final NowPlayingOrigin? provider;
  final NowPlayingState state;

  /// When the device wrote it, ms since epoch (server clock).
  final int at;

  NowPlayingRecord copyWith({String? deviceName, NowPlayingState? state}) => NowPlayingRecord(
    deviceId: deviceId,
    deviceName: deviceName ?? this.deviceName,
    kind: kind,
    itemKey: itemKey,
    title: title,
    cover: cover,
    unitKey: unitKey,
    unitLabel: unitLabel,
    position: position,
    length: length,
    source: source,
    provider: provider,
    state: state ?? this.state,
    at: at,
  );

  /// From a row's `data`. [at] is the row's server-stamped time (ms); it wins over `data.at`. Null without the
  /// required fields or with an unknown kind or state.
  static NowPlayingRecord? fromData({
    required String deviceId,
    required String deviceName,
    required JsonMap data,
    int? at,
  }) {
    final kind = NowPlayingKind.fromName(Cj.string(data['kind']));
    final itemKey = Cj.string(data['itemKey']);
    final unitKey = Cj.string(data['unitKey']);
    final state = NowPlayingState.fromName(Cj.string(data['state']));
    final time = at ?? Cj.integer(data['at']);
    if (kind == null || itemKey == null || itemKey.isEmpty || unitKey == null || unitKey.isEmpty) return null;
    if (state == null || time == null) return null;
    NowPlayingOrigin? origin(Object? json) {
      final object = Cj.object(json);
      final id = object == null ? null : Cj.string(object['id']);
      if (id == null) return null;
      return NowPlayingOrigin(id: id, name: Cj.string(object!['name']) ?? '');
    }

    return NowPlayingRecord(
      deviceId: deviceId.toLowerCase(),
      deviceName: deviceName,
      kind: kind,
      itemKey: itemKey,
      title: Cj.string(data['title']),
      cover: Cj.string(data['cover']),
      unitKey: unitKey,
      unitLabel: Cj.string(data['unitLabel']),
      position: math.max(0, Cj.integer(data['position']) ?? 0),
      length: math.max(0, Cj.integer(data['length']) ?? 0),
      source: origin(data['source']),
      provider: origin(data['provider']),
      state: state,
      at: time,
    );
  }

  /// The `data` JSON a device publishes.
  JsonMap get dataJson {
    JsonMap origin(NowPlayingOrigin o) => {'id': o.id, 'name': o.name};
    return {
      'kind': kind.name,
      'itemKey': itemKey,
      'title': title ?? '',
      'unitKey': unitKey,
      'unitLabel': unitLabel ?? '',
      'position': position,
      'length': length,
      'state': state.name,
      'at': at,
      if (cover != null && cover!.isNotEmpty) 'cover': cover,
      if (source != null) 'source': origin(source!),
      if (provider != null) 'provider': origin(provider!),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is NowPlayingRecord &&
      other.deviceId == deviceId &&
      other.deviceName == deviceName &&
      other.kind == kind &&
      other.itemKey == itemKey &&
      other.title == title &&
      other.cover == cover &&
      other.unitKey == unitKey &&
      other.unitLabel == unitLabel &&
      other.position == position &&
      other.length == length &&
      other.source == source &&
      other.provider == provider &&
      other.state == state &&
      other.at == at;

  @override
  int get hashCode => Object.hash(deviceId, deviceName, kind, itemKey, title, cover, unitKey, unitLabel, position,
      length, source, provider, state, at);
}

/// A `now_playing` row as the REST read (`select=device_id,data,at`) or a Realtime `set` broadcast gives it.
class NowPlayingRow {
  NowPlayingRow({required String deviceId, required this.data, required this.at}) : deviceId = deviceId.toLowerCase();

  final String deviceId;
  final JsonMap data;

  /// Server-stamped, ms since epoch.
  final int at;

  /// A REST row: `at` is a timestamp string.
  static NowPlayingRow? fromRest(JsonMap json) {
    final id = Cj.string(json['device_id']);
    final data = Cj.object(json['data']);
    if (id == null || data == null) return null;
    final time = CloudTime.parse(Cj.string(json['at']) ?? '') ?? Cj.integer(json['at']) ?? Cj.integer(data['at']) ?? 0;
    return NowPlayingRow(deviceId: id, data: data, at: time);
  }

  NowPlayingRecord? record({String deviceName = ''}) =>
      NowPlayingRecord.fromData(deviceId: deviceId, deviceName: deviceName, data: data, at: at > 0 ? at : null);
}

/// This device's progress on a unit, to hide a card for something already continued here.
class ContinueOnLocalProgress {
  const ContinueOnLocalProgress({
    required this.itemKey,
    required this.unitKey,
    required this.position,
    required this.updatedAt,
  });
  final String itemKey;
  final String unitKey;
  final int position;
  final int updatedAt;
}

/// A dismissed card: hidden until that device publishes a newer record.
class ContinueOnDismissal {
  const ContinueOnDismissal({required this.deviceId, required this.at});
  final String deviceId;
  final int at;

  Map<String, Object?> toJson() => {'deviceId': deviceId, 'at': at};

  static ContinueOnDismissal? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['deviceId'], at = json['at'];
    if (id is! String || at is! num) return null;
    return ContinueOnDismissal(deviceId: id, at: at.toInt());
  }

  @override
  bool operator ==(Object other) => other is ContinueOnDismissal && other.deviceId == deviceId && other.at == at;
  @override
  int get hashCode => Object.hash(deviceId, at);
}

class ContinueOnCard {
  const ContinueOnCard(this.record);

  /// The record, its state `paused` when a playing device went silent.
  final NowPlayingRecord record;

  String get deviceId => record.deviceId;
  bool get isPlaying => record.state == NowPlayingState.playing;

  /// The position to show at [nowMs] (the running clock for a playing video).
  int positionAt(int nowMs) => ContinueOn.estimatedPosition(record, nowMs);

  @override
  bool operator ==(Object other) => other is ContinueOnCard && other.record == record;
  @override
  int get hashCode => record.hashCode;
}

/// The "Continue on" choice rules.
abstract final class ContinueOn {
  /// A playing record without a heartbeat for longer than this counts as paused.
  static const silentAfterMs = 3 * 60 * 1000;

  /// Paused records older than this are not shown.
  static const staleAfterMs = 7 * 24 * 60 * 60 * 1000;
  static const maxCards = 3;

  /// Whether this device fetches and listens for other devices' rows.
  static bool receives({required bool showSetting, required bool signedIn, required bool held}) =>
      showSetting && signedIn && !held;

  static List<ContinueOnCard> pick(
    List<NowPlayingRecord> records, {
    required String thisDeviceId,
    required int nowMs,
    required List<ContinueOnLocalProgress> localProgress,
    required Set<ContinueOnDismissal> dismissed,
  }) {
    final newest = <String, NowPlayingRecord>{};
    for (final record in records) {
      final kept = newest[record.deviceId];
      if (kept != null && kept.at >= record.at) continue;
      newest[record.deviceId] = record;
    }
    final cards = <ContinueOnCard>[];
    for (var record in newest.values) {
      if (record.deviceId == thisDeviceId || record.state == NowPlayingState.finished) continue;
      if (record.state == NowPlayingState.playing && nowMs - record.at > silentAfterMs) {
        record = record.copyWith(state: NowPlayingState.paused);
      }
      if (record.state == NowPlayingState.paused && nowMs - record.at > staleAfterMs) continue;
      final r = record;
      final continuedHere = localProgress.any(
        (p) => p.itemKey == r.itemKey && p.unitKey == r.unitKey && p.updatedAt > r.at && p.position >= r.position,
      );
      if (continuedHere) continue;
      if (dismissed.contains(ContinueOnDismissal(deviceId: r.deviceId, at: r.at))) continue;
      cards.add(ContinueOnCard(r));
    }
    cards.sort((a, b) {
      if (a.isPlaying != b.isPlaying) return a.isPlaying ? -1 : 1;
      if (a.record.at != b.record.at) return b.record.at.compareTo(a.record.at);
      return a.deviceId.compareTo(b.deviceId);
    });
    return cards.take(maxCards).toList();
  }

  /// Where the other device is now: a playing video runs on from `at` (capped at its length when known); paused,
  /// finished and reading records stay at their position.
  static int estimatedPosition(NowPlayingRecord record, int nowMs) {
    if (record.state != NowPlayingState.playing || record.kind != NowPlayingKind.media) return record.position;
    final running = record.position + math.max(0, nowMs - record.at).toInt();
    return record.length > 0 ? math.min(running, record.length).toInt() : running;
  }
}
