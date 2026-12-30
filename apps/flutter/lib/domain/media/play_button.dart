/// The player's centre button and what pressing Play does (ports of `MediaCore/PlayButtonLogic.swift` and
/// `MediaCore/PlayPress.swift`).
library;

import 'media_models.dart';
import 'stream_provider.dart';
import '../../l10n/l10n.dart';

/// What the player's centre button shows. The spinner is for "you asked to play and it is coming": a paused player
/// (or one whose playback nobody asked for yet) always shows Play, whatever the engine is still loading.
abstract final class PlayButtonLogic {
  /// - `playRequested`: the viewer (or autoplay) wants playback; false once they paused.
  /// - `opening`: streams are being resolved or a stream is opening.
  /// - `buffering`: the engine is waiting for data while asked to play.
  /// - `finished`: the episode ended or nothing could play.
  static bool showsSpinner({
    required bool playRequested,
    required bool opening,
    required bool buffering,
    required bool finished,
  }) {
    if (!playRequested || finished) return false;
    return opening || buffering;
  }

  /// mpv's buffering: waiting for the cache, or the first seek of a file, and only while not paused.
  static bool mpvBuffering({
    required bool loaded,
    required bool paused,
    required bool pausedForCache,
    required bool seeking,
    required bool restarted,
  }) {
    if (!loaded || paused) return false;
    return pausedForCache || (seeking && !restarted);
  }
}

/// Settings → Watching → "When I press Play". Stored as an int under `player_play_press`, written only when the
/// viewer picks a value. A missing value reads as Continue with last source; 1 is Play the best stream; 0 (only an
/// explicit pick of the old "Ask where to watch" wrote it) is Always ask.
enum PlayPressBehavior {
  /// Play starts the episode from the source this title last played on; Where to watch when there is none, when it
  /// doesn't have the episode or when it fails to start.
  lastSource(2),

  /// Play opens Where to watch (Play best match and Continue with … at its top).
  ask(0),

  /// Play starts the best stream at once.
  best(1);

  const PlayPressBehavior(this.rawValue);
  final int rawValue;

  /// A missing setting reads as Continue with last source.
  static const defaultValue = PlayPressBehavior.lastSource;

  /// The stored value; a missing or unknown value falls back to the default.
  static PlayPressBehavior fromStored(int? stored) {
    for (final b in values) {
      if (b.rawValue == stored) return b;
    }
    return defaultValue;
  }

  String get title => switch (this) {
    PlayPressBehavior.lastSource => currentL10n().corePlayLastSource,
    PlayPressBehavior.ask => currentL10n().corePlayAsk,
    PlayPressBehavior.best => currentL10n().corePlayBest,
  };

  String get detail => switch (this) {
    PlayPressBehavior.lastSource => currentL10n().corePlayLastSourceDetail,
    PlayPressBehavior.ask => currentL10n().corePlayAskDetail,
    PlayPressBehavior.best => currentL10n().corePlayBestDetail,
  };
}

/// What pressing Play (on a title page, a Continue watching card or Recents) does.
sealed class PlayPressAction {
  const PlayPressAction();
}

/// Open Where to watch, with an optional short note on top ("Seeder doesn't have this episode").
final class PlayPressAsk extends PlayPressAction {
  const PlayPressAsk([this.note]);
  final String? note;

  @override
  bool operator ==(Object other) => other is PlayPressAsk && other.note == note;

  @override
  int get hashCode => Object.hash('ask', note);
}

/// Start the episode from this source (its best stream), without a sheet.
final class PlayPressPlayFrom extends PlayPressAction {
  const PlayPressPlayFrom(this.source);
  final String source;

  @override
  bool operator ==(Object other) => other is PlayPressPlayFrom && other.source == source;

  @override
  int get hashCode => Object.hash('playFrom', source);
}

/// Start the best stream from every source.
final class PlayPressPlayBest extends PlayPressAction {
  const PlayPressPlayBest();

  @override
  bool operator ==(Object other) => other is PlayPressPlayBest;

  @override
  int get hashCode => 'playBest'.hashCode;
}

/// How the remembered source's lookup resolved.
sealed class PlayPressResolution {
  const PlayPressResolution();
}

/// The source's own streams, in the order given (best first).
final class PlayPressResolvedPlay extends PlayPressResolution {
  const PlayPressResolvedPlay(this.streams);
  final List<MediaStream> streams;
}

final class PlayPressResolvedAsk extends PlayPressResolution {
  const PlayPressResolvedAsk(this.note);
  final String note;
}

abstract final class PlayPress {
  /// The first decision, before any streams are known. `secondary` is the long press (Choose source): always
  /// Where to watch. [watchingFrom] is the one source the title page's "Watching from" names (null for All sources,
  /// the Stremio add-ons as a group, or no choice): Play then starts that source whatever [behavior] says.
  static PlayPressAction decide(
    PlayPressBehavior behavior, {
    String? remembered,
    bool secondary = false,
    String? watchingFrom,
  }) {
    if (secondary) return const PlayPressAsk();
    if (watchingFrom != null && watchingFrom.trim().isNotEmpty) return PlayPressPlayFrom(watchingFrom);
    switch (behavior) {
      case PlayPressBehavior.ask:
        return const PlayPressAsk();
      case PlayPressBehavior.best:
        return const PlayPressPlayBest();
      case PlayPressBehavior.lastSource:
        if (remembered == null || remembered.isEmpty) return const PlayPressAsk();
        return PlayPressPlayFrom(remembered);
    }
  }

  /// The remembered source's streams for the episode play when there are any; otherwise Where to watch opens with
  /// a note. Never another source's streams. Its P2P torrents ("Seeder · P2P") are its streams too.
  static PlayPressResolution resolve(List<MediaStream> streams, String source) {
    final own = streams.where((s) => StreamProvider.matches(s.label, source)).toList();
    return own.isEmpty ? PlayPressResolvedAsk(missingNote(source)) : PlayPressResolvedPlay(own);
  }

  static String missingNote(String source) => "$source doesn't have this episode";

  static String failedNote(String source) => "$source couldn't play it";

  /// The source a title last played on: the stream label the player remembered when playback started, else the
  /// add-on picked for it in Where to watch.
  static String? rememberedSource({String? played, String? picked}) {
    for (final s in [played, picked]) {
      if (s != null && s.isNotEmpty) return s;
    }
    return null;
  }
}

/// Plugin streams (Nuvio, SkyStream) are never the automatic first pick while an add-on, source or server has a
/// stream: they rank after them for autoplay and for Best match, in both Play modes. They stay selectable.
abstract final class PluginStreamOrder {
  /// The streams with the plugins' after everyone else's, each part in its own order.
  static List<MediaStream> pluginsLast(List<MediaStream> streams, Set<String> plugins) =>
      pluginsLastBy(streams, plugins, (s) => s.label);

  /// The same for anything with a provider name (the picker's rows).
  static List<Item> pluginsLastBy<Item>(List<Item> items, Set<String> plugins, String? Function(Item) name) {
    if (plugins.isEmpty) return items;
    final others = <Item>[];
    final last = <Item>[];
    for (final item in items) {
      final label = name(item);
      if (label != null && plugins.contains(label)) {
        last.add(item);
      } else {
        others.add(item);
      }
    }
    return [...others, ...last];
  }

  /// Whether Play keeps waiting before starting: only plugin streams are there so far while an add-on (or
  /// source, server) is still searching.
  static bool waitsForOthers({
    required List<MediaStream> playable,
    required Set<String> plugins,
    required bool othersSearching,
  }) {
    if (!othersSearching) return false;
    return !playable.any((s) => !(s.label != null && plugins.contains(s.label)));
  }
}
