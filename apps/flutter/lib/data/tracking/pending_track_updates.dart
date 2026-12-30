/// Tracker progress that could not be sent (offline, the service down), kept on disk and sent again later, as Android's
/// `DelayedTrackingStore` and `DelayedTrackingUpdateWorker` do: an entry keeps the highest chapter asked for, a retry
/// first reads the tracker's own copy and never sends a progress lower than it has, the work gives up after
/// [maxAttempts] failed runs (the entries stay, and the next failed send tries again), and an entry whose title is no
/// longer linked is dropped.
library;

import 'dart:convert';

import '../db/records.dart';
import '../settings/setting_keys.dart';
import '../settings/setting_value.dart';
import '../settings/settings_store.dart';
import 'track_storage.dart';
import 'tracker_id.dart';
import 'tracker_models.dart';

/// One queued send: the title ([kind], [ownerId]), the tracker ([syncId]) and the chapter to bring it to.
class PendingTrackUpdate {
  const PendingTrackUpdate(this.kind, this.ownerId, this.syncId, this.chapter);

  final TrackKind kind;
  final int ownerId;
  final int syncId;
  final double chapter;

  String get key => '${kind.name}:$ownerId:$syncId';
}

/// What a retry run did.
class PendingTrackRun {
  const PendingTrackRun({required this.sent, required this.dropped, required this.failed, required this.waiting});

  /// Entries sent now.
  final int sent;

  /// Entries removed without sending (the tracker is already at or past the chapter, or the link is gone).
  final int dropped;

  /// Entries whose send or read failed again: they stay for the next run.
  final int failed;

  /// Entries skipped because their tracker is logged out: they stay.
  final int waiting;

  int get remaining => failed + waiting;
}

class PendingTrackUpdates {
  PendingTrackUpdates(this._store);

  final SettingsStore _store;

  /// The queue as JSON (`{"items": {key: chapter}, "attempts": n}`), in the app's settings file.
  static const storeKey = StringKey('tracking_queue', SettingKind.string, '', synced: false);

  /// Native gives up when the worker has already run more than three times.
  static const maxAttempts = 4;

  ({Map<String, double> items, int attempts}) _read() {
    final raw = _store.get(storeKey);
    if (raw.isEmpty) return (items: <String, double>{}, attempts: 0);
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final items = <String, double>{
        for (final e in (json['items'] as Map<String, dynamic>? ?? {}).entries)
          if (e.value is num) e.key: (e.value as num).toDouble(),
      };
      return (items: items, attempts: (json['attempts'] as num?)?.toInt() ?? 0);
    } on Object {
      return (items: <String, double>{}, attempts: 0);
    }
  }

  Future<void> _write(Map<String, double> items, int attempts) => _store.set(
    storeKey,
    items.isEmpty ? '' : jsonEncode({'items': items, 'attempts': attempts}),
  );

  List<PendingTrackUpdate> get items {
    final out = <PendingTrackUpdate>[];
    for (final e in _read().items.entries) {
      final parts = e.key.split(':');
      if (parts.length != 3) continue;
      final kind = TrackKind.values.where((k) => k.name == parts[0]).firstOrNull;
      final owner = int.tryParse(parts[1]);
      final sync = int.tryParse(parts[2]);
      if (kind != null && owner != null && sync != null) out.add(PendingTrackUpdate(kind, owner, sync, e.value));
    }
    return out;
  }

  bool get isEmpty => _read().items.isEmpty;

  /// How many runs failed since the last send was queued.
  int get attempts => _read().attempts;

  /// Whether the work should stop trying until another send fails.
  bool get exhausted => attempts >= maxAttempts;

  /// Queues [chapter] for a title's tracker, unless a higher one is already queued (`DelayedTrackingStore.add`). A new
  /// failure starts the count of runs again.
  Future<void> add(TrackKind kind, int ownerId, int syncId, double chapter) async {
    final read = _read();
    final key = PendingTrackUpdate(kind, ownerId, syncId, chapter).key;
    if (chapter > (read.items[key] ?? 0)) read.items[key] = chapter;
    await _write(read.items, 0);
  }

  Future<void> remove(PendingTrackUpdate item) async {
    final read = _read();
    if (read.items.remove(item.key) != null) await _write(read.items, read.attempts);
  }

  /// Sends what is queued, once. [storage] finds a title's linked entries, [isLoggedIn] says whether the tracker can
  /// be reached at all, [remote] reads the tracker's own copy (null when the entry is gone from its list) and [send]
  /// saves the entry and sends it. A thrown error keeps the entry for the next run.
  Future<PendingTrackRun> run({
    required TrackStorage Function(TrackKind kind) storage,
    required bool Function(TrackerId tracker) isLoggedIn,
    required Future<TrackRecord?> Function(TrackRecord track) remote,
    required Future<void> Function(TrackKind kind, TrackRecord track) send,
  }) async {
    var sent = 0, dropped = 0, failed = 0, waiting = 0;
    for (final item in items) {
      final track = storage(item.kind).tracksOf(item.ownerId).where((t) => t.syncId == item.syncId).firstOrNull;
      final tracker = TrackerId.fromId(item.syncId);
      if (track == null || tracker == null) {
        await remove(item);
        dropped++;
        continue;
      }
      if (!isLoggedIn(tracker)) {
        waiting++;
        continue;
      }
      try {
        final theirs = await remote(track);
        // Never lower the tracker: it is already there, or further, or the entry left its list.
        if (theirs == null || theirs.lastChapterRead >= item.chapter) {
          await remove(item);
          dropped++;
          continue;
        }
        final next = TrackRules.progressed(theirs.copyWith(id: track.id, mangaId: item.ownerId), item.chapter);
        if (next == null) {
          await remove(item);
          dropped++;
          continue;
        }
        await send(item.kind, next);
        await remove(item);
        sent++;
      } on Object {
        failed++;
      }
    }
    final read = _read();
    if (read.items.isNotEmpty) await _write(read.items, read.attempts + 1);
    return PendingTrackRun(sent: sent, dropped: dropped, failed: failed, waiting: waiting);
  }
}
