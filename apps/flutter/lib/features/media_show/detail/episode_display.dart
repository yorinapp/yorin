/// How a title's episode list is shown, and the resume rule (ports of `EpisodeDisplay` and
/// `MediaPlaybackBuilder.resumeEpisode`).
library;

import '../../../data/db/media_records.dart';
import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/setting_value.dart';
import '../../../data/settings/settings_store.dart';
import '../../../l10n/l10n.dart';

/// One row of the episode list: the record with the title and still the page settled on.
class ShowEpisode {
  const ShowEpisode({
    required this.record,
    required this.title,
    this.still,
    required this.durationMs,
    this.airDate,
    this.rating,
  });

  final MediaEpisodeRecord record;
  final String title;
  final String? still;
  final int durationMs;
  final DateTime? airDate;
  final double? rating;

  int get id => record.id ?? 0;

  double get progress =>
      durationMs > 0 && !record.seen ? (record.positionMs / durationMs).clamp(0, 1).toDouble() : 0;

  String get numberLabel => episodeNumberLabel(record);

  String get heading => title.isEmpty || isGenericTitle(title) ? numberLabel : '$numberLabel · $title';

  static final _generic = RegExp(r'^(episode|ep\.?|e)\s*\d+(\.\d+)?$', caseSensitive: false);

  /// "Episode 5" and the like: a title that says nothing the number doesn't.
  static bool isGenericTitle(String title) => _generic.hasMatch(title.trim());

  /// "E5", "S2 E5", "E5.5".
  static String episodeNumberLabel(MediaEpisodeRecord e) {
    final n = e.episodeNumber == e.episodeNumber.roundToDouble() ? '${e.episodeNumber.toInt()}' : '${e.episodeNumber}';
    return e.seasonNumber > 0 ? 'S${e.seasonNumber.toInt()} E$n' : 'E$n';
  }
}

String episodeNumberLabel(MediaEpisodeRecord e) => ShowEpisode.episodeNumberLabel(e);

bool isGenericTitle(String title) => ShowEpisode.isGenericTitle(title);

class EpisodeDisplay {
  const EpisodeDisplay({
    this.descending = false,
    this.grid = false,
    this.showAirDates = false,
    this.showRatings = true,
    this.hideWatched = false,
    this.hideFiller = false,
  });

  final bool descending;
  final bool grid;
  final bool showAirDates;
  final bool showRatings;
  final bool hideWatched;
  final bool hideFiller;

  EpisodeDisplay copyWith({
    bool? descending,
    bool? grid,
    bool? showAirDates,
    bool? showRatings,
    bool? hideWatched,
    bool? hideFiller,
  }) =>
      EpisodeDisplay(
        descending: descending ?? this.descending,
        grid: grid ?? this.grid,
        showAirDates: showAirDates ?? this.showAirDates,
        showRatings: showRatings ?? this.showRatings,
        hideWatched: hideWatched ?? this.hideWatched,
        hideFiller: hideFiller ?? this.hideFiller,
      );

  String get encoded => [
        ('d', descending), ('g', grid), ('a', showAirDates), ('r', showRatings), ('w', hideWatched), ('f', hideFiller), //
      ].map((e) => '${e.$1}=${e.$2 ? 1 : 0}').join(';');

  static EpisodeDisplay? decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final values = <String, bool>{};
    for (final part in raw.split(';')) {
      final pieces = part.split('=');
      if (pieces.first.isEmpty) continue;
      values[pieces.first] = pieces.length > 1 && pieces[1] == '1';
    }
    const d = EpisodeDisplay();
    return EpisodeDisplay(
      descending: values['d'] ?? d.descending,
      grid: values['g'] ?? d.grid,
      showAirDates: values['a'] ?? d.showAirDates,
      showRatings: values['r'] ?? d.showRatings,
      hideWatched: values['w'] ?? d.hideWatched,
      hideFiller: values['f'] ?? d.hideFiller,
    );
  }

  @override
  bool operator ==(Object other) => other is EpisodeDisplay && other.encoded == encoded;

  @override
  int get hashCode => encoded.hashCode;

  /// The rows after the hide switches and the search text, in season and number order (reversed when descending).
  List<ShowEpisode> apply(List<ShowEpisode> rows, String query) {
    final needle = query.trim();
    final number = _number(needle);
    final filtered = [
      for (final row in rows)
        if (!(hideWatched && row.record.seen) &&
            !(hideFiller && row.record.filler) &&
            (needle.isEmpty ||
                (number != null && row.record.episodeNumber == number) ||
                row.title.toLowerCase().contains(needle.toLowerCase())))
          row,
    ]..sort((a, b) {
        final season = (a.record.seasonNumber < 0 ? 0 : a.record.seasonNumber)
            .compareTo(b.record.seasonNumber < 0 ? 0 : b.record.seasonNumber);
        return season != 0 ? season : a.record.episodeNumber.compareTo(b.record.episodeNumber);
      });
    return descending ? filtered.reversed.toList() : filtered;
  }

  static final _numberPattern = RegExp(r'^(?:e|ep|episode)?\s*\.?\s*(\d+(?:\.\d+)?)$', caseSensitive: false);

  static double? _number(String needle) {
    final m = _numberPattern.firstMatch(needle);
    return m == null ? null : double.tryParse(m.group(1)!);
  }
}

/// The per-title display, with a default for titles without their own (`EpisodeDisplayStore`).
class EpisodeDisplayStore {
  const EpisodeDisplayStore(this.store);

  /// Null before the settings store is open: everything reads as the default.
  final SettingsStore? store;

  static const defaultKey = 'pref_media_episode_display';

  static SettingKey<String> _key(String name) => SettingKey<String>(name, SettingKind.string, '', synced: false);

  static String keyFor(String mediaKey) => '${defaultKey}_${stableHash(mediaKey)}';

  EpisodeDisplay get(String mediaKey) =>
      EpisodeDisplay.decode(store?.get(_key(keyFor(mediaKey)))) ??
      EpisodeDisplay.decode(store?.get(_key(defaultKey))) ??
      const EpisodeDisplay();

  bool hasOwn(String mediaKey) => (store?.get(_key(keyFor(mediaKey))) ?? '').isNotEmpty;

  Future<void> set(String mediaKey, EpisodeDisplay display) async =>
      store?.set(_key(keyFor(mediaKey)), display.encoded);

  Future<void> setDefault(String mediaKey, EpisodeDisplay display) async {
    await store?.set(_key(defaultKey), display.encoded);
    await store?.reset(_key(keyFor(mediaKey)));
  }

  /// FNV-1a, 64 bit, as hex.
  static String stableHash(String text) {
    var value = BigInt.parse('14695981039346656037');
    final prime = BigInt.parse('1099511628211');
    final mask = (BigInt.one << 64) - BigInt.one;
    for (final b in text.codeUnits.expand((c) => c < 128 ? [c] : Uri.encodeComponent(String.fromCharCode(c)).codeUnits)) {
      value = ((value ^ BigInt.from(b)) * prime) & mask;
    }
    return value.toRadixString(16);
  }
}

/// The episode Play starts: the last one watched while unfinished, else the first unseen after it, else the first
/// unseen, else the first. [episodes] is in watching order.
abstract final class ResumeLogic {
  static MediaEpisodeRecord? lastWatched(List<MediaEpisodeRecord> episodes) {
    for (final e in episodes.reversed) {
      if (e.seen || e.positionMs > 0) return e;
    }
    return null;
  }

  static MediaEpisodeRecord? resumeEpisode(List<MediaEpisodeRecord> episodes) {
    if (episodes.isEmpty) return null;
    final last = lastWatched(episodes);
    if (last != null) {
      final index = episodes.indexWhere((e) => e.id == last.id);
      if (index >= 0) {
        if (!episodes[index].seen) return episodes[index];
        for (var i = index + 1; i < episodes.length; i++) {
          if (!episodes[i].seen) return episodes[i];
        }
      }
    }
    return episodes.where((e) => !e.seen).firstOrNull ?? episodes.first;
  }

  /// The Play button's label: "Play", "Resume", "Resume E5", "Play E6".
  static String playLabel(List<MediaEpisodeRecord> episodes, L10n l10n, {required bool isMovie}) {
    final episode = resumeEpisode(episodes);
    if (episode == null) return l10n.mediaPlay;
    final resume = episode.positionMs > 0 && !episode.seen;
    if (isMovie) return resume ? l10n.mediaResume : l10n.mediaPlay;
    final fresh = lastWatched(episodes) == null && episode.id == episodes.first.id;
    if (fresh) return resume ? l10n.mediaResume : l10n.mediaPlay;
    return resume ? l10n.mediaResumeEpisode(episodeNumberLabel(episode)) : l10n.mediaPlayEpisode(episodeNumberLabel(episode));
  }
}
