/// Channel-backed implementations of the player's Picture in Picture and background-audio ports, for hosts that
/// install the small native side described below. Without it (a missing plugin, a desktop build) every call falls
/// back quietly: PiP reports "not available" and the lock screen stays empty, so nothing breaks.
///
/// ## Native contract (for the integrator)
///
/// Channel `yorin/player_pip` (MethodChannel, both directions):
/// * Dart to native `isAvailable` -> bool. Android: `packageManager.hasSystemFeature(FEATURE_PICTURE_IN_PICTURE)`
///   and API 26+. iOS: `AVPictureInPictureController.isPictureInPictureSupported()`.
/// * `enter {aspectRatio: double, url: String?, headers: {String: String}, positionMs: int}` -> bool. Android:
///   `enterPictureInPictureMode(PictureInPictureParams.Builder().setAspectRatio(Rational(w, h)).build())` (clamp the
///   ratio to 0.4184 ... 2.39; url, headers and positionMs are unused, the Flutter view itself shrinks). iOS: libmpv's
///   frames cannot go into a PiP window, so the host opens `url` (with `headers`) in an `AVPlayer` seeked to
///   `positionMs`, puts it in an `AVPlayerLayer` and starts an `AVPictureInPictureController`; it answers false when
///   AVPlayer cannot open the stream (an MKV, say) so the button simply does nothing. The complete Swift is in the
///   build report (`YorinPipPlugin`).
/// * `setAutomatic {on: bool, aspectRatio: double}` -> void. Android 12+: `setAutoEnterEnabled(on)` plus
///   `setAspectRatio` in `setPictureInPictureParams`; below 12 remember the flag and call `enter` from
///   `onUserLeaveHint`. iOS: `canStartPictureInPictureAutomaticallyFromInline = on`.
/// * native to Dart `changed {active: bool, handOff: bool?, positionMs: int?}` from `onPictureInPictureModeChanged`
///   (Android) or `pictureInPictureControllerDidStart/DidStop` (iOS). On iOS `handOff: true` accompanies
///   `active: true` (the AVPlayer owns playback now, so Dart pauses mpv) and `positionMs` accompanies
///   `active: false` (where the AVPlayer stopped, so Dart seeks mpv there and resumes when the window was restored
///   to the app).
///
/// Android also needs `android:supportsPictureInPicture="true"`, `android:resizeableActivity="true"` and
/// `android:configChanges="...smallestScreenSize|screenLayout|orientation|screenSize"` on `MainActivity`.
/// iOS: AVPictureInPictureController needs an AVPlayerLayer or a sample-buffer layer, which libmpv does not give.
/// The host therefore either feeds mpv's frames to an `AVSampleBufferDisplayLayer`
/// (`AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer:playbackDelegate:)`, iOS 15+) or, as
/// docs/flutter-rewrite.md section 4 plans, opens the same URL in an `AVPlayer` at the current position when PiP
/// starts, hands the position back through `changed {active:false, positionMs: int}` and pauses mpv meanwhile. The
/// contract above is the same for both. Also `UIBackgroundModes` = `audio` in Info.plist.
///
/// Channel `yorin/player_background` (MethodChannel):
/// * `start` (audio session `.playback`, create the Android `MediaSession` plus a foreground
///   `mediaPlayback` service with a media-style notification) and `stop` (release both).
/// * `update {title, subtitle, artworkUrl, durationMs, positionMs, playing, rate}`: set `MPNowPlayingInfoCenter`
///   (title, artist = subtitle, artwork, `MPNowPlayingInfoPropertyElapsedPlaybackTime`, `PlaybackRate` =
///   `playing ? rate : 0`) on iOS; set `MediaMetadata` and `PlaybackState` (position, speed) on Android.
/// * native to Dart `command {name}` with name one of `play pause toggle next previous seekForward seekBack`
///   (iOS `MPRemoteCommandCenter`, Android `MediaSession.Callback`; seek commands skip by 10 s in Dart).
/// * `seekTo {positionMs}` from the lock-screen scrubber arrives as native to Dart `seek {positionMs}`.
///
/// Android needs `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK` and `POST_NOTIFICATIONS`; the plugin
/// `audio_service` can stand in for the whole `yorin/player_background` side (its handler maps 1:1 onto these calls).
library;

import 'dart:async';

import 'package:flutter/services.dart';

import 'player_platform.dart';

/// Background audio and now-playing metadata over the `yorin/player_background` channel.
class ChannelBackgroundPlayback implements BackgroundPlayback {
  ChannelBackgroundPlayback({MethodChannel? channel}) : _channel = channel ?? const MethodChannel(channelName) {
    _channel.setMethodCallHandler(_onCall);
  }

  static const channelName = 'yorin/player_background';

  final MethodChannel _channel;
  final _commands = StreamController<PlayerRemoteCommand>.broadcast();
  final _seeks = StreamController<Duration>.broadcast();
  bool _started = false;

  /// The lock-screen scrubber: absolute positions to seek to.
  Stream<Duration> get seeks => _seeks.stream;

  @override
  Stream<PlayerRemoteCommand> get commands => _commands.stream;

  Future<dynamic> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'command':
        final name = (call.arguments as Map?)?['name'] as String?;
        final command = parseCommand(name);
        if (command != null) _commands.add(command);
      case 'seek':
        final ms = ((call.arguments as Map?)?['positionMs'] as num?)?.toInt();
        if (ms != null) _seeks.add(Duration(milliseconds: ms));
    }
    return null;
  }

  /// Maps the native command name; null for one this app does not know.
  static PlayerRemoteCommand? parseCommand(String? name) {
    for (final c in PlayerRemoteCommand.values) {
      if (c.name == name) return c;
    }
    return null;
  }

  @override
  Future<void> start() async {
    if (_started) return;
    _started = true;
    await _invoke('start');
  }

  @override
  Future<void> update({
    required String title,
    String? subtitle,
    String? artworkUrl,
    required Duration duration,
    required Duration position,
    required bool playing,
    required double rate,
  }) async {
    if (!_started) return;
    await _invoke('update', {
      'title': title,
      'subtitle': subtitle,
      'artworkUrl': artworkUrl,
      'durationMs': duration.inMilliseconds,
      'positionMs': position.inMilliseconds,
      'playing': playing,
      'rate': rate,
    });
  }

  @override
  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    await _invoke('stop');
  }

  Future<void> _invoke(String method, [Object? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // No native side on this host.
    } on PlatformException {
      // The notification or audio session was refused; playback itself is unaffected.
    }
  }
}

/// Picture in Picture over the `yorin/player_pip` channel.
class ChannelPictureInPicture implements PictureInPicture {
  ChannelPictureInPicture({MethodChannel? channel}) : _channel = channel ?? const MethodChannel(channelName) {
    _channel.setMethodCallHandler(_onCall);
  }

  static const channelName = 'yorin/player_pip';

  final MethodChannel _channel;
  final _active = StreamController<bool>.broadcast();
  bool? _available;

  /// The position (iOS AVPlayer hand-back) the native side reports when PiP stops, or null.
  Duration? lastHandBack;

  /// True while a native AVPlayer owns playback (iOS): mpv stays paused until PiP stops.
  bool handedOff = false;

  @override
  Stream<bool> get active => _active.stream;

  Future<dynamic> _onCall(MethodCall call) async {
    if (call.method == 'changed') {
      final args = call.arguments as Map?;
      final ms = (args?['positionMs'] as num?)?.toInt();
      final active = args?['active'] == true;
      lastHandBack = ms == null ? null : Duration(milliseconds: ms);
      handedOff = active && args?['handOff'] == true;
      _active.add(active);
    }
    return null;
  }

  @override
  Future<bool> isAvailable() async => _available ??= await _bool('isAvailable');

  @override
  Future<bool> enter({
    required double aspectRatio,
    String? url,
    Map<String, String> headers = const {},
    int positionMs = 0,
  }) async {
    if (!await isAvailable()) return false;
    return _bool('enter', {
      'aspectRatio': clampAspect(aspectRatio),
      'url': url,
      'headers': headers,
      'positionMs': positionMs,
    });
  }

  @override
  Future<void> setAutomatic(bool on, {required double aspectRatio}) async {
    try {
      await _channel.invokeMethod<void>('setAutomatic', {'on': on, 'aspectRatio': clampAspect(aspectRatio)});
    } on MissingPluginException {
      // No native side.
    } on PlatformException {
      // Not supported on this OS version.
    }
  }

  /// Android refuses ratios outside 0.4184 ... 2.39 (Rational 100:239 and 239:100).
  static double clampAspect(double value) {
    if (!value.isFinite || value <= 0) return 16 / 9;
    return value.clamp(100 / 239, 2.39);
  }

  Future<bool> _bool(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
