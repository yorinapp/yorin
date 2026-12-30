import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/account/cloud_row.dart';
import '../../../data/account/continue_on.dart';
import '../../../data/settings/settings_providers.dart';
import '../account_controller.dart';
import '../account_providers.dart';
import '../account_state.dart';

/// Continue on, the sending side (iOS `NowPlayingPublisher`, `docs/continue-on.md`): this device's one now-playing
/// row. The player and the reader hand over a record when something worth sharing happens; this decides whether to
/// send it (signed in, setting on) and sends it without ever blocking them: one request at a time, the newest record
/// wins, at most one a second, and a failed write is dropped silently (the next event retries).
final nowPlayingPublisherProvider = NotifierProvider<NowPlayingPublisher, bool>(NowPlayingPublisher.new);

class NowPlayingPublisher extends Notifier<bool> {
  /// A reading position waits this long before it is sent, so paging through a chapter is one write.
  static const readingDebounce = Duration(seconds: 15);

  /// A playing video repeats its record this often, so other devices see it is still running.
  static const heartbeat = Duration(seconds: 60);
  static const minimumSpacing = Duration(seconds: 1);

  NowPlayingRecord? _pending;
  bool _flushing = false;
  DateTime? _lastSent;
  Timer? _readingTimer;
  NowPlayingRecord? _laterReading;

  /// Bumped by [clear], so a write that was waiting for its turn does not undo it.
  int _epoch = 0;

  /// "Share what I'm playing with my devices": on by default, per device.
  @override
  bool build() {
    ref.onDispose(() => _readingTimer?.cancel());
    return ref.watch(settingsStoreProvider).value?.get(AccountKeys.continueOnShare) ?? true;
  }

  bool get enabled => state;

  /// Off deletes this device's row.
  Future<void> setEnabled(bool on) async {
    if (on == state) return;
    await ref.read(settingsStoreProvider).value?.set(AccountKeys.continueOnShare, on);
    state = on;
    if (!on) clear();
  }

  AccountState get _account => ref.read(accountControllerProvider);

  /// Signed in, beta not holding the account back, setting on.
  bool get isActive => state && _account.isSignedIn && !_account.isHeld;

  /// The device id, for building records.
  String get deviceId => _account.deviceId;

  /// "Now" on the server's clock.
  int get serverNowMs => DateTime.now().millisecondsSinceEpoch + _account.clockOffset;

  // Sending.

  /// Sends [record] as soon as the spacing allows.
  void publish(NowPlayingRecord record) {
    if (!isActive) return;
    _readingTimer?.cancel();
    _readingTimer = null;
    _pending = record;
    if (!_flushing) {
      _flushing = true;
      unawaited(_flush());
    }
  }

  /// A reading position: the first change starts a 15 s wait, later ones replace what will be sent.
  void publishReadingLater(NowPlayingRecord record) {
    if (!isActive) return;
    _laterReading = record;
    _readingTimer ??= Timer(readingDebounce, () {
      _readingTimer = null;
      final later = _laterReading;
      _laterReading = null;
      if (later != null) publish(later);
    });
  }

  /// Reading: a chapter opened or changed, or the reader closed, goes out at once; page turns wait 15 s.
  void shareReading(NowPlayingRecord? record, {required bool immediately}) {
    if (record == null) return;
    if (immediately || record.state == NowPlayingState.finished) {
      publish(record);
    } else {
      publishReadingLater(record);
    }
  }

  /// Deletes this device's row and drops whatever waits to be sent.
  void clear() {
    _epoch++;
    _pending = null;
    _laterReading = null;
    _readingTimer?.cancel();
    _readingTimer = null;
    final api = ref.read(accountApiProvider);
    if (api == null || _account.session == null) return;
    final device = _account.deviceId;
    unawaited(api.nowPlayingClear(device).catchError((_) {}));
  }

  Future<void> _flush() async {
    try {
      while (_pending != null) {
        final mine = _epoch;
        final last = _lastSent;
        if (last != null) {
          final wait = minimumSpacing - DateTime.now().difference(last);
          if (wait > Duration.zero) await Future<void>.delayed(wait);
        }
        // The newest record may have replaced it while waiting.
        final next = _pending;
        final api = ref.read(accountApiProvider);
        if (mine != _epoch || next == null || api == null || !isActive) {
          _pending = null;
          return;
        }
        _pending = null;
        _lastSent = DateTime.now();
        try {
          await api.nowPlayingSet(device: _account.deviceId, record: next);
        } catch (_) {}
      }
    } finally {
      _flushing = false;
    }
  }

  /// The record for a chapter being read. `unitLabel` is "Ch. 12" when the chapter has a number, else its name.
  NowPlayingRecord? readingRecord({
    required int sourceId,
    required String mangaUrl,
    required String title,
    String? cover,
    required String chapterUrl,
    required String chapterName,
    required double chapterNumber,
    required int page,
    required int pageCount,
    required String sourceName,
    required bool finished,
    NowPlayingKind kind = NowPlayingKind.manga,
  }) {
    if (deviceId.isEmpty) return null;
    return NowPlayingRecord(
      deviceId: deviceId,
      deviceName: '',
      kind: kind,
      itemKey: kind == NowPlayingKind.novel ? CloudKeys.novel(sourceId, mangaUrl) : CloudKeys.manga(sourceId, mangaUrl),
      title: title,
      cover: cover,
      unitKey: CloudKeys.chapter(chapterUrl),
      unitLabel: chapterNumber >= 0 ? 'Ch. ${CloudKeys.format(chapterNumber)}' : chapterName,
      position: page < 0 ? 0 : page,
      length: pageCount < 0 ? 0 : pageCount,
      source: NowPlayingOrigin(id: '$sourceId', name: sourceName),
      state: finished ? NowPlayingState.finished : NowPlayingState.paused,
      at: serverNowMs,
    );
  }
}

/// The episode a player is on, as the tracker needs it.
class NowPlayingEpisode {
  const NowPlayingEpisode({required this.id, required this.unitKey, required this.label});

  final int id;

  /// `ep:<season>:<number>` ([CloudKeys.episode]); null when the episode has no number (nothing is shared).
  final String? unitKey;

  /// "S1 E4", or "" when the player doesn't show episodes.
  final String label;
}

enum NowPlayingPlayback { play, pause, close }

/// Publishes what the player is playing (iOS `NowPlayingVideoHooks`): on play, pause, seek, episode change and close,
/// and every 60 s while playing. One per player session; incognito sessions get none. The player calls these from
/// its callbacks, so playback never waits for them.
class NowPlayingVideoTracker {
  NowPlayingVideoTracker({
    required this.publisher,
    required this.itemKey,
    required this.title,
    required this.cover,
    required this.sourceId,
    required this.sourceName,
    required NowPlayingEpisode start,
    this.lastEpisodeId,
    this.provider,
  }) : _episode = start;

  final NowPlayingPublisher publisher;
  final String itemKey;
  final String title;
  final String? cover;
  final int sourceId;
  final String sourceName;
  final int? lastEpisodeId;

  /// The add-on or server that played it.
  final NowPlayingOrigin? provider;

  NowPlayingEpisode _episode;
  NowPlayingState _state = NowPlayingState.paused;
  int _positionMs = 0;
  int _durationMs = 0;
  DateTime _positionAt = DateTime.now();
  bool _watchedLast = false;
  Timer? _beat;

  /// A position further than this from where playback would be is a seek.
  static const seekJumpMs = 3000;

  int get _estimatedMs {
    if (_state != NowPlayingState.playing) return _positionMs;
    final running = _positionMs + DateTime.now().difference(_positionAt).inMilliseconds;
    return _durationMs > 0 && running > _durationMs ? _durationMs : running;
  }

  void playback(NowPlayingPlayback event, NowPlayingEpisode episode, {required int positionMs, required int durationMs}) {
    _episode = episode;
    _positionMs = positionMs;
    _durationMs = durationMs;
    _positionAt = DateTime.now();
    switch (event) {
      case NowPlayingPlayback.play:
        _state = NowPlayingState.playing;
        _beat?.cancel();
        _beat = Timer.periodic(NowPlayingPublisher.heartbeat, (_) {
          if (_state == NowPlayingState.playing) _publish(finishing: false);
        });
      case NowPlayingPlayback.pause:
      case NowPlayingPlayback.close:
        _state = NowPlayingState.paused;
        _beat?.cancel();
        _beat = null;
    }
    _publish(finishing: event != NowPlayingPlayback.play);
  }

  void progress(NowPlayingEpisode episode, {required int positionMs, required int durationMs}) {
    final expected = _estimatedMs;
    _episode = episode;
    _positionMs = positionMs;
    if (durationMs > 0) _durationMs = durationMs;
    _positionAt = DateTime.now();
    if (_state == NowPlayingState.playing && (positionMs - expected).abs() > seekJumpMs) _publish(finishing: false);
  }

  void episodeChanged(NowPlayingEpisode episode, {required int positionMs, required int durationMs}) {
    _episode = episode;
    _positionMs = positionMs;
    _durationMs = durationMs;
    _positionAt = DateTime.now();
    _watchedLast = false;
    if (_state == NowPlayingState.playing) _publish(finishing: false);
  }

  void watched(NowPlayingEpisode episode) {
    if (episode.id == lastEpisodeId) _watchedLast = true;
  }

  void dispose() {
    _beat?.cancel();
    _beat = null;
  }

  /// [finishing]: the player paused or closed, so the last episode being watched ends the title.
  void _publish({required bool finishing}) {
    final unit = _episode.unitKey;
    if (!publisher.isActive || unit == null) return;
    final state = finishing && _watchedLast && _episode.id == lastEpisodeId ? NowPlayingState.finished : _state;
    publisher.publish(NowPlayingRecord(
      deviceId: publisher.deviceId,
      deviceName: '',
      kind: NowPlayingKind.media,
      itemKey: itemKey,
      title: title,
      cover: cover,
      unitKey: unit,
      unitLabel: _episode.label.replaceAll('·', ' '),
      position: state == NowPlayingState.finished ? _durationMs : _estimatedMs,
      length: _durationMs,
      source: NowPlayingOrigin(id: '$sourceId', name: sourceName),
      provider: provider,
      state: state,
      at: publisher.serverNowMs,
    ));
  }
}
