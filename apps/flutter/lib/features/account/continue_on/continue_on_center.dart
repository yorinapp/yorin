import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/account/continue_on.dart';
import '../../../data/account/realtime.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../data/settings/settings_store.dart';
import '../../../l10n/l10n.dart';
import '../account_controller.dart';
import '../account_providers.dart';
import '../account_state.dart';

/// One card: the record and the device's name.
class ContinueOnItem {
  const ContinueOnItem({required this.card, required this.deviceName});
  final ContinueOnCard card;
  final String deviceName;

  String get id => card.deviceId;

  @override
  bool operator ==(Object other) => other is ContinueOnItem && other.card == card && other.deviceName == deviceName;
  @override
  int get hashCode => Object.hash(card, deviceName);
}

class ContinueOnState {
  const ContinueOnState({this.items = const [], this.revision = 0, this.showEnabled = true});

  /// The cards to show, newest first, at most three.
  final List<ContinueOnItem> items;

  /// Bumped whenever the rows change, so title pages look at their hint again.
  final int revision;

  /// "Show what my other devices are playing": on by default, per device.
  final bool showEnabled;

  ContinueOnState copyWith({List<ContinueOnItem>? items, int? revision, bool? showEnabled}) => ContinueOnState(
    items: items ?? this.items,
    revision: revision ?? this.revision,
    showEnabled: showEnabled ?? this.showEnabled,
  );
}

/// Continue on, the receiving side (iOS `ContinueOnCenter`): what the account's other devices are playing or
/// reading, as cards. Reads the rows when the app comes to the foreground, listens on Realtime while it stays
/// there, and polls every 30 s while the socket is down. Nothing runs in the background.
final continueOnCenterProvider = NotifierProvider<ContinueOnCenter, ContinueOnState>(ContinueOnCenter.new);

class ContinueOnCenter extends Notifier<ContinueOnState> {
  static const pollInterval = Duration(seconds: 30);

  SettingsStore? _store;
  var _records = <String, NowPlayingRecord>{};
  var _names = <String, String>{};
  RealtimeClient? _realtime;
  StreamSubscription<RealtimeEvent>? _listener;
  Timer? _ticker;
  bool _socketJoined = false;
  int _generation = 0;
  var _dismissed = <ContinueOnDismissal>{};

  @override
  ContinueOnState build() {
    _store = ref.watch(settingsStoreProvider).value;
    ref.onDispose(_stopListening);
    _dismissed = _loadDismissed();
    return ContinueOnState(showEnabled: _store?.get(AccountKeys.continueOnShow) ?? true);
  }

  Set<ContinueOnDismissal> _loadDismissed() {
    final text = _store?.get(AccountKeys.continueOnDismissed) ?? '[]';
    try {
      final list = jsonDecode(text);
      if (list is! List) return {};
      return list.map(ContinueOnDismissal.fromJson).whereType<ContinueOnDismissal>().toSet();
    } on FormatException {
      return {};
    }
  }

  AccountState get _account => ref.read(accountControllerProvider);

  /// Turning it off stops listening and fetching and hides the cards and hints; on subscribes and fetches at once.
  Future<void> setShowEnabled(bool on) async {
    if (on == state.showEnabled) return;
    await _store?.set(AccountKeys.continueOnShow, on);
    state = state.copyWith(showEnabled: on);
    on ? appBecameActive() : reset();
  }

  // Lifecycle.

  /// The app is in the foreground and the account is signed in: read the rows, listen, and keep the cards fresh.
  void appBecameActive() {
    final account = _account;
    final api = ref.read(accountApiProvider);
    if (!ContinueOn.receives(showSetting: state.showEnabled, signedIn: account.isSignedIn, held: account.isHeld) ||
        api == null) {
      reset();
      return;
    }
    if (_realtime == null) {
      final client = RealtimeClient(api);
      _realtime = client;
      _listener = client.events.listen((event) => unawaited(_handle(event)));
      client.start();
    }
    _ticker ??= Timer.periodic(pollInterval, (_) => unawaited(_socketJoined ? recompute() : refresh()));
    unawaited(refresh());
  }

  /// Nothing runs in the background: the socket closes and the timers stop.
  void appEnteredBackground() => _stopListening();

  /// Signed out, or the account is held back: nothing to show.
  void reset() {
    _stopListening();
    _records = {};
    _names = {};
    if (state.items.isNotEmpty) state = state.copyWith(items: const []);
  }

  void _stopListening() {
    unawaited(_listener?.cancel());
    _listener = null;
    _ticker?.cancel();
    _ticker = null;
    _socketJoined = false;
    final realtime = _realtime;
    _realtime = null;
    if (realtime != null) unawaited(realtime.dispose());
  }

  // Data.

  Future<void> _loadNames() async {
    final api = ref.read(accountApiProvider);
    if (api == null) return;
    try {
      final devices = await api.devices();
      _names = {for (final d in devices.reversed) d.id: d.name};
    } catch (_) {}
  }

  /// Reads every row and the device names once.
  Future<void> refresh() async {
    final api = ref.read(accountApiProvider);
    if (!state.showEnabled || api == null || !_account.isSignedIn) return;
    try {
      final rows = await api.nowPlaying();
      final fresh = <String, NowPlayingRecord>{};
      for (final row in rows) {
        final record = row.record();
        if (record == null) continue;
        final kept = fresh[record.deviceId];
        if (kept != null && kept.at >= record.at) continue;
        fresh[record.deviceId] = record;
      }
      _records = fresh;
      await _loadNames();
    } catch (_) {
      // Reading failed; the cards stay as they were until the next try.
    }
    await recompute();
  }

  Future<void> _handle(RealtimeEvent event) async {
    switch (event) {
      case RealtimeJoined(:final ok):
        _socketJoined = ok;
        // Anything written between the read and the join.
        if (ok) await refresh();
      case RealtimeDisconnected() || RealtimeChannelClosed():
        _socketJoined = false;
      case RealtimeNowPlayingSet(:final row):
        final record = row.record();
        if (record == null) return;
        final kept = _records[record.deviceId];
        if (kept != null && kept.at > record.at) return;
        _records[record.deviceId] = record;
        if (!_names.containsKey(record.deviceId)) await _loadNames();
        await recompute();
      case RealtimeNowPlayingClear(:final deviceId):
        _records.remove(deviceId);
        await recompute();
      case RealtimeOther():
        break;
    }
  }

  int get _serverNow => DateTime.now().millisecondsSinceEpoch + _account.clockOffset;

  /// Picks the cards again from what is known, with this device's own progress and the dismissed ones.
  Future<void> recompute() async {
    final account = _account;
    if (!state.showEnabled || !account.isSignedIn) {
      if (state.items.isNotEmpty) state = state.copyWith(items: const []);
      return;
    }
    final mine = ++_generation;
    final offset = account.clockOffset;
    final thisDevice = account.deviceId;
    final named = [
      for (final record in _records.values) record.copyWith(deviceName: _names[record.deviceId] ?? currentL10n().accountAnotherDevice),
    ];
    final progress = <ContinueOnLocalProgress>[];
    final database = ref.read(cloudDatabaseProvider);
    for (final key in {for (final r in named) if (r.deviceId != thisDevice) r.itemKey}) {
      try {
        for (final row in await database.localProgress(key)) {
          progress.add(ContinueOnLocalProgress(
            itemKey: key,
            unitKey: row.unitKey,
            position: row.finished ? 0x7FFFFFFFFFFFFFFF : row.position,
            updatedAt: row.updatedAt + offset,
          ));
        }
      } catch (_) {}
    }
    if (mine != _generation) return;
    final cards = ContinueOn.pick(
      named,
      thisDeviceId: thisDevice,
      nowMs: _serverNow,
      localProgress: progress,
      dismissed: _dismissed,
    );
    final next = [for (final c in cards) ContinueOnItem(card: c, deviceName: c.record.deviceName)];
    state = state.copyWith(revision: state.revision + 1, items: _same(next, state.items) ? state.items : next);
  }

  static bool _same(List<ContinueOnItem> a, List<ContinueOnItem> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  // Dismissing.

  /// Hides the card until that device writes something newer.
  Future<void> dismiss(ContinueOnItem item) async {
    _dismissed.add(ContinueOnDismissal(deviceId: item.card.deviceId, at: item.card.record.at));
    // Keep the newest 50.
    if (_dismissed.length > 50) {
      _dismissed = (_dismissed.toList()..sort((a, b) => b.at.compareTo(a.at))).take(50).toSet();
    }
    await _store?.set(AccountKeys.continueOnDismissed, jsonEncode([for (final d in _dismissed) d.toJson()]));
    state = state.copyWith(items: state.items.where((i) => i.id != item.id).toList());
  }

  /// The newest record another device wrote for a title (the title page's hint), unless this device has already
  /// continued past it.
  Future<NowPlayingRecord?> hintRecord(String itemKey) async {
    final account = _account;
    if (!state.showEnabled || !account.isSignedIn) return null;
    final candidates = _records.values
        .where((r) => r.itemKey == itemKey && r.deviceId != account.deviceId && r.state != NowPlayingState.finished)
        .toList();
    if (candidates.isEmpty) return null;
    final record = candidates.reduce((a, b) => a.at >= b.at ? a : b);
    final offset = account.clockOffset;
    final local = await ref.read(cloudDatabaseProvider).localProgress(itemKey);
    final continuedHere = local.any((p) =>
        p.unitKey == record.unitKey && p.updatedAt + offset > record.at && (p.finished || p.position >= record.position));
    if (continuedHere) return null;
    return record.copyWith(deviceName: _names[record.deviceId] ?? currentL10n().accountAnotherDevice);
  }

  /// "Watching now · Frieren S1 E4" for a device whose record is playing and recent, else null (Settings › Devices).
  String? playingNow(String deviceId) {
    final record = _records[deviceId];
    if (record == null || record.state != NowPlayingState.playing) return null;
    if (_serverNow - record.at > ContinueOn.silentAfterMs) return null;
    final label = record.unitLabel;
    final unit = label == null || label.isEmpty ? '' : ' $label';
    final title = '${record.title ?? ''}$unit';
    return record.kind == NowPlayingKind.media ? currentL10n().accountWatchingNow(title) : currentL10n().accountReadingNow(title);
  }
}

