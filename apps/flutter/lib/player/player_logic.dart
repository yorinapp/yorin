/// The player's pure rules, ported from iOS: the sleep timer, gesture math, double-tap seeking, per-title track
/// memory, subtitle and audio selection, two-tap sync, prefetching and the quality list. No Flutter imports.
library;

import 'dart:convert';
import 'dart:math' as math;

import '../domain/media/media.dart';
import '../l10n/l10n.dart';

// MARK: Sleep timer

/// The sleep timer: after some minutes, at the end of this episode, or at the end of the next N episodes.
class SleepTimer {
  SleepTimer.minutes(int minutes, {DateTime? now})
    : mode = SleepMode.minutes,
      amount = minutes,
      deadline = (now ?? DateTime.now()).add(Duration(minutes: minutes)),
      _episodesLeft = 0;

  SleepTimer.endOfEpisode()
    : mode = SleepMode.endOfEpisode,
      amount = 1,
      deadline = null,
      _episodesLeft = 1;

  /// This episode and the next `count - 1`.
  SleepTimer.episodes(int count)
    : mode = SleepMode.episodes,
      amount = math.max(1, count),
      deadline = null,
      _episodesLeft = math.max(1, count);

  static const minuteChoices = [5, 10, 15, 30, 45, 60, 90];
  static const episodeChoices = [2, 3, 4];

  final SleepMode mode;

  /// The minutes or the episode count the timer was set with.
  final int amount;

  /// For [SleepMode.minutes].
  final DateTime? deadline;
  int _episodesLeft;

  /// Whether this is the timer set with [mode] and [amount].
  bool matches(SleepMode other, [int? count]) => mode == other && (count == null || amount == count);

  /// Whether the minutes have run out.
  bool isDue(DateTime now) => deadline != null && !now.isBefore(deadline!);

  /// An episode played to its end: true when playback should stop now instead of going on to the next.
  bool episodeEnded() {
    if (deadline != null) return false;
    _episodesLeft -= 1;
    return _episodesLeft <= 0;
  }

  /// "12:04", "End of episode", "2 episodes".
  String label(DateTime now) {
    final end = deadline;
    if (end != null) {
      final ms = end.difference(now).inMilliseconds;
      final seconds = ms <= 0 ? 0 : (ms / 1000).ceil();
      return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    }
    return _episodesLeft <= 1 ? currentL10n().mediaEndOfEpisode : currentL10n().mediaEpisodesLeft(_episodesLeft);
  }
}

enum SleepMode { minutes, endOfEpisode, episodes }

/// An automatic skip that can be taken back for a few seconds.
/// Playback moved from source [from] to source [to] for [episode] (a label such as "E5").
class SourceFailover {
  const SourceFailover({required this.from, required this.to, required this.episode});
  final String from;
  final String to;
  final String episode;
}

class SkipUndo {
  const SkipUndo({required this.type, required this.fromMs, required this.segmentStartMs});

  final SkipType type;

  /// Where playback was when the skip jumped.
  final int fromMs;
  final int segmentStartMs;

  /// "Skipped intro".
  String get message => switch (type) {
    SkipType.op || SkipType.mixedOp => currentL10n().mediaSkippedIntro,
    SkipType.ed || SkipType.mixedEd => currentL10n().mediaSkippedOutro,
    SkipType.recap => currentL10n().mediaSkippedRecap,
  };
}

/// Where the OpenSubtitles list stands for the current episode.
enum OnlineSubtitlesState { idle, loading, loaded, unavailable }

/// When to fetch the next episode's streams ahead of time.
abstract final class PrefetchRule {
  static const fraction = 0.85;

  static bool shouldPrefetch({
    required int positionMs,
    required int durationMs,
    required bool fired,
    required bool hasNext,
  }) {
    if (fired || !hasNext || durationMs <= 0) return false;
    return positionMs >= durationMs * fraction;
  }
}

extension SkipTypeSpoken on SkipType {
  String get spokenName => switch (this) {
    SkipType.op || SkipType.mixedOp => 'opening',
    SkipType.ed || SkipType.mixedEd => 'ending',
    SkipType.recap => 'recap',
  };
}

// MARK: Gestures

/// The three tap zones across the video.
enum PlayerTapZone {
  left,
  center,
  right;

  /// The outer 35 % on each side seek; the middle toggles the controls.
  static PlayerTapZone zone({required double x, required double width}) {
    if (width <= 0) return center;
    final fraction = x / width;
    if (fraction < 0.35) return left;
    return fraction > 0.65 ? right : center;
  }
}

sealed class TapOutcome {
  const TapOutcome();
}

/// Centre tap: toggle the controls now.
class ToggleControls extends TapOutcome {
  const ToggleControls();
}

/// First tap on a side: toggle the controls unless another tap follows within the double-tap window.
class PendingSingle extends TapOutcome {
  const PendingSingle();
}

/// A streak on a side: the total seek so far, in seconds (negative backwards).
class SeekStreak extends TapOutcome {
  const SeekStreak(this.totalSeconds);
  final int totalSeconds;
}

/// Stacked double-tap seeking without the 300 ms single-tap delay in the middle: the centre acts at once, a side tap
/// waits briefly for a second one, and every further tap on that side while the streak lasts adds a step (-10, -20,
/// -30 ...). The seek itself is made once, after the last tap.
class DoubleTapSeekTracker {
  DoubleTapSeekTracker({required this.step});

  static const doubleTapWindow = Duration(milliseconds: 300);

  /// How long after a seek tap the next one still extends the streak.
  static const streakWindow = Duration(milliseconds: 700);

  int step;
  PlayerTapZone? _side;
  int _taps = 0;
  Duration _lastTap = const Duration(days: -1);

  PlayerTapZone? get side => _side;
  int get taps => _taps;
  Duration get lastTap => _lastTap;

  TapOutcome tap(PlayerTapZone zone, Duration at) {
    if (zone == PlayerTapZone.center) {
      reset();
      return const ToggleControls();
    }
    final elapsed = at - _lastTap;
    final window = _taps >= 2 ? streakWindow : doubleTapWindow;
    if (zone == _side && elapsed <= window) {
      _taps += 1;
      _lastTap = at;
      return SeekStreak(totalSeconds);
    }
    _side = zone;
    _taps = 1;
    _lastTap = at;
    return const PendingSingle();
  }

  /// Seconds for the streak so far: one step per tap after the first.
  int get totalSeconds {
    if (_taps < 2) return 0;
    final amount = (_taps - 1) * step;
    return _side == PlayerTapZone.left ? -amount : amount;
  }

  /// Whether a pending single tap made at [tapTime] is still alone at [time] (no second tap came).
  bool isAlone({required Duration tapTime, required Duration at}) =>
      _taps == 1 && _lastTap == tapTime && at - tapTime >= doubleTapWindow;

  void reset() {
    _side = null;
    _taps = 0;
    _lastTap = const Duration(days: -1);
  }
}

abstract final class PlayerGestureMath {
  /// A brightness or volume level after a vertical drag of [dy] points (down is positive) from [start]: three
  /// quarters of the height covers the whole range. [upper] is 2 when the volume can be boosted past 100%.
  static double level({required double start, required double dy, required double height, double upper = 1}) {
    if (height <= 0) return start;
    return (start - dy / (height * 0.75)).clamp(0.0, upper);
  }

  /// The scrub target after a horizontal drag of [dx] points: the full width covers two minutes (or the whole episode
  /// when it is shorter).
  static int scrubTarget({required int startMs, required double dx, required double width, required int durationMs}) {
    if (width <= 0) return startMs;
    final span = durationMs > 0 ? math.min(durationMs, 120000) : 120000;
    final target = startMs + (dx / width * span).truncate();
    final upper = durationMs > 0 ? durationMs : 1 << 62;
    return math.min(math.max(target, 0), upper);
  }

  static double clampZoom(double scale) => scale.clamp(1.0, 4.0);

  /// Where a pinch settles when it ends: a zoom under 1.08 snaps back to 1 (iOS `pinched(_:)`).
  static double settledZoom(double zoom) => zoom < 1.08 ? 1 : zoom;

  /// Which way a pan goes, once it has moved: mostly sideways scrubs, mostly up or down adjusts a level.
  static bool isHorizontal(double dx, double dy) => dx.abs() > dy.abs();

  /// "4:05", "12:34", "1:02:03".
  static String time(int ms) {
    final total = (ms < 0 ? 0 : ms) ~/ 1000;
    final hours = total ~/ 3600;
    final minutes = total % 3600 ~/ 60;
    final seconds = total % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:${two(minutes)}:${two(seconds)}' : '$minutes:${two(seconds)}';
  }

  /// "+10s", "-20s".
  static String seekLabel(int seconds) => seconds < 0 ? '−${-seconds}s' : '+${seconds}s';

  /// "1x", "1.25x", "0.5x".
  static String rate(double rate) {
    final value = (rate * 100).round() / 100;
    final text = value.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    return '$text×';
  }

  /// "24m", "1h 5m".
  static String runtime(int ms) {
    final minutes = (ms / 60000).round();
    if (minutes >= 60) {
      final m = minutes % 60;
      return m == 0 ? '${minutes ~/ 60}h' : '${minutes ~/ 60}h ${m}m';
    }
    return '${math.max(1, minutes)}m';
  }

  /// "12m left".
  static String left(int ms) => '${runtime(ms)} left';
}

// MARK: Tracks

/// An audio rendition of the current item.
class PlayerAudioOption {
  const PlayerAudioOption({required this.id, required this.name, this.language});

  /// The engine's track id.
  final String id;
  final String name;
  final String? language;

  @override
  bool operator ==(Object other) => other is PlayerAudioOption && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}

/// A quality the user can pick. [auto] lets the engine adapt.
class PlayerQuality {
  const PlayerQuality({required this.id, required this.label, required this.bandwidth, this.height, this.width});

  static const auto = PlayerQuality(id: 'auto', label: 'Auto', bandwidth: 0);

  final String id;
  final String label;
  final int bandwidth;
  final int? height;
  final int? width;

  bool get isAuto => id == auto.id;

  /// One quality per height (the highest bandwidth wins), highest first, after Auto.
  static List<PlayerQuality> options(HlsMaster playlist) {
    final best = <String, HlsVariant>{};
    for (final variant in playlist.variants) {
      final key = variant.qualityLabel;
      if ((best[key]?.bandwidth ?? -1) < variant.bandwidth) best[key] = variant;
    }
    final sorted = best.values.toList()
      ..sort((a, b) {
        final h = (b.height ?? 0).compareTo(a.height ?? 0);
        return h != 0 ? h : b.bandwidth.compareTo(a.bandwidth);
      });
    return [
      auto,
      for (final v in sorted)
        PlayerQuality(id: v.qualityLabel, label: v.qualityLabel, bandwidth: v.bandwidth, height: v.height, width: v.width),
    ];
  }

  @override
  bool operator ==(Object other) => other is PlayerQuality && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// What the player remembers per title: the subtitle language (or that subtitles were turned off) and the audio
/// rendition, so the next episode starts the same way.
class TitleTrackChoice {
  TitleTrackChoice({
    this.subtitleLang,
    this.subtitleLabel,
    this.subtitleOff = false,
    this.audioLang,
    this.audioName,
    this.kind,
  });

  String? subtitleLang;
  String? subtitleLabel;
  bool subtitleOff;
  String? audioLang;
  String? audioName;

  /// Sub or dub for the title: the show page, the source sheet and the player read and write this one value.
  StreamKind? kind;

  Map<String, Object?> toJson() => {
    if (subtitleLang != null) 'subtitleLang': subtitleLang,
    if (subtitleLabel != null) 'subtitleLabel': subtitleLabel,
    'subtitleOff': subtitleOff,
    if (audioLang != null) 'audioLang': audioLang,
    if (audioName != null) 'audioName': audioName,
    if (kind != null) 'kind': kind!.rawValue,
  };

  static TitleTrackChoice fromJson(Map<String, Object?> json) => TitleTrackChoice(
    subtitleLang: json['subtitleLang'] as String?,
    subtitleLabel: json['subtitleLabel'] as String?,
    subtitleOff: json['subtitleOff'] == true,
    audioLang: json['audioLang'] as String?,
    audioName: json['audioName'] as String?,
    kind: json['kind'] is String ? _kind(json['kind']! as String) : null,
  );

  static StreamKind? _kind(String raw) {
    final kind = StreamKind.parse(raw);
    return kind == StreamKind.unknown ? null : kind;
  }
}

/// Per-title track memory, keyed by the media row id (or the title for sessions without one). Persisted as one JSON
/// object through [read] and [write] (the `player_title_tracks` setting).
class TitleTrackMemory {
  TitleTrackMemory({required String Function() read, required this.write}) : _choices = _decode(read());

  final void Function(String) write;
  final Map<String, TitleTrackChoice> _choices;

  static String key({int? mediaId, required String title}) =>
      mediaId != null ? 'media-$mediaId' : 'title-${title.toLowerCase()}';

  TitleTrackChoice? choice(String key) => _choices[key];

  /// The title's Sub / Dub choice, null when it was never picked.
  StreamKind? kind(String key) => _choices[key]?.kind;

  /// Sets the title's Sub / Dub choice. A remembered audio track goes with a change, so the next episode doesn't
  /// switch back to the old language.
  void setKind(StreamKind kind, String key) {
    if (_choices[key]?.kind == kind) return;
    update(key, (choice) {
      choice.kind = kind;
      choice.audioName = null;
      choice.audioLang = null;
    });
  }

  void update(String key, void Function(TitleTrackChoice choice) change) {
    final choice = _choices[key] ?? TitleTrackChoice();
    change(choice);
    _choices[key] = choice;
    write(jsonEncode({for (final e in _choices.entries) e.key: e.value.toJson()}));
  }

  static Map<String, TitleTrackChoice> _decode(String raw) {
    if (raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final e in decoded.entries)
          if (e.value is Map) '${e.key}': TitleTrackChoice.fromJson(Map<String, Object?>.from(e.value as Map)),
      };
    } on FormatException {
      return {};
    }
  }
}

/// Which subtitle track a stream starts with.
sealed class SubtitlePick {
  const SubtitlePick();
}

class PickTrack extends SubtitlePick {
  const PickTrack(this.ref);
  final SubtitleRef ref;
}

/// The user turned subtitles off for this title.
class PickOff extends SubtitlePick {
  const PickOff();
}

/// Nothing fits (or a dub, which starts without subtitles).
class PickNone extends SubtitlePick {
  const PickNone();
}

/// Subtitle and audio selection: per-title memory first, then the ordered preferred languages.
abstract final class SubtitleSelection {
  /// URL scheme for subtitle tracks inside the stream (`embedded:3` is the engine's subtitle track 3).
  static const embeddedScheme = 'embedded:';

  static SubtitleRef embeddedRef({required String id, required String name, String? lang}) =>
      SubtitleRef(url: '$embeddedScheme$id', label: name, lang: lang, format: 'embedded');

  /// The engine track id of an embedded ref, null for any other.
  static String? embeddedId(SubtitleRef ref) =>
      ref.url.startsWith(embeddedScheme) ? ref.url.substring(embeddedScheme.length) : null;

  /// Whether a track is in [lang], by its code or, for sites that only label tracks, by its name.
  static bool matches(SubtitleRef ref, String lang) {
    if (MediaLanguage.matches(ref.lang, lang)) return true;
    final name = MediaLanguage.displayName(lang).toLowerCase();
    return ref.lang == null && ref.label.toLowerCase().startsWith(name);
  }

  /// The best track in [lang]: the one the source marks as default, else the first.
  static SubtitleRef? best(List<SubtitleRef> tracks, String lang) {
    final inLanguage = tracks.where((t) => matches(t, lang)).toList();
    for (final t in inLanguage) {
      if (t.isDefault == true) return t;
    }
    return inLanguage.isEmpty ? null : inLanguage.first;
  }

  /// The track to start with, and whether OpenSubtitles should be asked because the wanted language is missing.
  static ({SubtitlePick pick, bool wantsOnline}) pick({
    required List<SubtitleRef> tracks,
    required StreamKind kind,
    required TitleTrackChoice? memory,
    required List<String> preferred,
  }) {
    if (memory?.subtitleOff == true) return (pick: const PickOff(), wantsOnline: false);
    final lang = memory?.subtitleLang;
    if (lang != null) {
      SubtitleRef? sameLabel;
      for (final t in tracks) {
        if (t.label == memory?.subtitleLabel && matches(t, lang)) {
          sameLabel = t;
          break;
        }
      }
      final match = sameLabel ?? best(tracks, lang);
      if (match != null) return (pick: PickTrack(match), wantsOnline: false);
      return (pick: const PickNone(), wantsOnline: true);
    }
    // Dubs start without subtitles unless the title says otherwise.
    if (kind == StreamKind.dub) return (pick: const PickNone(), wantsOnline: false);
    for (final l in preferred) {
      final match = best(tracks, l);
      if (match != null) return (pick: PickTrack(match), wantsOnline: false);
    }
    SubtitleRef? fallback;
    for (final t in tracks) {
      if (t.isDefault == true) {
        fallback = t;
        break;
      }
    }
    fallback ??= tracks.isEmpty ? null : tracks.first;
    return (pick: fallback == null ? const PickNone() : PickTrack(fallback), wantsOnline: preferred.isNotEmpty);
  }

  /// The languages to look for online, the remembered one first.
  static List<String> onlineLanguages({required TitleTrackChoice? memory, required List<String> preferred}) {
    final result = <String>[];
    for (final lang in [if (memory?.subtitleLang != null) memory!.subtitleLang!, ...preferred]) {
      if (!result.any((r) => MediaLanguage.matches(r, lang))) result.add(lang);
    }
    return result;
  }

  /// The first online result in a wanted language, in the order of [languages].
  static SubtitleRef? bestOnline(List<SubtitleRef> results, List<String> languages) {
    for (final lang in languages) {
      for (final r in results) {
        if (matches(r, lang)) return r;
      }
    }
    return null;
  }

  /// The audio rendition to switch to, null to keep the stream's default: the remembered language, else for a dub
  /// preference the first rendition in a preferred subtitle language.
  static String? pickAudio(
    List<PlayerAudioOption> options, {
    required TitleTrackChoice? memory,
    required AudioWant preference,
    required List<String> preferred,
  }) {
    if (options.length <= 1) return null;
    final name = memory?.audioName;
    if (name != null) {
      for (final o in options) {
        if (o.name == name) return o.id;
      }
    }
    final lang = memory?.audioLang;
    if (lang != null) {
      for (final o in options) {
        if (MediaLanguage.matches(o.language, lang)) return o.id;
      }
    }
    if (preference != AudioWant.dub) return null;
    for (final l in preferred) {
      for (final o in options) {
        if (MediaLanguage.matches(o.language, l)) return o.id;
      }
    }
    return null;
  }
}

/// The audio a title starts with, as far as selection is concerned.
enum AudioWant { original, sub, dub }

/// Online results with the wanted languages first (in order), then the rest in their own order.
List<SubtitleRef> sortedOnlineSubtitles(List<SubtitleRef> results, List<String> languages) {
  int rank(SubtitleRef ref) {
    final i = languages.indexWhere((l) => SubtitleSelection.matches(ref, l));
    return i < 0 ? 1 << 30 : i;
  }

  final indexed = [for (var i = 0; i < results.length; i++) (i, results[i])];
  indexed.sort((a, b) {
    final r = rank(a.$2).compareTo(rank(b.$2));
    return r != 0 ? r : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

/// Two-tap sync: "Voice heard" when a line is spoken and "Subtitle seen" when its subtitle shows, in either order.
/// Each pair is a point for [SubtitleSync]; one pair fixes the delay, two pairs far enough apart fix the speed too.
class SubtitleSyncSession {
  /// Pairs closer than this only refine the delay.
  static const minimumSpanMs = 60000;

  int? _voiceMs;
  int? _subtitleMs;
  final List<({int cueMs, int tapMs})> _pairs = [];

  /// Which tap the session is waiting for, or null when it is idle.
  SyncMark? get waitingFor {
    if (_voiceMs == null && _subtitleMs == null) return null;
    if (_voiceMs == null) return SyncMark.voice;
    return SyncMark.subtitle;
  }

  /// Records a tap at the playback position; returns the new delay and skew once a pair is complete.
  ({int delayMs, double skew})? mark(SyncMark mark, {required int atMs, required int delayMs, required double skew}) {
    if (mark == SyncMark.voice) {
      _voiceMs = atMs;
    } else {
      _subtitleMs = atMs;
    }
    final voice = _voiceMs;
    final shown = _subtitleMs;
    if (voice == null || shown == null) return null;
    _voiceMs = null;
    _subtitleMs = null;
    // Where the line sits in the file: shown = cue x skew + delay.
    final cue = ((shown - delayMs) / (skew > 0 ? skew : 1)).round();
    _pairs.add((cueMs: cue, tapMs: voice));
    final first = _pairs.first;
    final last = _pairs.last;
    if ((last.cueMs - first.cueMs).abs() < minimumSpanMs) {
      return SubtitleSync.solve(cueAMs: cue, tapAMs: voice, cueBMs: cue, tapBMs: voice);
    }
    return SubtitleSync.solve(cueAMs: first.cueMs, tapAMs: first.tapMs, cueBMs: last.cueMs, tapBMs: last.tapMs);
  }

  void reset() {
    _voiceMs = null;
    _subtitleMs = null;
    _pairs.clear();
  }
}

enum SyncMark { voice, subtitle }
