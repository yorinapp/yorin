/// Reading habit settings (iOS `HabitSettings`): the optional daily goal, the reader's "Chapter 7 today" note, the
/// "Pick up again" row, how the goal is counted, the reading lock and the days met. J2K/iOS key names, so a value
/// means the same in sync and in a backup. Register [HabitKeys.synced] in `SettingKeys.all` (see the report).
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../data/settings/settings_providers.dart';
import '../../data/settings/settings_store.dart';
import '../../l10n/l10n.dart';

abstract final class HabitKeys {
  static const goalEnabled = BoolKey('habits_daily_goal_enabled', SettingKind.bool, false);
  static const dailyGoal = IntKey('habits_daily_goal', SettingKind.int, 5);
  static const readerToast = BoolKey('habits_reader_toast', SettingKind.bool, true);
  static const pickUpAgain = BoolKey('habits_pick_up_again', SettingKind.bool, true);

  /// `number` or `queue`; any other stored value reads as `number`.
  static const goalMode = StringKey('habits_goal_mode', SettingKind.string, 'number');
  static const readingLock = BoolKey('habits_reading_lock', SettingKind.bool, false);
  static const metDays = StringsKey('habits_met_days', SettingKind.strings, []);

  /// Device-only: never synced, never backed up. 0 is "not set".
  static const unlockedUntil = IntKey('habits_lock_unlocked_until', SettingKind.int, 0, synced: false);
  static const resetRequestedAt = IntKey('habits_lock_reset_requested_at', SettingKind.int, 0, synced: false);

  /// Device-only: series hidden from the catch-up banner, a JSON object from series id to the read it was hidden at.
  static const catchUpHidden = StringKey('habits_catch_up_hidden', SettingKind.string, '', synced: false);

  /// Recaps already opened or dismissed, and the Weeks/Months pick on the recaps page.
  static const recapsSeen = StringsKey('recaps_seen_periods', SettingKind.strings, [], synced: false);
  static const recapsKind = StringKey('recaps_kind', SettingKind.string, 'week', synced: false);

  /// Library insight settings kept beside the habits on iOS (`LibraryInsightsSettings`).
  static const stalledEnabled = BoolKey('library_stalled_enabled', SettingKind.bool, true);
  static const stalledDays = IntKey('library_stalled_days', SettingKind.int, 30);
  static const stalledFilter = BoolKey('library_filter_stalled', SettingKind.bool, false);
  static const statusBadges = BoolKey('library_status_badges', SettingKind.bool, true);

  /// The keys that sync and travel in backups.
  static const synced = <SettingKey<Object>>[
    goalEnabled,
    dailyGoal,
    readerToast,
    pickUpAgain,
    goalMode,
    readingLock,
    metDays,
    stalledEnabled,
    stalledDays,
    stalledFilter,
    statusBadges,
  ];
}

enum GoalMode { number, queue }

class HabitSettingsState {
  const HabitSettingsState({
    this.goalEnabled = false,
    this.dailyGoal = 5,
    this.readerToast = true,
    this.pickUpAgain = true,
    this.goalMode = GoalMode.number,
    this.readingLock = false,
    this.metDays = const [],
    this.unlockedUntil,
    this.resetRequestedAt,
  });

  static const goalRange = (min: 1, max: 50);

  final bool goalEnabled;
  final int dailyGoal;
  final bool readerToast;
  final bool pickUpAgain;
  final GoalMode goalMode;
  final bool readingLock;

  /// Local dates (`YYYY-MM-DD`) on which the goal was met; only grows, sorted.
  final List<String> metDays;
  final int? unlockedUntil;
  final int? resetRequestedAt;

  /// The daily goal when it's on.
  int? get activeGoal => goalEnabled ? dailyGoal : null;

  /// The goal is the Binge queue's plan.
  bool get queueMode => goalEnabled && goalMode == GoalMode.queue;

  /// The lock is on and has a goal to wait for.
  bool get lockActive => goalEnabled && readingLock;

  /// Nothing of the reading plan is in use: its settings row says "Off".
  bool get allOff => !goalEnabled && !readingLock;

  /// The Settings list's value for the "Reading habits" row.
  String get rowValue {
    final l10n = currentL10n();
    if (!goalEnabled) return l10n.commonOff;
    return goalMode == GoalMode.queue ? l10n.habitsQueue : l10n.habitsADay(dailyGoal);
  }

  static HabitSettingsState load(SettingsStore store) {
    final goal = store.get(HabitKeys.dailyGoal);
    final until = store.get(HabitKeys.unlockedUntil);
    final reset = store.get(HabitKeys.resetRequestedAt);
    return HabitSettingsState(
      goalEnabled: store.get(HabitKeys.goalEnabled),
      dailyGoal: goal >= goalRange.min && goal <= goalRange.max ? goal : 5,
      readerToast: store.get(HabitKeys.readerToast),
      pickUpAgain: store.get(HabitKeys.pickUpAgain),
      goalMode: store.get(HabitKeys.goalMode) == 'queue' ? GoalMode.queue : GoalMode.number,
      readingLock: store.get(HabitKeys.readingLock),
      metDays: store.get(HabitKeys.metDays),
      unlockedUntil: until > 0 ? until : null,
      resetRequestedAt: reset > 0 ? reset : null,
    );
  }
}

/// The settings store, or null before it is open.
SettingsStore? _store(Ref ref) => ref.read(settingsStoreProvider).value;

class HabitSettingsNotifier extends Notifier<HabitSettingsState> {
  static final _names = {for (final k in HabitKeys.synced) k.name, HabitKeys.unlockedUntil.name, HabitKeys.resetRequestedAt.name};

  @override
  HabitSettingsState build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return const HabitSettingsState();
    final sub = store.changes.where(_names.contains).listen((_) => state = HabitSettingsState.load(store));
    ref.onDispose(sub.cancel);
    return HabitSettingsState.load(store);
  }

  Future<void> _set<T extends Object>(SettingKey<T> key, T value) async => _store(ref)?.set(key, value);

  Future<void> setGoalEnabled(bool on) => _set(HabitKeys.goalEnabled, on);
  Future<void> setDailyGoal(int goal) =>
      _set(HabitKeys.dailyGoal, goal.clamp(HabitSettingsState.goalRange.min, HabitSettingsState.goalRange.max));
  Future<void> setReaderToast(bool on) => _set(HabitKeys.readerToast, on);
  Future<void> setPickUpAgain(bool on) => _set(HabitKeys.pickUpAgain, on);
  Future<void> setGoalMode(GoalMode mode) => _set(HabitKeys.goalMode, mode.name);
  Future<void> setReadingLock(bool on) => _set(HabitKeys.readingLock, on);
  Future<void> setUnlockedUntil(int? millis) => _set(HabitKeys.unlockedUntil, millis ?? 0);
  Future<void> setResetRequestedAt(int? millis) => _set(HabitKeys.resetRequestedAt, millis ?? 0);

  /// Notes that the goal was met on [day]; true when that was new.
  Future<bool> addMetDay(String day) async {
    if (state.metDays.contains(day)) return false;
    await _set(HabitKeys.metDays, ([...state.metDays, day]..sort()));
    return true;
  }
}

final habitSettingsProvider = NotifierProvider<HabitSettingsNotifier, HabitSettingsState>(HabitSettingsNotifier.new);

/// Series hidden from the catch-up banner: series id to the read it was hidden at.
Map<String, int> decodeCatchUpHidden(String stored) {
  if (stored.isEmpty) return {};
  try {
    final decoded = jsonDecode(stored);
    if (decoded is! Map) return {};
    return {for (final e in decoded.entries) if (e.value is num) '${e.key}': (e.value as num).toInt()};
  } catch (_) {
    return {};
  }
}

/// The catch-up banner's hidden series, live.
final catchUpHiddenProvider = NotifierProvider<CatchUpHiddenNotifier, Map<String, int>>(CatchUpHiddenNotifier.new);

class CatchUpHiddenNotifier extends Notifier<Map<String, int>> {
  @override
  Map<String, int> build() {
    final store = ref.watch(settingsStoreProvider).value;
    return store == null ? {} : decodeCatchUpHidden(store.get(HabitKeys.catchUpHidden));
  }

  Future<void> hide(int seriesId, int lastRead) async {
    state = {...state, '$seriesId': lastRead};
    await _store(ref)?.set(HabitKeys.catchUpHidden, jsonEncode(state));
  }
}

/// Recaps already opened or dismissed.
final recapsSeenProvider = NotifierProvider<RecapsSeenNotifier, Set<String>>(RecapsSeenNotifier.new);

class RecapsSeenNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    final store = ref.watch(settingsStoreProvider).value;
    return store == null ? {} : store.get(HabitKeys.recapsSeen).toSet();
  }

  Future<void> markSeen(String key) async {
    final store = _store(ref);
    if (store == null || state.contains(key)) return;
    final all = store.get(HabitKeys.recapsSeen);
    final next = all.contains(key) ? all : [...all, key];
    final trimmed = next.length > 24 ? next.sublist(next.length - 24) : next;
    state = trimmed.toSet();
    await store.set(HabitKeys.recapsSeen, trimmed);
  }
}
