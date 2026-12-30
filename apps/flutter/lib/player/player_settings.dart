/// The player's settings (iOS `PlayerSettings`): Settings > Watching and the in-player panel. Same UserDefaults keys
/// as iOS (`player_*`), so a value means the same after a restore. Backed by the app's [SettingsStore]; without a
/// store (tests, the debug launcher) the values live in memory.
library;

import 'dart:async';
import 'dart:ui' show Color, FontWeight;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/settings/setting_keys.dart';
import '../data/settings/setting_value.dart';
import '../data/settings/settings_providers.dart';
import '../data/settings/settings_store.dart';
import '../domain/media/media_models.dart';
import '../domain/media/skip_logic.dart';
import '../domain/media/subtitle_files.dart';
import '../domain/media/watch_progress.dart';
import '../l10n/l10n.dart';

/// What happens at an opening, ending or recap: nothing, a "Skip ..." button, or a skip on its own.
enum SkipMode {
  off(0, 'Off'),
  button(1, 'Button'),
  auto(2, 'Auto');

  const SkipMode(this.code, this.englishTitle);
  final int code;
  final String englishTitle;

  String get title => switch (this) {
        off => currentL10n().commonOff,
        button => currentL10n().mediaSkipModeButton,
        auto => currentL10n().mediaSkipModeAuto,
      };

  static SkipMode? fromCode(int? code) {
    for (final m in values) {
      if (m.code == code) return m;
    }
    return null;
  }
}

/// Streaming over a cellular (or otherwise expensive) connection.
enum CellularPolicy {
  ask(0, 'Ask'),
  always(1, 'Always'),
  never(2, 'Never');

  const CellularPolicy(this.code, this.englishTitle);
  final int code;
  final String englishTitle;

  String get title => switch (this) {
        ask => currentL10n().mediaAsk,
        always => currentL10n().mediaAlways,
        never => currentL10n().mediaNever,
      };

  static CellularPolicy? fromCode(int? code) {
    for (final m in values) {
      if (m.code == code) return m;
    }
    return null;
  }
}

/// What happens with a saved position when an episode opens.
enum ResumeBehavior {
  /// Jump there, with a "Start over" pill for a few seconds.
  automatic(0, 'Resume where you left off'),

  /// Always start from the beginning.
  never(1, 'Always start over');

  const ResumeBehavior(this.code, this.englishTitle);
  final int code;
  final String englishTitle;

  String get title => switch (this) {
        automatic => currentL10n().mediaResumeWhereLeft,
        never => currentL10n().mediaAlwaysStartOver,
      };

  static ResumeBehavior? fromCode(int? code) {
    for (final m in values) {
      if (m.code == code) return m;
    }
    return null;
  }
}

/// The audio a title starts with: subtitled original, dubbed, or whatever the source lists first.
enum AudioPreference {
  original(0, 'Original', null),
  sub(1, 'Sub', StreamKind.sub),
  dub(2, 'Dub', StreamKind.dub);

  const AudioPreference(this.code, this.englishTitle, this.kind);
  final int code;
  final String englishTitle;

  String get title => switch (this) {
        original => currentL10n().mediaAudioOriginal,
        sub => currentL10n().mediaSub,
        dub => currentL10n().mediaDub,
      };
  final StreamKind? kind;

  static AudioPreference ofKind(StreamKind? kind) => switch (kind) {
    StreamKind.sub => sub,
    StreamKind.dub => dub,
    _ => original,
  };
}

/// Settings › Watching › Player engine (iOS `PlayerEnginePreference`, stored as `player_engine`).
enum PlayerEnginePreference {
  /// AVPlayer for HLS and MP4; mpv for MKV, WebM, styled subtitles and whatever AVPlayer can't open.
  automatic(0, 'Automatic'),
  avPlayer(1, 'Always AVPlayer'),
  mpv(2, 'Always mpv');

  const PlayerEnginePreference(this.rawValue, this.englishTitle);
  final int rawValue;
  final String englishTitle;

  String get title => switch (this) {
        automatic => currentL10n().mediaEngineAutomatic,
        avPlayer => currentL10n().mediaEngineAvPlayer,
        mpv => currentL10n().mediaEngineMpv,
      };

  /// Whether MKV streams count as playable (the ranker, the stream pickers and downloads).
  bool get supportsMkv => this != avPlayer;

  /// The Player section's footer for this choice (iOS `WatchingSettingsView.engineFooter`).
  String get footer => switch (this) {
    automatic => currentL10n().mediaEngineFooterAutomatic,
    avPlayer => currentL10n().mediaEngineFooterAvPlayer,
    mpv => currentL10n().mediaEngineFooterMpv,
  };

  static PlayerEnginePreference fromStored(int raw) =>
      values.firstWhere((e) => e.rawValue == raw, orElse: () => automatic);
}

/// How the video fills the screen. Pinch zoom works on top of it.
enum VideoFit {
  fit(0, 'Fit'),
  fill(1, 'Fill'),
  stretch(2, 'Stretch');

  const VideoFit(this.code, this.englishTitle);
  final int code;
  final String englishTitle;

  String get title => switch (this) {
        fit => currentL10n().mediaFitFit,
        fill => currentL10n().mediaFitFill,
        stretch => currentL10n().mediaFitStretch,
      };

  VideoFit get next => values[(index + 1) % values.length];

  static VideoFit? fromCode(int? code) {
    for (final m in values) {
      if (m.code == code) return m;
    }
    return null;
  }
}

/// The edge drawn around subtitle letters.
enum SubtitleEdge {
  none(0, 'None'),
  soft(1, 'Soft'),
  outline(2, 'Outline'),
  shadow(3, 'Shadow');

  const SubtitleEdge(this.code, this.englishTitle);
  final int code;
  final String englishTitle;

  String get title => switch (this) {
        none => currentL10n().mediaEdgeNone,
        soft => currentL10n().mediaEdgeSoft,
        outline => currentL10n().mediaEdgeOutline,
        shadow => currentL10n().mediaEdgeShadow,
      };

  static SubtitleEdge? fromCode(int? code) {
    for (final m in values) {
      if (m.code == code) return m;
    }
    return null;
  }
}

enum SubtitleWeight {
  regular(0, 'Regular', FontWeight.w400),
  medium(1, 'Medium', FontWeight.w500),
  semibold(2, 'Semibold', FontWeight.w600),
  bold(3, 'Bold', FontWeight.w700),
  heavy(4, 'Heavy', FontWeight.w800);

  const SubtitleWeight(this.code, this.englishTitle, this.font);
  final int code;
  final String englishTitle;

  String get title => switch (this) {
        regular => currentL10n().mediaWeightRegular,
        medium => currentL10n().mediaWeightMedium,
        semibold => currentL10n().mediaWeightSemibold,
        bold => currentL10n().mediaWeightBold,
        heavy => currentL10n().mediaWeightHeavy,
      };
  final FontWeight font;

  static SubtitleWeight? fromCode(int? code) {
    for (final m in values) {
      if (m.code == code) return m;
    }
    return null;
  }
}

/// Subtitle text colours offered in the style sheet.
enum SubtitleColor {
  white(0, 'White', Color(0xFFFFFFFF)),
  yellow(1, 'Yellow', Color(0xFFFFEB4D)),
  cyan(2, 'Cyan', Color(0xFF73EBFF)),
  green(3, 'Green', Color(0xFF8CFF8C)),
  pink(4, 'Pink', Color(0xFFFF99D9)),
  gray(5, 'Gray', Color(0xFFCCCCCC));

  const SubtitleColor(this.code, this.englishTitle, this.color);
  final int code;
  final String englishTitle;

  String get title => switch (this) {
        white => currentL10n().mediaColorWhite,
        yellow => currentL10n().mediaColorYellow,
        cyan => currentL10n().mediaColorCyan,
        green => currentL10n().mediaColorGreen,
        pink => currentL10n().mediaColorPink,
        gray => currentL10n().mediaColorGray,
      };
  final Color color;

  static SubtitleColor? fromCode(int? code) {
    for (final m in values) {
      if (m.code == code) return m;
    }
    return null;
  }
}

/// Everything the subtitle renderer needs from the settings, so the overlay and the style preview draw alike.
@immutable
class SubtitleStyle {
  const SubtitleStyle({
    this.size = 20,
    this.weight = SubtitleWeight.semibold,
    this.color = SubtitleColor.white,
    this.backgroundOpacity = 0,
    this.edge = SubtitleEdge.outline,
    this.verticalOffset = 0.04,
  });

  final double size;
  final SubtitleWeight weight;
  final SubtitleColor color;

  /// 0 (no box) ... 1 (solid black box).
  final double backgroundOpacity;
  final SubtitleEdge edge;

  /// Distance of the bottom lines from the bottom edge, as a fraction of the height (0 ... 0.4).
  final double verticalOffset;

  @override
  bool operator ==(Object other) =>
      other is SubtitleStyle &&
      other.size == size &&
      other.weight == weight &&
      other.color == color &&
      other.backgroundOpacity == backgroundOpacity &&
      other.edge == edge &&
      other.verticalOffset == verticalOffset;

  @override
  int get hashCode => Object.hash(size, weight, color, backgroundOpacity, edge, verticalOffset);
}

/// The settings' keys: iOS `PlayerSettings.Keys`. None of them is in a backup's synced set.
abstract final class PlayerSettingKeys {
  static const doubleTapStep = IntKey('player_double_tap_step', SettingKind.int, 10, synced: false);
  static const autoplay = BoolKey('player_autoplay', SettingKind.bool, true, synced: false);
  static const skipFiller = BoolKey('player_skip_filler', SettingKind.bool, false, synced: false);
  static const autoSkipOpening = BoolKey('player_auto_skip_op', SettingKind.bool, false, synced: false);
  static const autoSkipEnding = BoolKey('player_auto_skip_ed', SettingKind.bool, false, synced: false);
  static const autoSkipRecap = BoolKey('player_auto_skip_recap', SettingKind.bool, false, synced: false);
  static const skipIntro = IntKey('player_skip_intro_mode', SettingKind.int, -1, synced: false);
  static const skipOutro = IntKey('player_skip_outro_mode', SettingKind.int, -1, synced: false);
  static const skipRecap = IntKey('player_skip_recap_mode', SettingKind.int, -1, synced: false);
  static const resume = IntKey('player_resume', SettingKind.int, 0, synced: false);
  static const defaultQuality = IntKey('player_default_quality', SettingKind.int, 0, synced: false);
  static const defaultQualityCellular = IntKey('player_default_quality_cellular', SettingKind.int, 0, synced: false);
  static const cellularPolicy = IntKey('player_cellular_policy', SettingKind.int, 0, synced: false);
  /// Settings › Watching › Start in full screen (iOS `player_start_fullscreen`); off by default.
  static const startInFullScreen = BoolKey('player_start_fullscreen', SettingKind.bool, false, synced: false);
  static const autoPip = BoolKey('player_auto_pip', SettingKind.bool, true, synced: false);
  /// Android: sound goes on when the app is left without Picture in Picture (Android `pref_player_background_play`).
  static const backgroundPlay = BoolKey('player_background_play', SettingKind.bool, false, synced: false);
  static const volumeBoost = BoolKey('player_volume_boost', SettingKind.bool, true, synced: false);
  static const engine = IntKey('player_engine', SettingKind.int, 0, synced: false);
  static const preferredKind = StringKey('player_preferred_kind', SettingKind.string, '', synced: false);
  static const subtitleLanguages = StringsKey('player_subtitle_languages', SettingKind.strings, [], synced: false);
  static const onlineSubtitlesAuto = BoolKey('player_online_subtitles_auto', SettingKind.bool, true, synced: false);
  static const subtitleSize = DoubleKey('player_subtitle_size', SettingKind.double, 20, synced: false);
  static const subtitleWeight = IntKey('player_subtitle_weight', SettingKind.int, 2, synced: false);
  static const subtitleColor = IntKey('player_subtitle_color', SettingKind.int, 0, synced: false);
  static const subtitleBackgroundOpacity = DoubleKey(
    'player_subtitle_background_opacity',
    SettingKind.double,
    0,
    synced: false,
  );
  static const subtitleEdge = IntKey('player_subtitle_edge', SettingKind.int, 2, synced: false);
  static const subtitlePosition = DoubleKey('player_subtitle_position', SettingKind.double, 0.04, synced: false);
  static const watchedThreshold = DoubleKey(
    'player_watched_threshold',
    SettingKind.double,
    WatchProgressPolicy.defaultWatchedThreshold,
    synced: false,
  );
  static const fit = IntKey('player_fit', SettingKind.int, 0, synced: false);

  /// Per-title track memory (`TitleTrackMemory`): a JSON object under one key, as on iOS.
  static const titleTracks = StringKey('player_title_tracks', SettingKind.string, '', synced: false);

  /// The stream label each title last played on (`StreamMemory`).
  static const streamMemory = StringKey('player_stream_memory', SettingKind.string, '', synced: false);

  /// What the stream each title last played on was (provider, P2P or not, quality), JSON (iOS
  /// `media_stream_trait_memory`).
  static const streamTraitMemory = StringKey('media_stream_trait_memory', SettingKind.string, '', synced: false);
}

/// The player's settings. A [ChangeNotifier]: panels rebuild when a value changes.
class PlayerSettings extends ChangeNotifier {
  /// [store] null keeps everything in memory.
  PlayerSettings([SettingsStore? store, List<String> deviceLanguages = const ['en']])
    : _store = store,
      _deviceLanguages = deviceLanguages {
    _subscription = store?.changes.listen((name) {
      if (name.startsWith('player_')) notifyListeners();
    });
  }

  static const doubleTapSteps = [5, 10, 15, 30];
  static const qualityChoices = <int?>[null, 1080, 720, 480, 360];
  static const watchedThresholds = [0.75, 0.85, 0.9];

  final SettingsStore? _store;
  final List<String> _deviceLanguages;
  final Map<String, Object> _memory = {};
  StreamSubscription<String>? _subscription;

  T _get<T extends Object>(SettingKey<T> key) {
    final store = _store;
    if (store != null) return store.get(key);
    return key.cast(_memory[key.name]) ?? key.defaultValue;
  }

  bool _isSet(SettingKey<Object> key) => _store != null ? _store.isSet(key) : _memory.containsKey(key.name);

  void _set<T extends Object>(SettingKey<T> key, T value) {
    final store = _store;
    if (store != null) {
      store.set(key, value);
    } else {
      _memory[key.name] = value;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  // MARK: Gestures

  /// Seconds per double tap on the sides (5, 10, 15, 30).
  int get doubleTapStep {
    final step = _get(PlayerSettingKeys.doubleTapStep);
    return doubleTapSteps.contains(step) ? step : 10;
  }

  set doubleTapStep(int value) => _set(PlayerSettingKeys.doubleTapStep, value);

  /// The right-side swipe can take the volume above 100% (up to 200%) where the stream allows it.
  bool get volumeBoost => _get(PlayerSettingKeys.volumeBoost);
  set volumeBoost(bool value) => _set(PlayerSettingKeys.volumeBoost, value);

  /// Settings › Watching › Player engine.
  PlayerEnginePreference get engine => PlayerEnginePreference.fromStored(_get(PlayerSettingKeys.engine));
  set engine(PlayerEnginePreference value) => _set(PlayerSettingKeys.engine, value.rawValue);

  // MARK: Playback

  bool get autoplay => _get(PlayerSettingKeys.autoplay);
  set autoplay(bool value) => _set(PlayerSettingKeys.autoplay, value);

  bool get skipFillerOnAutoplay => _get(PlayerSettingKeys.skipFiller);
  set skipFillerOnAutoplay(bool value) => _set(PlayerSettingKeys.skipFiller, value);

  /// The stored mode, else the batch 1 auto-skip switch (on = Auto, off = Button).
  SkipMode _skipMode(IntKey key, BoolKey legacy) {
    final stored = SkipMode.fromCode(_get(key));
    if (stored != null && _isSet(key)) return stored;
    return _get(legacy) ? SkipMode.auto : SkipMode.button;
  }

  SkipMode get skipIntro => _skipMode(PlayerSettingKeys.skipIntro, PlayerSettingKeys.autoSkipOpening);
  set skipIntro(SkipMode mode) => _set(PlayerSettingKeys.skipIntro, mode.code);

  SkipMode get skipOutro => _skipMode(PlayerSettingKeys.skipOutro, PlayerSettingKeys.autoSkipEnding);
  set skipOutro(SkipMode mode) => _set(PlayerSettingKeys.skipOutro, mode.code);

  SkipMode get skipRecap => _skipMode(PlayerSettingKeys.skipRecap, PlayerSettingKeys.autoSkipRecap);
  set skipRecap(SkipMode mode) => _set(PlayerSettingKeys.skipRecap, mode.code);

  SkipMode skipModeFor(SkipType type) => switch (type) {
    SkipType.op || SkipType.mixedOp => skipIntro,
    SkipType.ed || SkipType.mixedEd => skipOutro,
    SkipType.recap => skipRecap,
  };

  /// The segments set to skip on their own.
  SkipToggles get skipToggles => SkipToggles(
    op: skipIntro == SkipMode.auto,
    ed: skipOutro == SkipMode.auto,
    recap: skipRecap == SkipMode.auto,
  );

  ResumeBehavior get resume => ResumeBehavior.fromCode(_get(PlayerSettingKeys.resume)) ?? ResumeBehavior.automatic;
  set resume(ResumeBehavior value) => _set(PlayerSettingKeys.resume, value.code);

  /// Preferred height (720, 1080 ...) on Wi-Fi, null for Auto.
  int? get defaultQuality {
    final value = _get(PlayerSettingKeys.defaultQuality);
    return value > 0 ? value : null;
  }

  set defaultQuality(int? value) => _set(PlayerSettingKeys.defaultQuality, value ?? 0);

  int? get defaultQualityCellular {
    final value = _get(PlayerSettingKeys.defaultQualityCellular);
    return value > 0 ? value : null;
  }

  set defaultQualityCellular(int? value) => _set(PlayerSettingKeys.defaultQualityCellular, value ?? 0);

  int? defaultQualityFor({required bool cellular}) => cellular ? defaultQualityCellular : defaultQuality;

  CellularPolicy get cellularPolicy =>
      CellularPolicy.fromCode(_get(PlayerSettingKeys.cellularPolicy)) ?? CellularPolicy.ask;
  set cellularPolicy(CellularPolicy value) => _set(PlayerSettingKeys.cellularPolicy, value.code);

  /// Picture in Picture starts on its own when the app goes to the background during playback.
  bool get startInFullScreen => _get(PlayerSettingKeys.startInFullScreen);
  set startInFullScreen(bool value) => _set(PlayerSettingKeys.startInFullScreen, value);

  bool get backgroundPlay => _get(PlayerSettingKeys.backgroundPlay);
  set backgroundPlay(bool value) => _set(PlayerSettingKeys.backgroundPlay, value);

  bool get autoPip => _get(PlayerSettingKeys.autoPip);
  set autoPip(bool value) => _set(PlayerSettingKeys.autoPip, value);

  /// Sub or dub first, null for whatever the source lists first.
  StreamKind? get preferredKind {
    final raw = _get(PlayerSettingKeys.preferredKind);
    if (raw.isEmpty) return null;
    final kind = StreamKind.parse(raw);
    return kind == StreamKind.unknown ? null : kind;
  }

  set preferredKind(StreamKind? value) => _set(PlayerSettingKeys.preferredKind, value?.rawValue ?? '');

  AudioPreference get audioPreference => AudioPreference.ofKind(preferredKind);
  set audioPreference(AudioPreference value) => preferredKind = value.kind;

  /// Subtitle languages in order of preference (ISO codes); the first one a title has is picked.
  List<String> get subtitleLanguages {
    if (_isSet(PlayerSettingKeys.subtitleLanguages)) return _get(PlayerSettingKeys.subtitleLanguages);
    return SubtitleLanguages.defaults(_deviceLanguages);
  }

  set subtitleLanguages(List<String> value) => _set(PlayerSettingKeys.subtitleLanguages, List.unmodifiable(value));

  /// The viewer saved a list (the default only filters online results).
  bool get subtitleLanguagesChosen => _isSet(PlayerSettingKeys.subtitleLanguages);

  /// Looks on OpenSubtitles when the source has no subtitles in a preferred language (needs an IMDb id).
  bool get onlineSubtitlesAuto => _get(PlayerSettingKeys.onlineSubtitlesAuto);
  set onlineSubtitlesAuto(bool value) => _set(PlayerSettingKeys.onlineSubtitlesAuto, value);

  // MARK: Subtitle style

  double get subtitleSize {
    final value = _get(PlayerSettingKeys.subtitleSize);
    return value > 0 ? value : const SubtitleStyle().size;
  }

  set subtitleSize(double value) => _set(PlayerSettingKeys.subtitleSize, value);

  SubtitleWeight get subtitleWeight =>
      SubtitleWeight.fromCode(_get(PlayerSettingKeys.subtitleWeight)) ?? SubtitleWeight.semibold;
  set subtitleWeight(SubtitleWeight value) => _set(PlayerSettingKeys.subtitleWeight, value.code);

  SubtitleColor get subtitleColor =>
      SubtitleColor.fromCode(_get(PlayerSettingKeys.subtitleColor)) ?? SubtitleColor.white;
  set subtitleColor(SubtitleColor value) => _set(PlayerSettingKeys.subtitleColor, value.code);

  double get subtitleBackgroundOpacity => _get(PlayerSettingKeys.subtitleBackgroundOpacity).clamp(0.0, 1.0);
  set subtitleBackgroundOpacity(double value) => _set(PlayerSettingKeys.subtitleBackgroundOpacity, value);

  SubtitleEdge get subtitleEdge =>
      SubtitleEdge.fromCode(_get(PlayerSettingKeys.subtitleEdge)) ?? SubtitleEdge.outline;
  set subtitleEdge(SubtitleEdge value) => _set(PlayerSettingKeys.subtitleEdge, value.code);

  /// 0 ... 0.4 of the height between the bottom lines and the bottom edge.
  double get subtitlePosition => _get(PlayerSettingKeys.subtitlePosition).clamp(0.0, 0.4);
  set subtitlePosition(double value) => _set(PlayerSettingKeys.subtitlePosition, value);

  SubtitleStyle get subtitleStyle => SubtitleStyle(
    size: subtitleSize,
    weight: subtitleWeight,
    color: subtitleColor,
    backgroundOpacity: subtitleBackgroundOpacity,
    edge: subtitleEdge,
    verticalOffset: subtitlePosition,
  );

  void resetSubtitleStyle() {
    const style = SubtitleStyle();
    subtitleSize = style.size;
    subtitleWeight = style.weight;
    subtitleColor = style.color;
    subtitleBackgroundOpacity = style.backgroundOpacity;
    subtitleEdge = style.edge;
    subtitlePosition = style.verticalOffset;
  }

  // MARK: Misc

  /// Watched at this fraction of the runtime (0.75, 0.85, 0.9).
  double get watchedThreshold {
    final value = _get(PlayerSettingKeys.watchedThreshold);
    return value > 0 ? value : WatchProgressPolicy.defaultWatchedThreshold;
  }

  set watchedThreshold(double value) => _set(PlayerSettingKeys.watchedThreshold, value);

  VideoFit get fit => VideoFit.fromCode(_get(PlayerSettingKeys.fit)) ?? VideoFit.fit;
  set fit(VideoFit value) => _set(PlayerSettingKeys.fit, value.code);

  String get streamMemoryRaw => _get(PlayerSettingKeys.streamMemory);
  set streamMemoryRaw(String value) {
    final store = _store;
    if (store != null) {
      store.set(PlayerSettingKeys.streamMemory, value);
    } else {
      _memory[PlayerSettingKeys.streamMemory.name] = value;
    }
  }

  String get streamTraitMemoryRaw => _get(PlayerSettingKeys.streamTraitMemory);
  set streamTraitMemoryRaw(String value) {
    final store = _store;
    if (store != null) {
      store.set(PlayerSettingKeys.streamTraitMemory, value);
    } else {
      _memory[PlayerSettingKeys.streamTraitMemory.name] = value;
    }
  }

  /// The raw per-title track memory JSON (`TitleTrackMemory` reads and writes it).
  String get titleTracksJson => _get(PlayerSettingKeys.titleTracks);
  set titleTracksJson(String value) {
    final store = _store;
    if (store != null) {
      store.set(PlayerSettingKeys.titleTracks, value);
    } else {
      _memory[PlayerSettingKeys.titleTracks.name] = value;
    }
  }
}

/// The player's settings for the running app: over the open [SettingsStore] once it is open.
final playerSettingsProvider = Provider<PlayerSettings>((ref) {
  final store = ref.watch(settingsStoreProvider).value;
  final settings = PlayerSettings(store);
  ref.onDispose(settings.dispose);
  return settings;
});
