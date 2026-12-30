/// Where to watch without waiting for everyone (port of `App/Media/Stremio/StreamLookup.swift`): every provider is asked
/// at once, each answer is shown the moment it comes, a provider that takes longer than the timeout is "Timed out"
/// (Retry asks it again), and each provider's answer is remembered for a few minutes so the list opens at once the
/// next time.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../media_providers/core/stremio_streams.dart';
import '../../l10n/l10n.dart';

/// One provider asked for streams in a [StreamLookup]: an add-on, a plugin, a server.
class StreamProviderJob {
  const StreamProviderJob({
    required this.id,
    required this.name,
    this.isPlugin = false,
    this.timeout,
    this.before,
    required this.run,
  });

  /// Stable across lookups (the answer cache key): the add-on's manifest URL, the plugin's key.
  final String id;
  final String name;

  /// A plugin (Nuvio, SkyStream): its streams rank after the add-ons' for autoplay and Best match.
  final bool isPlugin;

  /// How long this provider may take; null = the lookup's own ([StreamLookup.providerTimeout]). A slow CloudStream
  /// extension served by the on-device add-on gets [StreamLookup.engineTimeout].
  final Duration? timeout;

  /// Work the provider's timer doesn't count (the anime id lookup), awaited for at most
  /// [StreamLookup.beforeTimeout] before the timer starts; shared jobs pass the same future.
  final Future<void> Function()? before;

  /// Asks the provider. `cancelled` completes when the lookup gives up on it (the timeout, Cancel): stop work then.
  final Future<StremioStreamResult> Function(Future<void> cancelled) run;
}

enum LookupPhase { searching, answered, failed, timedOut }

class LookupState {
  const LookupState._(this.phase, {this.answer, this.why});

  static const searching = LookupState._(LookupPhase.searching);
  static const timedOut = LookupState._(LookupPhase.timedOut);

  factory LookupState.answered(StremioStreamResult answer) => LookupState._(LookupPhase.answered, answer: answer);
  factory LookupState.failed(String why) => LookupState._(LookupPhase.failed, why: why);

  final LookupPhase phase;
  final StremioStreamResult? answer;
  final String? why;

  bool get isSearching => phase == LookupPhase.searching;
}

class LookupRow {
  const LookupRow({required this.id, required this.name, required this.state});

  final String id;
  final String name;
  final LookupState state;

  LookupRow withState(LookupState next) => LookupRow(id: id, name: name, state: next);
}

/// The text of what a provider threw.
String lookupErrorText(Object error) {
  final text = error.toString();
  for (final prefix in ['Exception: ', 'Bad state: ']) {
    if (text.startsWith(prefix)) return text.substring(prefix.length);
  }
  return text;
}

/// A job stopped itself on purpose (its run was cancelled): not an answer, not a failure.
class StreamLookupCancelled implements Exception {
  const StreamLookupCancelled();
}

class StreamLookup extends ChangeNotifier {
  /// `key` names what is looked up (the title and episode); answers are remembered under it per provider.
  StreamLookup({required this.key, required List<StreamProviderJob> jobs, this.timeout = providerTimeout})
    : _jobs = {for (final job in jobs.reversed) job.id: job},
      pluginNames = {
        for (final job in jobs)
          if (job.isPlugin) job.name,
      } {
    final seen = <String>{};
    _rows = [
      for (final job in jobs)
        if (seen.add(job.id)) LookupRow(id: job.id, name: job.name, state: LookupState.searching),
    ];
  }

  /// How long one add-on may take.
  static const providerTimeout = Duration(seconds: 25);

  /// How long one JS provider (a plugin) may take.
  static const pluginTimeout = Duration(seconds: 30);

  /// The budget of a job's [StreamProviderJob.before] (the anime id lookup), before its own timer starts.
  static const beforeTimeout = Duration(seconds: 8);

  /// How long a provider served by the on-device CloudStream add-on may take: an all-in-one extension checks dozens of
  /// sites and takes about a minute.
  static const engineTimeout = Duration(seconds: 60);

  /// How long an answer is remembered.
  static const answerTtl = Duration(minutes: 5);

  final String key;
  final Duration timeout;

  /// The plugins' names (their streams' labels), for [PluginStreamOrder].
  final Set<String> pluginNames;
  final Map<String, StreamProviderJob> _jobs;
  late List<LookupRow> _rows;
  var _result = const StremioStreamResult();
  final _running = <String, ({Completer<void> cancel, Timer deadline})>{};
  final _generations = <String, int>{};
  final _waiters = <Completer<void>>[];
  var _disposed = false;

  List<LookupRow> get rows => List.unmodifiable(_rows);

  /// The provider (job id) the title was opened from: its row and its result section are always first in the list.
  /// Display only: [result] (and so Best match) keeps the provider order.
  String? originId;

  /// The rows as the list shows them: the origin's first, every other row in its order.
  List<LookupRow> get orderedRows => pinned(_rows, originId, (r) => r.id);

  /// [items] with the one whose key is [id] moved to the front; the rest keep their order.
  static List<T> pinned<T>(List<T> items, String? id, String Function(T) key) {
    if (id == null) return items;
    final index = items.indexWhere((i) => key(i) == id);
    if (index <= 0) return items;
    return [items[index], ...items.take(index), ...items.skip(index + 1)];
  }

  /// Every answer so far, merged in provider order.
  StremioStreamResult get result => _result;

  @override
  void dispose() {
    _disposed = true;
    for (final run in _running.values) {
      run.deadline.cancel();
      if (!run.cancel.isCompleted) run.cancel.complete();
    }
    _running.clear();
    _wakeAll();
    super.dispose();
  }

  /// Asks every provider that hasn't answered (remembered answers are used at once). Calling it again does nothing for
  /// providers already asked.
  void start() {
    for (final row in List.of(_rows)) {
      if (!row.state.isSearching || _running.containsKey(row.id)) continue;
      final hit = _cached(key, row.id);
      if (hit != null) {
        _set(row.id, LookupState.answered(hit));
      } else {
        _ask(row.id);
      }
    }
    _wakeAll();
  }

  /// Asks a provider that failed or timed out again.
  void retry(String id) {
    final index = _rows.indexWhere((r) => r.id == id);
    if (index < 0 || _rows[index].state.isSearching) return;
    _rows[index] = _rows[index].withState(LookupState.searching);
    notifyListeners();
    _ask(id);
  }

  /// Stops what is still running (they show as timed out).
  void cancel() {
    for (final entry in _running.entries.toList()) {
      entry.value.deadline.cancel();
      if (!entry.value.cancel.isCompleted) entry.value.cancel.complete();
      _set(entry.key, LookupState.timedOut);
    }
    _running.clear();
    _wakeAll();
  }

  bool get isFinished => !_rows.any((r) => r.state.isSearching);

  /// Names of the providers still searching, in order.
  List<String> get pending => [
    for (final r in _rows)
      if (r.state.isSearching) r.name,
  ];

  /// "Still searching: A, B and 3 more"; null when everyone answered.
  String? get pendingLine {
    final names = pending;
    if (names.isEmpty) return null;
    final shown = names.take(3).join(', ');
    return names.length > 3 ? currentL10n().mediaStillSearchingMore(shown, names.length - 3) : currentL10n().mediaStillSearching(shown);
  }

  /// Providers that failed or timed out.
  List<LookupRow> get failures => [
    for (final r in _rows)
      if (r.state.phase == LookupPhase.failed || r.state.phase == LookupPhase.timedOut) r,
  ];

  /// Waits until a web/debrid stream is there (plus [grace], so a slightly slower provider still competes) or every
  /// provider is done: what Play starts with instead of waiting for the slowest provider. A plugin's stream alone
  /// doesn't count while an add-on is still searching ([PluginStreamOrder]).
  Future<void> firstPlayable({Duration grace = const Duration(milliseconds: 1500)}) async {
    start();
    while (!isFinished &&
        !_disposed &&
        PluginStreamOrder.waitsForOthers(
          playable: _result.streams,
          plugins: pluginNames,
          othersSearching: _rows.any((r) => r.state.isSearching && !pluginNames.contains(r.name)),
        )) {
      await _nextChange();
    }
    final deadline = DateTime.now().add(grace);
    while (!isFinished && !_disposed && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  /// Waits until every provider is done.
  Future<void> finished() async {
    start();
    while (!isFinished && !_disposed) {
      await _nextChange();
    }
  }

  // MARK: Running

  /// The provider's run and its deadline; an answer from an older run (before a Retry) is ignored.
  void _ask(String id) {
    final job = _jobs[id];
    if (job == null) return;
    final generation = (_generations[id] ?? 0) + 1;
    _generations[id] = generation;
    final cancelled = Completer<void>();
    final limit = job.timeout ?? (job.isPlugin && timeout == providerTimeout ? pluginTimeout : timeout);
    // A placeholder until the timer starts (after `before`), so the job counts as running and can be cancelled.
    _running[id] = (cancel: cancelled, deadline: Timer(const Duration(days: 1), () {}));
    () async {
      final before = job.before;
      if (before != null) {
        try {
          await before().timeout(beforeTimeout);
        } on Object {
          // The job asks with what it has (or answers nothing).
        }
      }
      if (cancelled.isCompleted || _disposed || _generations[id] != generation) return;
      _running[id]?.deadline.cancel();
      final deadline = Timer(limit, () {
        if (!cancelled.isCompleted) cancelled.complete();
        _finish(id, generation, LookupState.timedOut);
      });
      _running[id] = (cancel: cancelled, deadline: deadline);
      LookupState state;
      try {
        state = LookupState.answered(await job.run(cancelled.future));
      } on StreamLookupCancelled {
        return;
      } catch (e) {
        if (cancelled.isCompleted) return;
        state = LookupState.failed(lookupErrorText(e));
      }
      _finish(id, generation, state);
    }();
  }

  void _finish(String id, int generation, LookupState state) {
    if (_disposed || _generations[id] != generation) return;
    final index = _rows.indexWhere((r) => r.id == id);
    if (index < 0 || !_rows[index].state.isSearching) return;
    final answer = state.answer;
    if (answer != null) _remember(key, id, answer);
    final run = _running.remove(id);
    run?.deadline.cancel();
    if (run != null && !run.cancel.isCompleted) run.cancel.complete();
    _set(id, state);
    _wakeAll();
  }

  void _set(String id, LookupState state) {
    final index = _rows.indexWhere((r) => r.id == id);
    if (index < 0) return;
    _rows[index] = _rows[index].withState(state);
    _result = StremioStreams.merge([
      for (final r in _rows) ?r.state.answer,
    ]);
    if (!_disposed) notifyListeners();
  }

  Future<void> _nextChange() {
    final waiter = Completer<void>();
    _waiters.add(waiter);
    return waiter.future;
  }

  void _wakeAll() {
    final waiting = List.of(_waiters);
    _waiters.clear();
    for (final w in waiting) {
      if (!w.isCompleted) w.complete();
    }
  }

  // MARK: Shared lookups

  static final _live = <String, (DateTime, StreamLookup)>{};

  /// The lookup for [key] started in the last few minutes (Play and the player's late streams share one), else a new
  /// one. One that finished with failures is made again (its remembered answers make that instant).
  static Future<StreamLookup> shared({
    required String key,
    required Future<List<StreamProviderJob>> Function() jobs,
  }) async {
    final now = DateTime.now();
    _live.removeWhere((_, v) => now.difference(v.$1) >= answerTtl);
    final existing = _live[key]?.$2;
    if (existing != null && !(existing.isFinished && existing.failures.isNotEmpty)) return existing;
    final lookup = StreamLookup(key: key, jobs: await jobs());
    _live[key] = (now, lookup);
    return lookup;
  }

  // MARK: Remembered answers

  static final _answers = <String, (DateTime, StremioStreamResult)>{};

  static StremioStreamResult? _cached(String key, String id) {
    final hit = _answers['$key|$id'];
    if (hit == null || DateTime.now().difference(hit.$1) >= answerTtl) return null;
    return hit.$2;
  }

  static void _remember(String key, String id, StremioStreamResult answer) {
    final now = DateTime.now();
    _answers.removeWhere((_, v) => now.difference(v.$1) >= answerTtl);
    _answers['$key|$id'] = (now, answer);
  }

  /// Forgets every remembered answer (tests).
  static void forgetAnswers() {
    _answers.clear();
    _live.clear();
  }
}
