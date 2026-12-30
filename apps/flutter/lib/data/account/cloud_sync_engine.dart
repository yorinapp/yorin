/// One account sync as the contract orders it (iOS `YorinAccount/CloudSyncEngine.swift`): pull to the end, push
/// what changed here since the last push (in batches of at most 2000 rows), pull once more. No Flutter imports.
library;

import 'dart:math' as math;

import 'account_models.dart';
import 'cloud_json.dart';
import 'cloud_row.dart';
import 'setup/setup_row.dart';
import 'setup/setup_sync.dart';

/// What applying pulled rows did here.
class CloudApplyReport {
  CloudApplyReport({this.added = 0, this.library = 0, this.progress = 0, this.categories = 0, this.pending = 0});

  /// Titles that were not on this device.
  int added;
  int library;
  int progress;
  int categories;

  /// Rows that won but wait for their title, chapter or episode to be on this device.
  int pending;

  /// Some row won the merge, so the app's tables were written (not part of equality: the counts say what changed).
  bool wrote = false;

  int get total => added + library + progress + categories;

  CloudApplyReport operator +(CloudApplyReport other) => CloudApplyReport(
    added: added + other.added,
    library: library + other.library,
    progress: progress + other.progress,
    categories: categories + other.categories,
    pending: other.pending,
  );

  @override
  bool operator ==(Object other) =>
      other is CloudApplyReport &&
      other.added == added &&
      other.library == library &&
      other.progress == progress &&
      other.categories == categories &&
      other.pending == pending;

  @override
  int get hashCode => Object.hash(added, library, progress, categories, pending);
}

/// How much this device holds, for Settings.
class CloudLocalCounts {
  const CloudLocalCounts({this.library = 0, this.progress = 0, this.categories = 0});
  final int library;
  final int progress;
  final int categories;
}

/// One page of `sync_pull`.
class CloudPullPage {
  const CloudPullPage({required this.rows, required this.cursor, required this.more, this.serverTime, this.setup});

  final List<CloudRow> rows;
  final int cursor;
  final bool more;

  /// The server's clock when it answered, for the clock offset.
  final Millis? serverTime;

  /// The setup rows of the page; null when the reply has no `setup` (a server without setup sync).
  final List<SetupRow>? setup;

  static CloudPullPage fromJson(Object? json) {
    final object = Cj.object(json);
    final cursor = object == null ? null : Cj.integer(object['cursor']);
    if (object == null || cursor == null) throw const AccountInvalidResponse();
    final rows = <CloudRow>[];
    for (final table in CloudTable.values) {
      for (final row in Cj.array(object[table.name]) ?? const <Object?>[]) {
        final fields = Cj.object(row);
        final parsed = fields == null ? null : CloudRow.fromJson(table, fields);
        if (parsed != null) rows.add(parsed);
      }
    }
    final setup = Cj.array(object['setup']);
    return CloudPullPage(
      rows: rows,
      cursor: cursor,
      more: Cj.boolean(object['more']) ?? false,
      serverTime: CloudTime.parse(Cj.string(object['server_time']) ?? ''),
      setup: setup?.map(Cj.object).whereType<JsonMap>().map(SetupRow.fromJson).whereType<SetupRow>().toList(),
    );
  }
}

/// The server side of a sync (`AccountApi`, or a fake in tests).
abstract interface class CloudSyncRemote {
  Future<CloudPullPage> pull({required int cursor, required int limit});
  Future<int> push(List<CloudRow> rows);

  /// `sync_push` of setup rows (at most 2000).
  Future<void> pushSetup(List<SetupRow> rows);

  /// `setup_pull`: only the setup rows, to catch up on an account whose `sync_pull` cursor is past older ones.
  Future<CloudPullPage> setupPull({required int cursor, required int limit});
}

/// This device's side of a sync (the database, or a fake in tests).
abstract interface class CloudSyncLocal {
  Future<List<CloudRow>> changedRows({required Millis? since, required Millis offset});
  Future<void> recordPushed(List<CloudRow> rows);
  Future<CloudApplyReport> apply(List<CloudRow> rows, {required Millis offset});
  Future<CloudApplyReport> retryPending({required Millis offset});
}

/// What a device remembers between syncs. Forgotten on sign-out.
class CloudSyncState {
  CloudSyncState({this.cursor = 0, this.pushedUntil, this.offset = 0, this.setupCaughtUp = false});

  /// `sync_pull`'s cursor (0 before the first pull).
  int cursor;

  /// Local rows changed after this (server clock) still need pushing; null until the first push.
  Millis? pushedUntil;

  /// Server clock minus this device's clock, from the last pull.
  Millis offset;

  /// This device has read every setup row the account holds.
  bool setupCaughtUp;

  CloudSyncState copy() =>
      CloudSyncState(cursor: cursor, pushedUntil: pushedUntil, offset: offset, setupCaughtUp: setupCaughtUp);

  Map<String, Object?> toJson() => {
    'cursor': cursor,
    'pushedUntil': pushedUntil,
    'offset': offset,
    'setupCaughtUp': setupCaughtUp,
  };

  static CloudSyncState fromJson(Object? json) {
    final map = Cj.object(json) ?? const {};
    return CloudSyncState(
      cursor: Cj.integer(map['cursor']) ?? 0,
      pushedUntil: Cj.integer(map['pushedUntil']),
      offset: Cj.integer(map['offset']) ?? 0,
      setupCaughtUp: Cj.boolean(map['setupCaughtUp']) ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CloudSyncState &&
      other.cursor == cursor &&
      other.pushedUntil == pushedUntil &&
      other.offset == offset &&
      other.setupCaughtUp == setupCaughtUp;

  @override
  int get hashCode => Object.hash(cursor, pushedUntil, offset, setupCaughtUp);
}

/// What one sync did.
class CloudSyncSummary {
  int pulled = 0;
  int pushed = 0;
  CloudApplyReport applied = CloudApplyReport();

  /// The library rows pushed (for the activity feed).
  List<CloudRow> pushedLibrary = const [];

  /// What setup sync did; null when it is off or the server has no setup sync yet.
  SetupSyncReport? setup;
}

/// Thrown between batches when the sync was cancelled.
class CloudSyncCancelled implements Exception {
  const CloudSyncCancelled();
}

class _SetupRun {
  _SetupRun(this.firstSync, {required this.fromStart});

  /// The first sign-in on this account: incoming tombstones never remove what the device has.
  final bool firstSync;

  /// The pull begins at cursor 0, so it sees every setup row.
  final bool fromStart;

  /// A reply carried `setup`, so the server has setup sync.
  bool ready = false;
  final report = SetupSyncReport();
  String? failure;
}

class CloudSyncEngine {
  CloudSyncEngine({
    required this.local,
    required this.remote,
    this.setup,
    int batchSize = maxPushRows,
    this.pageSize = defaultPageSize,
    Millis Function()? now,
    bool Function()? isCancelled,
    this.onPulled,
  }) : batchSize = math.min(batchSize, maxPushRows),
       now = now ?? (() => DateTime.now().millisecondsSinceEpoch),
       isCancelled = isCancelled ?? (() => false);

  static const maxPushRows = 2000;
  static const defaultPageSize = 1000;

  final CloudSyncLocal local;
  final CloudSyncRemote remote;

  /// Setup sync (Settings › Account › Sources and extensions); null while it is off.
  final SetupSyncHooks? setup;
  final int batchSize;
  final int pageSize;
  final Millis Function() now;
  final bool Function() isCancelled;

  /// Called after each pulled page is applied, with the state to save so an interrupted sync (the app closed, or
  /// killed for not responding) resumes after that page instead of pulling the whole account again. Its
  /// `setupCaughtUp` is the one the sync started with: setup rows merged so far are only kept when the sync ends.
  final Future<void> Function(CloudSyncState state)? onPulled;

  void _check() {
    if (isCancelled()) throw const CloudSyncCancelled();
  }

  Future<(CloudSyncState, CloudSyncSummary)> sync(CloudSyncState start) async {
    final state = start.copy();
    final summary = CloudSyncSummary();
    summary.applied = await local.retryPending(offset: state.offset);
    // A first sync that was interrupted resumes past cursor 0 but has still never pushed: still the first.
    final run = _SetupRun(
      !state.setupCaughtUp && (state.cursor == 0 || state.pushedUntil == null),
      fromStart: state.cursor == 0,
    );
    final hooks = setup;
    if (hooks == null) {
      state.setupCaughtUp = false;
    } else {
      // Changes made here since the last sync get their time before anything is pulled, so a newer change
      // elsewhere wins and an older one does not.
      run.report.collected = hooks.mirror.collect(await hooks.device.collect(), now: now() + state.offset);
    }
    await _pullAll(state, summary, run, start);
    await _catchUpSetup(state, run);
    if (hooks != null && run.ready) await _applySetup(hooks, run, state);

    // A little before the moment the rows were read, so a change made while reading is pushed next time.
    final readAt = now() + state.offset - 1000;
    final rows = await local.changedRows(since: state.pushedUntil, offset: state.offset);
    for (var i = 0; i < rows.length; i += batchSize) {
      _check();
      final batch = rows.sublist(i, math.min(i + batchSize, rows.length));
      await remote.push(batch);
      await local.recordPushed(batch);
      summary.pushed += batch.length;
    }
    summary.pushedLibrary = rows.where((r) => r.table == CloudTable.library).toList();
    final previous = state.pushedUntil;
    state.pushedUntil = previous == null ? readAt : math.max(readAt, previous);
    if (hooks != null && run.ready) await _pushSetup(hooks, run);

    // Changes other devices made meanwhile (and the server's view of this push).
    final before = run.report.pulled;
    await _pullAll(state, summary, run, start);
    if (hooks != null && run.ready && run.report.pulled > before) await _applySetup(hooks, run, state);
    run.report.error = run.failure;
    summary.setup = hooks == null || !run.ready ? null : run.report;
    return (state, summary);
  }

  Future<void> _applySetup(SetupSyncHooks hooks, _SetupRun run, CloudSyncState state) async {
    final report = await hooks.device.apply(hooks.mirror);
    run.report
      ..installed += report.installed
      ..removed += report.removed
      ..needsUser = report.needsUser
      ..failed = report.failed;
    // What the device has after applying, so the items just installed count as held.
    run.report.collected += hooks.mirror.collect(await hooks.device.collect(), now: now() + state.offset);
  }

  Future<void> _pushSetup(SetupSyncHooks hooks, _SetupRun run) async {
    final rows = hooks.mirror.dirtyRows();
    try {
      for (var i = 0; i < rows.length; i += batchSize) {
        _check();
        final batch = rows.sublist(i, math.min(i + batchSize, rows.length));
        await remote.pushSetup(batch);
        hooks.mirror.recordPushed(batch);
        run.report.pushed += batch.length;
      }
    } on CloudSyncCancelled {
      rethrow;
    } catch (error) {
      // The library has been pushed; setup rows stay dirty and go next time.
      run.failure = accountErrorText(error);
    }
  }

  /// An account this device already syncs, on the first build with setup sync (or the setting turned back on): its
  /// cursor is past older setup rows, so they are read once with `setup_pull`.
  Future<void> _catchUpSetup(CloudSyncState state, _SetupRun run) async {
    final hooks = setup;
    if (hooks == null || !run.ready || state.setupCaughtUp) return;
    var cursor = 0;
    try {
      while (true) {
        _check();
        final page = await remote.setupPull(cursor: cursor, limit: pageSize);
        final pulled = page.setup ?? const [];
        if (pulled.isNotEmpty) {
          run.report.pulled += hooks.mirror.merge(pulled, firstSync: true, now: now() + state.offset);
        }
        final advanced = page.cursor > cursor;
        cursor = math.max(cursor, page.cursor);
        if (!page.more || !advanced) break;
      }
      state.setupCaughtUp = true;
    } on CloudSyncCancelled {
      rethrow;
    } catch (error) {
      run.failure = accountErrorText(error);
    }
  }

  Future<void> _pullAll(CloudSyncState state, CloudSyncSummary summary, _SetupRun run, CloudSyncState start) async {
    while (true) {
      _check();
      final page = await remote.pull(cursor: state.cursor, limit: pageSize);
      if (page.serverTime != null) state.offset = page.serverTime! - now();
      if (page.rows.isNotEmpty) {
        summary.applied = summary.applied + await local.apply(page.rows, offset: state.offset);
        summary.pulled += page.rows.length;
      }
      final hooks = setup;
      final rows = page.setup;
      if (hooks != null && rows != null) {
        run.ready = true;
        if (rows.isNotEmpty) {
          run.report.pulled += hooks.mirror.merge(rows, firstSync: run.firstSync, now: now() + state.offset);
        }
        // A pull that began at cursor 0 has seen every setup row.
        if (run.firstSync && run.fromStart) state.setupCaughtUp = true;
      }
      final advanced = page.cursor > state.cursor;
      state.cursor = math.max(state.cursor, page.cursor);
      final save = onPulled;
      if (save != null && advanced) await save(state.copy()..setupCaughtUp = start.setupCaughtUp);
      // A server that says "more" without moving the cursor would loop forever.
      if (!page.more || !advanced) return;
    }
  }
}
