/// What the player needs from the device that no Dart code can do: keeping the screen awake, brightness and volume,
/// Picture in Picture, background audio with lock-screen controls, the network type and a file picker. Each is an
/// interface with a safe default here; the integrator overrides [playerPlatformProvider] with plugin-backed
/// implementations (package names are in each interface's doc and in the report's wiring).
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Keeps the screen on while a video plays. Plugin: `wakelock_plus` (`WakelockPlus.toggle(enable: on)`).
abstract interface class KeepAwake {
  Future<void> set(bool on);
}

/// The screen brightness (0 ... 1) and the system volume (0 ... 1) the swipe gestures and the keyboard change.
/// Plugins: `screen_brightness` (`ScreenBrightness.instance.application` / `setApplicationScreenBrightness` /
/// `resetApplicationScreenBrightness`) and `volume_controller` (`VolumeController.instance`).
abstract interface class LevelControls {
  Future<double> brightness();

  Future<void> setBrightness(double value);

  /// Gives the brightness back to the system setting (on close).
  Future<void> resetBrightness();

  Future<double> volume();

  Future<void> setVolume(double value);
}

/// What the lock screen, the notification and headphone buttons can ask.
enum PlayerRemoteCommand { play, pause, toggle, next, previous, seekForward, seekBack }

/// Now Playing info and background audio. Plugin: `audio_service` (a handler whose `play`/`pause`/`skipToNext`/
/// `skipToPrevious`/`seek` call [commands]; its `mediaItem` and `playbackState` are set from [update]); on iOS the
/// `UIBackgroundModes: audio` entry in Info.plist and an audio session in `playback` mode.
abstract interface class BackgroundPlayback {
  Future<void> start();

  Future<void> update({
    required String title,
    String? subtitle,
    String? artworkUrl,
    required Duration duration,
    required Duration position,
    required bool playing,
    required double rate,
  });

  Stream<PlayerRemoteCommand> get commands;

  Future<void> stop();
}

/// Picture in Picture. Plugins: `floating` (Android: `Floating().enable(...)`, `pipStatus`) and, on iOS, AVPlayer's
/// PiP through `video_player` (docs/flutter-rewrite.md section 4) or a small Swift method channel over
/// `AVPictureInPictureController`.
abstract interface class PictureInPicture {
  Future<bool> isAvailable();

  /// Enters PiP at the video's aspect ratio. [url], [headers] and [positionMs] describe what is playing, for hosts
  /// (iOS) that cannot lift libmpv's frames into a PiP window and so open the same stream in an AVPlayer at the
  /// position; Android ignores them.
  Future<bool> enter({required double aspectRatio, String? url, Map<String, String> headers = const {}, int positionMs = 0});

  /// Enters PiP by itself when the app goes to the background (Settings > Watching > Picture in Picture).
  Future<void> setAutomatic(bool on, {required double aspectRatio});

  /// True while the player shows in the PiP window.
  Stream<bool> get active;
}

/// Whether the connection is cellular or otherwise expensive. Plugin: `connectivity_plus`
/// (`Connectivity().checkConnectivity()` contains `ConnectivityResult.mobile`).
abstract interface class NetworkPath {
  Future<bool> isExpensive();
}

/// A picked subtitle file. Plugin: `file_picker` (`FilePicker.platform.pickFiles(type: FileType.custom,
/// allowedExtensions: SubtitleFiles.extensions, withData: true)`).
class PickedFile {
  const PickedFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

abstract interface class FilePickerPort {
  Future<PickedFile?> pickSubtitleFile();
}

/// The window: turns the device for full screen and hides the system bars.
abstract interface class PlayerWindow {
  /// Landscape and immersive, or back to the app's own orientations.
  Future<void> setFullScreen(bool full);

  /// Both orientations allowed, system bars shown (the player closed).
  Future<void> restore();
}

/// Opens a URL in another app (VLC, Infuse, Outplayer); true when something opened it.
abstract interface class ExternalLauncher {
  Future<bool> open(Uri url);
}

/// Everything the player asks of the device, in one object.
class PlayerPlatform {
  const PlayerPlatform({
    required this.keepAwake,
    required this.levels,
    required this.background,
    required this.pip,
    required this.network,
    required this.files,
    required this.window,
    required this.launcher,
  });

  /// Defaults that work without plugins: orientation through [SystemChrome] and URL launching through
  /// `url_launcher` are real; brightness and volume are remembered in memory (so the HUD still works); the rest do
  /// nothing.
  factory PlayerPlatform.basic() => PlayerPlatform(
    keepAwake: const _NoKeepAwake(),
    levels: MemoryLevelControls(),
    background: const _NoBackground(),
    pip: const _NoPip(),
    network: const _UnmeteredNetwork(),
    files: const _NoFilePicker(),
    window: const SystemChromeWindow(),
    launcher: const UrlLauncherPort(),
  );

  final KeepAwake keepAwake;
  final LevelControls levels;
  final BackgroundPlayback background;
  final PictureInPicture pip;
  final NetworkPath network;
  final FilePickerPort files;
  final PlayerWindow window;
  final ExternalLauncher launcher;

  PlayerPlatform copyWith({
    KeepAwake? keepAwake,
    LevelControls? levels,
    BackgroundPlayback? background,
    PictureInPicture? pip,
    NetworkPath? network,
    FilePickerPort? files,
    PlayerWindow? window,
    ExternalLauncher? launcher,
  }) => PlayerPlatform(
    keepAwake: keepAwake ?? this.keepAwake,
    levels: levels ?? this.levels,
    background: background ?? this.background,
    pip: pip ?? this.pip,
    network: network ?? this.network,
    files: files ?? this.files,
    window: window ?? this.window,
    launcher: launcher ?? this.launcher,
  );
}

/// The player's device services. Override with plugin-backed ports in bootstrap.
final playerPlatformProvider = Provider<PlayerPlatform>((ref) => PlayerPlatform.basic());

class _NoKeepAwake implements KeepAwake {
  const _NoKeepAwake();

  @override
  Future<void> set(bool on) async {}
}

/// Brightness and volume held in memory: the gestures and keys work, nothing reaches the device.
class MemoryLevelControls implements LevelControls {
  MemoryLevelControls({double initialBrightness = 0.5, double initialVolume = 1})
    : _brightness = initialBrightness,
      _volume = initialVolume;

  double _brightness;
  double _volume;

  @override
  Future<double> brightness() async => _brightness;

  @override
  Future<void> setBrightness(double value) async => _brightness = value.clamp(0.0, 1.0);

  @override
  Future<void> resetBrightness() async {}

  @override
  Future<double> volume() async => _volume;

  @override
  Future<void> setVolume(double value) async => _volume = value.clamp(0.0, 1.0);
}

class _NoBackground implements BackgroundPlayback {
  const _NoBackground();

  @override
  Future<void> start() async {}

  @override
  Future<void> update({
    required String title,
    String? subtitle,
    String? artworkUrl,
    required Duration duration,
    required Duration position,
    required bool playing,
    required double rate,
  }) async {}

  @override
  Stream<PlayerRemoteCommand> get commands => const Stream.empty();

  @override
  Future<void> stop() async {}
}

class _NoPip implements PictureInPicture {
  const _NoPip();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<bool> enter({required double aspectRatio, String? url, Map<String, String> headers = const {}, int positionMs = 0}) async => false;

  @override
  Future<void> setAutomatic(bool on, {required double aspectRatio}) async {}

  @override
  Stream<bool> get active => const Stream.empty();
}

class _UnmeteredNetwork implements NetworkPath {
  const _UnmeteredNetwork();

  @override
  Future<bool> isExpensive() async => false;
}

class _NoFilePicker implements FilePickerPort {
  const _NoFilePicker();

  @override
  Future<PickedFile?> pickSubtitleFile() async => null;
}

/// Full screen through [SystemChrome]: landscape and immersive, then back.
class SystemChromeWindow implements PlayerWindow {
  const SystemChromeWindow();

  @override
  Future<void> setFullScreen(bool full) async {
    if (full) {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  @override
  Future<void> restore() async {
    await SystemChrome.setPreferredOrientations(const []);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }
}

class UrlLauncherPort implements ExternalLauncher {
  const UrlLauncherPort();

  @override
  Future<bool> open(Uri url) async {
    try {
      return await launchUrl(url, mode: LaunchMode.externalApplication);
    } on Object {
      return false;
    }
  }
}
