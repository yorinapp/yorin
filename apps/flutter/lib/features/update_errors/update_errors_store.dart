/// The failures of the last library update (manga, media and novels), kept in the settings so they survive a restart
/// (iOS `UpdateErrors`, Android `UpdateErrorStore`). A run clears its libraries' old failures when it starts and
/// writes the new ones when it ends; the "Update errors" screen lists them and retries them.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart' show nowMillis;
import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../data/settings/settings_providers.dart';
import '../../data/settings/settings_store.dart';
import '../novels/details/novel_refresher.dart' show refreshNovel;
import '../recents/library_update/library_updater.dart' show libraryUpdaterProvider;
import '../recents/media_update_service.dart' show mediaUpdateServiceProvider;
import 'update_failures.dart';

abstract final class UpdateErrorKeys {
  /// The log as JSON (`UpdateFailureLog.encode`), per device.
  static const log = StringKey('update_errors_log', SettingKind.string, '', synced: false);

  /// Failures were seen on the screen up to this run (its `finishedAt`): the banner hides until the next run.
  static const seenAt = IntKey('update_errors_seen_at', SettingKind.int, 0, synced: false);
}

class UpdateErrorsState {
  const UpdateErrorsState({this.log = const UpdateFailureLog(), this.seenAt = 0, this.retrying = const {}});

  final UpdateFailureLog log;
  final int seenAt;

  /// Failures being retried now, by [UpdateFailure.id].
  final Set<String> retrying;

  List<UpdateFailure> get failures => log.failures;
  int get count => log.count;

  DateTime? get finishedAt => log.finishedAt > 0 ? DateTime.fromMillisecondsSinceEpoch(log.finishedAt) : null;

  /// The library banner: failures from a run the screen has not shown yet.
  bool get showsBanner => log.failures.isNotEmpty && log.finishedAt > seenAt;

  UpdateErrorsState copyWith({UpdateFailureLog? log, int? seenAt, Set<String>? retrying}) =>
      UpdateErrorsState(log: log ?? this.log, seenAt: seenAt ?? this.seenAt, retrying: retrying ?? this.retrying);
}

class UpdateErrorsNotifier extends Notifier<UpdateErrorsState> implements UpdateFailureSink {
  SettingsStore? get _store => ref.read(settingsStoreProvider).value;

  @override
  UpdateErrorsState build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return const UpdateErrorsState();
    // Another isolate's run (a background update) writes the log: follow the store.
    final subscription = store.changes
        .where((name) => name == UpdateErrorKeys.log.name || name == UpdateErrorKeys.seenAt.name)
        .listen((_) => state = _read(store).copyWith(retrying: state.retrying));
    ref.onDispose(subscription.cancel);
    return _read(store);
  }

  static UpdateErrorsState _read(SettingsStore store) => UpdateErrorsState(
    log: UpdateFailureLog.decode(store.get(UpdateErrorKeys.log)),
    seenAt: store.get(UpdateErrorKeys.seenAt),
  );

  void _update(UpdateFailureLog next) {
    if (next == state.log) return;
    state = state.copyWith(log: next);
    unawaited(_store?.set(UpdateErrorKeys.log, next.encode()));
  }

  void markSeen() {
    final at = state.log.finishedAt;
    if (at == state.seenAt) return;
    state = state.copyWith(seenAt: at);
    unawaited(_store?.set(UpdateErrorKeys.seenAt, at));
  }

  /// A run of these libraries starts: their old failures leave.
  @override
  void starting(Set<UpdateFailureKind> kinds) => _update(state.log.starting(kinds));

  /// A run of these libraries ends with these failures.
  @override
  void finished(Set<UpdateFailureKind> kinds, List<UpdateFailure> failures) =>
      _update(state.log.finished(kinds, failures, at: nowMillis()));

  /// A partial run (one category) adds its failures to the log without clearing the others.
  @override
  void add(List<UpdateFailure> failures) {
    if (failures.isEmpty) return;
    var merged = state.log;
    for (final f in failures) {
      merged = merged.replacing(f);
    }
    _update(UpdateFailureLog(finishedAt: nowMillis() > merged.finishedAt ? nowMillis() : merged.finishedAt, failures: merged.failures));
  }

  // MARK: Retry

  /// Updates one title again. A title that works leaves the list; one that fails again shows its new reason.
  Future<void> retry(UpdateFailure failure) async {
    if (state.retrying.contains(failure.id)) return;
    state = state.copyWith(retrying: {...state.retrying, failure.id});
    try {
      await _run(failure);
      _update(state.log.resolving({failure.id}));
    } catch (error) {
      _update(
        state.log.replacing(
          UpdateFailure.fromError(
            kind: failure.kind,
            titleId: failure.titleId,
            title: failure.title,
            coverUrl: failure.coverUrl,
            sourceId: failure.sourceId,
            sourceName: failure.sourceName,
            error: error,
          ),
        ),
      );
    } finally {
      state = state.copyWith(retrying: {...state.retrying}..remove(failure.id));
    }
  }

  /// Retries every listed title, one after the other. True when none is left.
  Future<bool> retryAll() async {
    for (final failure in [...state.failures]) {
      await retry(failure);
    }
    return state.failures.isEmpty;
  }

  /// Drops the failures of titles that left the library since (removed, or moved to another source with Migrate).
  void prune() {
    final gone = <String>{};
    for (final f in state.failures) {
      final inLibrary = switch (f.kind) {
        UpdateFailureKind.manga => ref.read(mangaRepositoryProvider).byId(f.titleId)?.favorite ?? false,
        UpdateFailureKind.media => ref.read(mediaRepositoryProvider).byId(f.titleId)?.favorite ?? false,
        UpdateFailureKind.novel => ref.read(novelRepositoryProvider).byId(f.titleId)?.favorite ?? false,
      };
      if (!inLibrary) gone.add(f.id);
    }
    if (gone.isNotEmpty) _update(state.log.resolving(gone));
  }

  /// Refreshes one title the way the library update does, throwing what went wrong.
  Future<void> _run(UpdateFailure failure) async {
    switch (failure.kind) {
      case UpdateFailureKind.manga:
        await ref.read(libraryUpdaterProvider).refreshOne(failure.titleId);
      case UpdateFailureKind.media:
        await ref.read(mediaUpdateServiceProvider).refreshOne(failure.titleId);
      case UpdateFailureKind.novel:
        final novel = ref.read(novelRepositoryProvider).byId(failure.titleId);
        if (novel == null) throw StateError('Title not found in the library');
        await refreshNovel(ref, novel);
    }
  }
}

final updateErrorsProvider = NotifierProvider<UpdateErrorsNotifier, UpdateErrorsState>(UpdateErrorsNotifier.new);
