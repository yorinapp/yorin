/// Small player and Continue watching rules (ports of `MediaCore/PlayerFullScreenPolicy.swift` and
/// `MediaCore/ContinueWatchingHides.swift`).
library;

/// Full screen orientation the player asks for.
enum PlayerOrientation { portrait, landscape }

/// What opening an episode does about full screen (Settings › Watching › Start in full screen).
enum PlayerOpening {
  /// The portrait watch page: the setting is off, or the window is already wide.
  watchPage,

  /// A phone turns sideways (the full screen button's rotation).
  rotate,

  /// An iPad fills the window it is in with the video, without turning.
  fillWindow,
}

/// The physical way the device is held.
enum DeviceOrientation { portrait, portraitUpsideDown, landscape, flat }

/// The player's full screen button: which way to turn the window and when the forced orientation lets go.
abstract final class PlayerFullScreenPolicy {
  /// How a player opens. With the setting off it always opens on the watch page; on, a phone turns to landscape and an
  /// iPad fills its window (a window already wider than tall is full screen as it is). The next episode by autoplay
  /// reuses the open player, so it keeps whatever state the viewer is in; leaving full screen shows the watch page.
  static PlayerOpening opening({required bool startInFullScreen, required bool phone, required bool windowIsLandscape}) {
    if (!startInFullScreen) return PlayerOpening.watchPage;
    if (windowIsLandscape) return PlayerOpening.watchPage;
    return phone ? PlayerOpening.rotate : PlayerOpening.fillWindow;
  }

  /// Full screen asks for landscape, leaving it for portrait.
  static PlayerOrientation target({required bool enteringFullScreen}) =>
      enteringFullScreen ? PlayerOrientation.landscape : PlayerOrientation.portrait;

  /// The forced orientation lets go once the device is physically held that way, so turning it by hand works
  /// again afterwards. With the rotation lock on the device keeps reporting portrait: full screen stays.
  static bool releases(PlayerOrientation target, DeviceOrientation device) => switch (target) {
    PlayerOrientation.landscape => device == DeviceOrientation.landscape,
    PlayerOrientation.portrait => device == DeviceOrientation.portrait,
  };

  /// A landscape window, or full screen asked for in a window that couldn't turn.
  static bool isFullScreen({required double width, required double height, required bool forced}) =>
      width > height || forced;

  /// What the back (chevron) button does: in full screen on a phone, or in a window filled by full screen, it
  /// leaves full screen for the portrait watch page; otherwise it closes the player.
  static bool backExitsFullScreen({required bool fullScreen, required bool phone, required bool fillsWindow}) =>
      fillsWindow || (fullScreen && phone);

  /// Whether full screen has to fill the window instead of rotating it.
  static bool fillsWindow({required bool rotationRefused, required bool windowIsLandscape}) =>
      rotationRefused && !windowIsLandscape;
}

/// Titles removed from Continue watching with the X. Removing hides the title only there (history, progress and
/// the library keep everything) and remembers when; watching it again after that brings it back.
class ContinueWatchingHides {
  ContinueWatchingHides([Map<int, int>? hiddenAt]) : _hiddenAt = {...?hiddenAt};

  /// At most this many are kept; the oldest go first.
  static const limit = 500;

  final Map<int, int> _hiddenAt;

  /// Media id → when it was hidden (ms since 1970).
  Map<int, int> get hiddenAt => Map.unmodifiable(_hiddenAt);

  void hide(int mediaId, int atMs) {
    _hiddenAt[mediaId] = atMs;
    if (_hiddenAt.length > limit) {
      final oldest = _hiddenAt.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
      for (final e in oldest.take(_hiddenAt.length - limit)) {
        _hiddenAt.remove(e.key);
      }
    }
  }

  void unhide(int mediaId) => _hiddenAt.remove(mediaId);

  /// Hidden unless it was watched after being hidden.
  bool isHidden(int mediaId, {required int lastWatched}) {
    final at = _hiddenAt[mediaId];
    return at != null && lastWatched <= at;
  }

  /// The items still shown, in order.
  List<Item> visible<Item>(List<Item> items, int Function(Item) mediaId, int Function(Item) lastWatched) {
    if (_hiddenAt.isEmpty) return items;
    return items.where((i) => !isHidden(mediaId(i), lastWatched: lastWatched(i))).toList();
  }

  /// Drops hides that no longer hide anything (the title was watched again).
  void prune(Map<int, int> lastWatched) {
    _hiddenAt.removeWhere((id, at) {
      final watched = lastWatched[id];
      return watched != null && watched > at;
    });
  }

  Map<String, Object?> toJson() => {
    'hiddenAt': {for (final e in _hiddenAt.entries) '${e.key}': e.value},
  };

  static ContinueWatchingHides fromJson(Map<String, Object?> json) {
    final raw = json['hiddenAt'];
    final map = <int, int>{};
    if (raw is Map) {
      raw.forEach((k, v) {
        final id = int.tryParse('$k');
        if (id != null && v is num) map[id] = v.toInt();
      });
    }
    return ContinueWatchingHides(map);
  }
}
