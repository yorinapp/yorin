/// Discord Rich Presence's rules and events (MangaCore `DiscordPresence`, a port of `crates/yorin-presence`), and the
/// sink the readers and players feed (iOS `DiscordPresenceCenter.update` / `stop`). [DiscordPresence.activity] is pure:
/// it decides what, if anything, the profile shows. The fixture group `discordPresence` in
/// `contracts/fixtures/logic-cases.json` is what every platform passes.
///
/// Never in an activity: the source, add-on, server or file name. Only AniList and TMDB cover URLs leave the device.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'discord_center.dart';
import 'discord_settings.dart' show DiscordUnavailable;
import '../../../l10n/l10n.dart';

/// MangaCore `DiscordPresence.Kind`.
enum DiscordPresenceKind { episode, movie, manga, novel }

/// MangaCore `DiscordPresence.Playback`.
enum DiscordPlayback { playing, paused }

/// One moment of playback or reading, as the Continue on hooks see it (MangaCore `DiscordPresence.Event`).
class DiscordPresenceEvent {
  const DiscordPresenceEvent({
    required this.kind,
    required this.title,
    this.playback = DiscordPlayback.playing,
    this.season,
    this.episode,
    this.unitTitle,
    this.year,
    this.positionMs = 0,
    this.durationMs = 0,
    this.page,
    this.pageCount,
    this.percent,
    this.openedAtMs,
    this.cover,
    this.resolvedCover,
    this.anilistId,
    this.adult = false,
    this.incognito = false,
    this.friends = false,
  });

  /// A fixture's `event` object.
  factory DiscordPresenceEvent.fromJson(Map<String, Object?> json) => DiscordPresenceEvent(
    kind: DiscordPresenceKind.values.byName((json['kind'] as String?) ?? 'episode'),
    title: (json['title'] as String?) ?? '',
    playback: DiscordPlayback.values.byName((json['playback'] as String?) ?? 'playing'),
    season: (json['season'] as num?)?.toDouble(),
    episode: (json['episode'] as num?)?.toDouble(),
    unitTitle: json['unitTitle'] as String?,
    year: (json['year'] as num?)?.toInt(),
    positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
    durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
    page: (json['page'] as num?)?.toInt(),
    pageCount: (json['pageCount'] as num?)?.toInt(),
    percent: (json['percent'] as num?)?.toInt(),
    openedAtMs: (json['openedAtMs'] as num?)?.toInt(),
    cover: json['cover'] as String?,
    resolvedCover: json['resolvedCover'] as String?,
    anilistId: (json['anilistId'] as num?)?.toInt(),
    adult: (json['adult'] as bool?) ?? false,
    incognito: (json['incognito'] as bool?) ?? false,
    friends: (json['friends'] as bool?) ?? false,
  );

  final DiscordPresenceKind kind;
  final String title;
  final DiscordPlayback playback;

  /// Episodes: season and episode number (either may be missing). Manga and novels: [episode] is the chapter.
  final double? season;
  final double? episode;
  final String? unitTitle;
  final int? year;
  final int positionMs;
  final int durationMs;

  /// Manga: the 1-based page and the page count. Novels: [percent] 0-100.
  final int? page;
  final int? pageCount;
  final int? percent;

  /// When the reader opened (ms since the epoch).
  final int? openedAtMs;

  /// The cover URL the title has; used only when AniList or TMDB serves it.
  final String? cover;

  /// The AniList cover the sink resolved; used only when [cover] is not an AniList / TMDB URL.
  final String? resolvedCover;
  final int? anilistId;

  /// AniList `isAdult`, or an NSFW source.
  final bool adult;
  final bool incognito;

  /// Anything from Friends (either build).
  final bool friends;

  DiscordPresenceEvent copyWith({
    DiscordPlayback? playback,
    int? positionMs,
    int? durationMs,
    String? resolvedCover,
    bool? adult,
  }) => DiscordPresenceEvent(
    kind: kind,
    title: title,
    playback: playback ?? this.playback,
    season: season,
    episode: episode,
    unitTitle: unitTitle,
    year: year,
    positionMs: positionMs ?? this.positionMs,
    durationMs: durationMs ?? this.durationMs,
    page: page,
    pageCount: pageCount,
    percent: percent,
    openedAtMs: openedAtMs,
    cover: cover,
    resolvedCover: resolvedCover ?? this.resolvedCover,
    anilistId: anilistId,
    adult: adult ?? this.adult,
    incognito: incognito,
    friends: friends,
  );

  DiscordPresenceEvent withAniList(int? id) => DiscordPresenceEvent(
    kind: kind,
    title: title,
    playback: playback,
    season: season,
    episode: episode,
    unitTitle: unitTitle,
    year: year,
    positionMs: positionMs,
    durationMs: durationMs,
    page: page,
    pageCount: pageCount,
    percent: percent,
    openedAtMs: openedAtMs,
    cover: cover,
    resolvedCover: resolvedCover,
    anilistId: id,
    adult: adult,
    incognito: incognito,
    friends: friends,
  );

  @override
  bool operator ==(Object other) =>
      other is DiscordPresenceEvent &&
      other.kind == kind &&
      other.title == title &&
      other.playback == playback &&
      other.season == season &&
      other.episode == episode &&
      other.unitTitle == unitTitle &&
      other.year == year &&
      other.positionMs == positionMs &&
      other.durationMs == durationMs &&
      other.page == page &&
      other.pageCount == pageCount &&
      other.percent == percent &&
      other.openedAtMs == openedAtMs &&
      other.cover == cover &&
      other.resolvedCover == resolvedCover &&
      other.anilistId == anilistId &&
      other.adult == adult &&
      other.incognito == incognito &&
      other.friends == friends;

  @override
  int get hashCode => Object.hashAll([
    kind, title, playback, season, episode, unitTitle, year, positionMs, durationMs, page, pageCount, percent, //
    openedAtMs, cover, resolvedCover, anilistId, adult, incognito, friends,
  ]);

  /// MangaCore `DiscordPresence.looksAdult(genres:)`: a genre list (comma separated) with an adult genre.
  static bool looksAdult(String? genres) {
    if (genres == null) return false;
    const adult = {'hentai', 'adult', 'erotica', 'smut', '18+', 'pornographic', 'mature (18+)'};
    return genres.split(',').any((g) => adult.contains(g.trim().toLowerCase()));
  }
}

/// MangaCore `DiscordPresence.Settings`: the switches the rules read. [enabled] is on only with the switch on and an
/// account linked.
class DiscordPresenceSettings {
  const DiscordPresenceSettings({
    this.enabled = false,
    this.showTitles = true,
    this.showCovers = true,
    this.anilistButton = true,
    this.hideAdult = true,
    this.shareVideo = true,
    this.shareManga = true,
    this.shareBooks = true,
  });

  factory DiscordPresenceSettings.fromJson(Map<String, Object?> json) => DiscordPresenceSettings(
    enabled: (json['enabled'] as bool?) ?? false,
    showTitles: (json['showTitles'] as bool?) ?? true,
    showCovers: (json['showCovers'] as bool?) ?? true,
    anilistButton: (json['anilistButton'] as bool?) ?? true,
    hideAdult: (json['hideAdult'] as bool?) ?? true,
    shareVideo: (json['shareVideo'] as bool?) ?? true,
    shareManga: (json['shareManga'] as bool?) ?? true,
    shareBooks: (json['shareBooks'] as bool?) ?? true,
  );

  final bool enabled;
  final bool showTitles;
  final bool showCovers;
  final bool anilistButton;
  final bool hideAdult;
  final bool shareVideo;
  final bool shareManga;
  final bool shareBooks;
}

enum DiscordActivityType { playing, watching }

class DiscordButton {
  const DiscordButton(this.label, this.url);
  final String label;
  final String url;

  Map<String, Object?> toJson() => {'label': label, 'url': url};

  @override
  bool operator ==(Object other) => other is DiscordButton && other.label == label && other.url == url;

  @override
  int get hashCode => Object.hash(label, url);
}

/// What the profile shows (MangaCore `DiscordPresence.Activity`). [startMs] / [endMs] are milliseconds since the epoch.
class DiscordActivity {
  const DiscordActivity({
    required this.type,
    required this.details,
    required this.state,
    required this.startMs,
    required this.endMs,
    required this.largeImage,
    required this.largeText,
    required this.smallImage,
    required this.smallText,
    required this.buttons,
  });

  final DiscordActivityType type;
  final String details;
  final String? state;
  final int? startMs;
  final int? endMs;

  /// An `https` cover URL (AniList / TMDB) or the asset key `logo`.
  final String largeImage;

  /// Tooltip of the large image: "<title> · Yorin" (just "Yorin" while titles are hidden).
  final String largeText;
  final String smallImage;
  final String smallText;
  final List<DiscordButton> buttons;

  /// As the fixtures write it (nulls left out).
  Map<String, Object?> toJson() => {
    'type': type.name,
    'details': details,
    'state': ?state,
    'startMs': ?startMs,
    'endMs': ?endMs,
    'largeImage': largeImage,
    'largeText': largeText,
    'smallImage': smallImage,
    'smallText': smallText,
    'buttons': [for (final b in buttons) b.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is DiscordActivity &&
      other.type == type &&
      other.details == details &&
      other.state == state &&
      other.startMs == startMs &&
      other.endMs == endMs &&
      other.largeImage == largeImage &&
      other.largeText == largeText &&
      other.smallImage == smallImage &&
      other.smallText == smallText &&
      _sameButtons(other.buttons, buttons);

  static bool _sameButtons(List<DiscordButton> a, List<DiscordButton> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(type, details, state, startMs, endMs, largeImage, largeText, smallImage, smallText, buttons.length);
}

/// MangaCore `DiscordPresence`: the rules.
abstract final class DiscordPresence {
  /// The Discord application id (public).
  static const applicationId = '1577687117272711278';

  /// Discord rejects text over 128 characters.
  static const maxText = 128;
  static const assetIcon = 'yorin';
  static const assetLogo = 'logo';
  static const assetPaused = 'paused';
  static const brand = 'Yorin';
  static const iconText = 'Yorin · yorin.app';
  static const website = 'https://yorin.app';

  /// Hosts whose covers are public and carry no source: AniList and TMDB.
  static bool publicCover(String url) {
    const prefix = 'https://';
    if (!url.startsWith(prefix)) return false;
    final rest = url.substring(prefix.length);
    final end = rest.indexOf(RegExp('[/?#]'));
    final host = end < 0 ? rest : rest.substring(0, end);
    return !host.contains('@') && !host.contains(':') && const {'s4.anilist.co', 'img.anili.st', 'image.tmdb.org'}.contains(host);
  }

  /// What the profile shows for [event], or null for nothing (and the sink clears it). [now] is the wall clock in ms.
  /// The texts are in [l10n]'s language ([currentL10n] by default): Discord shows them to others as they are.
  static DiscordActivity? activity(
    DiscordPresenceEvent event,
    DiscordPresenceSettings settings, {
    required int now,
    L10n? l10n,
  }) {
    if (!settings.enabled || event.incognito || event.friends) return null;
    if (settings.hideAdult && event.adult) return null;
    final allowed = switch (event.kind) {
      DiscordPresenceKind.episode || DiscordPresenceKind.movie => settings.shareVideo,
      DiscordPresenceKind.manga => settings.shareManga,
      DiscordPresenceKind.novel => settings.shareBooks,
    };
    if (!allowed) return null;
    final s = l10n ?? currentL10n();
    final reading = event.kind == DiscordPresenceKind.manga || event.kind == DiscordPresenceKind.novel;
    final paused = event.playback == DiscordPlayback.paused;
    final title = event.title.trim();
    final titled = settings.showTitles && title.isNotEmpty;

    String details;
    String? state;
    if (titled) {
      state = switch (event.kind) {
        DiscordPresenceKind.episode => _episodeLine(event),
        DiscordPresenceKind.movie => event.year?.toString(),
        DiscordPresenceKind.manga || DiscordPresenceKind.novel => _chapterLine(event, s),
      };
      details = reading ? s.settingsDiscordPresenceReading(title) : title;
    } else {
      details = switch (event.kind) {
        DiscordPresenceKind.episode => s.settingsDiscordPresenceWatchingAnime,
        DiscordPresenceKind.movie => s.settingsDiscordPresenceWatchingMovie,
        DiscordPresenceKind.manga => s.settingsDiscordPresenceReadingManga,
        DiscordPresenceKind.novel => s.settingsDiscordPresenceReadingBook,
      };
    }
    if (paused && !reading) state = state == null ? s.settingsDiscordPresencePaused : '${s.settingsDiscordPresencePaused} · $state';

    int? start;
    int? end;
    if (reading) {
      start = event.openedAtMs;
    } else if (!paused) {
      final duration = event.durationMs < 0 ? 0 : event.durationMs;
      final positive = event.positionMs < 0 ? 0 : event.positionMs;
      final position = duration > 0 && positive > duration ? duration : positive;
      start = now - position;
      end = duration > 0 ? now - position + duration : null;
    }

    String? cover;
    for (final candidate in [event.cover, event.resolvedCover]) {
      if (candidate != null && titled && settings.showCovers && publicCover(candidate)) {
        cover = candidate;
        break;
      }
    }
    final buttons = [DiscordButton(s.settingsDiscordPresenceGetYorin, website)];
    final id = event.anilistId;
    if (id != null && id > 0 && titled && settings.anilistButton) {
      buttons.add(
        DiscordButton(s.settingsDiscordPresenceViewOnAniList, 'https://anilist.co/${event.kind == DiscordPresenceKind.manga ? 'manga' : 'anime'}/$id'),
      );
    }
    // The tooltip keeps its " · Yorin" tail: cut the title, not the brand.
    final largeText = titled ? '${trim(title, to: maxText - ' · '.runes.length - brand.runes.length)} · $brand' : brand;
    final smallPaused = paused && !reading;
    return DiscordActivity(
      type: reading ? DiscordActivityType.playing : DiscordActivityType.watching,
      details: trim(details),
      state: state == null ? null : trim(state),
      startMs: start,
      endMs: end,
      largeImage: cover ?? assetLogo,
      largeText: largeText,
      smallImage: smallPaused ? assetPaused : assetIcon,
      smallText: smallPaused ? s.settingsDiscordPresencePaused : iconText,
      buttons: buttons,
    );
  }

  /// Cuts [text] to [to] Unicode scalars, the last one an ellipsis.
  static String trim(String text, {int to = maxText}) {
    final trimmed = text.trim();
    final scalars = trimmed.runes.toList();
    if (scalars.length <= to) return trimmed;
    return '${String.fromCharCodes(scalars.take(to - 1)).trim()}…';
  }

  static String _number(double n) => n.truncateToDouble() == n ? n.toInt().toString() : n.toString();

  static String? _nonEmpty(String? s) {
    final t = s?.trim();
    return t == null || t.isEmpty ? null : t;
  }

  static String? _episodeLine(DiscordPresenceEvent e) {
    final parts = [
      if (e.season case final s? when s >= 0) 'S${_number(s)}',
      if (e.episode case final n? when n >= 0) 'E${_number(n)}',
    ];
    final head = parts.join(' · ');
    final name = _nonEmpty(e.unitTitle);
    if (head.isEmpty) return name;
    return name == null ? head : '$head: $name';
  }

  static String? _chapterLine(DiscordPresenceEvent e, L10n s) {
    final name = _nonEmpty(e.unitTitle);
    final n = e.episode;
    final chapter = n != null && n >= 0 ? s.settingsDiscordPresenceChapter(_number(n)) : name;
    String? tail;
    if (e.kind == DiscordPresenceKind.manga) {
      final p = (e.page ?? 0) > 0 ? e.page : null;
      final c = (e.pageCount ?? 0) > 0 ? e.pageCount : null;
      tail = p == null ? null : (c == null ? s.settingsDiscordPresencePage(p) : s.settingsDiscordPresencePageOf(p, c));
    } else {
      tail = e.percent == null ? null : '${e.percent!.clamp(0, 100)}%';
    }
    if (chapter != null && tail != null) return '$chapter · $tail';
    return chapter ?? tail;
  }
}

/// iOS `DiscordPresenceCenter`: shares an event (debounced while pages turn) and clears it.
abstract class DiscordPresenceSink {
  /// The Discord switch is on and an account is linked (`DiscordPresenceCenter.enabled`).
  bool get enabled;
  void update(DiscordPresenceEvent event, {bool debounced = false});
  void stop();
}

/// The presence sink: the Discord centre in a build with the Social SDK, else null (nothing is shared).
final discordPresenceSinkProvider = Provider<DiscordPresenceSink?>(
  (ref) => ref.watch(discordCenterProvider) is DiscordUnavailable ? null : ref.read(discordCenterProvider.notifier),
);
