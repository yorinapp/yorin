import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/source_image.dart';
import '../../domain/media/episode_panel_seasons.dart';
import '../media_library/media_library_logic.dart' show MediaLibraryText;
import '../../player/player_model.dart';
import '../../player/playback_session.dart';
import 'player_widgets.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../l10n/l10n.dart';

/// The panel's seasons and the shown season's episodes (`EpisodePanelSeasons`), for the panel and the watch page.
class PlayerSeasonList {
  PlayerSeasonList({required List<PlayerEpisode> all, required PlayerEpisode playing, int? picked})
    : seasons = EpisodePanelSeasons.seasons([for (final e in all) e.panelSeason]) {
    shown = EpisodePanelSeasons.shownSeason(picked: picked, playing: playing.panelSeason, seasons: seasons);
    episodes = EpisodePanelSeasons.episodes<PlayerEpisode>(
      all,
      season: shown,
      seasonOf: (e) => e.panelSeason,
      numberOf: (e) => e.number,
    );
  }

  final List<PanelSeason> seasons;

  /// Null without a selector (one season, or absolute numbering).
  late final int? shown;
  late final List<PlayerEpisode> episodes;

  /// "Season 2", "Specials"; null without a selector.
  String? get shownLabel => seasons.where((s) => s.number == shown).firstOrNull?.label;
}

/// Season chips, or a menu when there are more than [EpisodePanelSeasons.chipLimit].
class PlayerSeasonSelector extends StatelessWidget {
  const PlayerSeasonSelector({super.key, required this.seasons, required this.shown, required this.onPick});

  final List<PanelSeason> seasons;
  final int? shown;
  final ValueChanged<int> onPick;

  String? get _shownLabel => seasons.where((s) => s.number == shown).firstOrNull?.label;

  @override
  Widget build(BuildContext context) {
    if (EpisodePanelSeasons.usesMenu(seasons)) {
      return Semantics(
        label: context.l10n.mediaSeason,
        value: _shownLabel,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _menu(context),
          child: Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: playerWhite.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(11)),
            child: Row(children: [
              Expanded(child: Text(_shownLabel ?? context.l10n.mediaSeason, style: playerText(IosType.footnote, weight: FontWeight.w600))),
              const Icon(CupertinoIcons.chevron_up_chevron_down, size: 12, color: playerWhite),
            ]),
          ),
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(spacing: 8, children: [
        for (final season in seasons)
          PlayerTap(
            onTap: () => onPick(season.number),
            label: context.l10n.mediaSeasonEpisodes(season.label, season.count),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: season.number == shown ? playerWhite : playerWhite.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(100),
              ),
              child: Text(
                season.label,
                style: IosType.footnote.semibold.copyWith(
                  color: season.number == shown ? const Color(0xFF000000) : playerWhite,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
          ),
      ]),
    );
  }

  void _menu(BuildContext context) {
    showYorinMenu(context, [for (final season in seasons) YorinMenuAction(label: '${season.label} · ${season.count}', selected: season.number == shown, onTap: () { onPick(season.number); })]);
  }
}

/// An episode with its 16:9 still, progress, runtime, filler badge, watched check and the "Playing" highlight.
class PlayerEpisodeRow extends StatelessWidget {
  const PlayerEpisodeRow({
    super.key,
    required this.episode,
    required this.current,
    this.artwork,
    this.stillWidth = 140,
    this.showsSeason = true,
    this.compact = false,
    required this.onTap,
  });

  final PlayerEpisode episode;
  final bool current;
  final String? artwork;
  final double stillWidth;

  /// "S1·E5" in a list of every season; "E5" under a season selector.
  final bool showsSeason;

  /// The player panel's tighter row: smaller fonts, one title line, less padding.
  final bool compact;
  final VoidCallback onTap;

  String? get _detail {
    // iOS `MediaTimeText`: "24m", "12m left", "40s left".
    if (episode.durationMs <= 0) return null;
    if (episode.positionMs > 0 && !episode.seen) {
      return MediaLibraryText.left(episode.durationMs - episode.positionMs);
    }
    return MediaLibraryText.duration(episode.durationMs);
  }

  @override
  Widget build(BuildContext context) {
    final primary = context.palette.primary;
    final radius = BorderRadius.circular(compact ? 11 : 14);
    final label = showsSeason ? episode.shortLabel : episode.numberLabel;
    final title = episode.title.isEmpty ? context.l10n.mediaEpisodeNumber(episode.numberLabel.substring(1)) : episode.title;
    return Opacity(
      opacity: episode.seen && !current ? 0.72 : 1,
      child: Semantics(
        button: true,
        value: [if (episode.seen) context.l10n.mediaWatched, if (current) context.l10n.mediaNowPlaying].join(', '),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            padding: EdgeInsets.all(compact ? 4 : 6),
            decoration: BoxDecoration(
              color: current ? primary.withValues(alpha: 0.16) : null,
              borderRadius: radius,
              border: current ? Border.all(color: primary.withValues(alpha: 0.5)) : null,
            ),
            child: Row(spacing: compact ? 10 : 12, children: [
              PlayerEpisodeStill(episode: episode, width: stillWidth, artwork: artwork, playing: current),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: compact ? 2 : 4,
                  children: [
                    Row(spacing: 6, children: [
                      Text(
                        label,
                        style: (compact ? IosType.caption2 : IosType.caption).bold.tabular.copyWith(
                          color: current ? primary : playerWhite.withValues(alpha: 0.65),
                          decoration: TextDecoration.none,
                        ),
                      ),
                      if (episode.filler)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(color: const Color(0xD9FF9500), borderRadius: BorderRadius.circular(100)),
                          child: Text(context.l10n.mediaFillerBadge, style: const TextStyle(color: playerWhite, fontSize: 9, fontWeight: FontWeight.w800, decoration: TextDecoration.none)),
                        ),
                      if (current)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: primary, borderRadius: BorderRadius.circular(100)),
                          child: Text(context.l10n.mediaPlayingBadge, style: const TextStyle(color: playerWhite, fontSize: 10, fontWeight: FontWeight.w700, decoration: TextDecoration.none)),
                        ),
                    ]),
                    Text(
                      title,
                      maxLines: compact ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: playerText(compact ? IosType.footnote : IosType.subheadline, weight: current ? FontWeight.w600 : FontWeight.w500),
                    ),
                    if (_detail case final detail?)
                      Text(detail, style: playerText(compact ? IosType.caption2 : IosType.caption, opacity: 0.55)),
                  ],
                ),
              ),
              Icon(
                episode.seen ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                size: compact ? 16 : 18,
                color: episode.seen ? primary : playerWhite.withValues(alpha: 0.25),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A 16:9 still with the saved progress along its bottom. Without a still it crops the show's artwork, and without
/// that it draws a tinted card with the number: never blank.
class PlayerEpisodeStill extends StatelessWidget {
  const PlayerEpisodeStill({super.key, required this.episode, required this.width, this.artwork, this.playing = false});

  final PlayerEpisode episode;
  final double width;
  final String? artwork;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final primary = context.palette.primary;
    final url = episode.stillUrl ?? artwork;
    final fraction = EpisodePanelSeasons.progress(seen: episode.seen, positionMs: episode.positionMs, durationMs: episode.durationMs);
    final hue = (episode.id.abs() * 47 % 360).toDouble();
    final numberStyle = TextStyle(
      color: playerWhite.withValues(alpha: 0.75),
      fontSize: width * 0.16,
      fontWeight: FontWeight.w800,
      decoration: TextDecoration.none,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: SizedBox(
        width: width,
        height: width * 9 / 16,
        child: Stack(fit: StackFit.expand, children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  HSVColor.fromAHSV(1, hue, 0.45, 0.42).toColor(),
                  HSVColor.fromAHSV(1, hue, 0.5, 0.2).toColor(),
                ],
              ),
            ),
            child: Center(child: Text(episode.numberLabel, style: numberStyle)),
          ),
          if (url != null && url.isNotEmpty)
            Image(
              image: sourceImageProvider(url, cacheWidth: (width * 3).round()),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              frameBuilder: (context, child, frame, sync) => frame == null && !sync ? const SizedBox.shrink() : child,
              errorBuilder: (context, error, stack) => const SizedBox.shrink(),
            ),
          if (url != null && url.isNotEmpty && episode.stillUrl == null)
            DecoratedBox(
              decoration: const BoxDecoration(color: Color(0x59000000)),
              child: Center(child: Text(episode.numberLabel, style: numberStyle.copyWith(color: playerWhite.withValues(alpha: 0.9)))),
            ),
          if (playing)
            Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: primary, shape: BoxShape.circle),
                  child: const Icon(CupertinoIcons.waveform, size: 14, color: playerWhite),
                ),
              ),
            ),
          if (fraction != null)
            Align(
              alignment: Alignment.bottomLeft,
              child: SizedBox(
                height: 3,
                child: Stack(children: [
                  const SizedBox.expand(child: ColoredBox(color: Color(0x4DFFFFFF))),
                  FractionallySizedBox(widthFactor: fraction, child: SizedBox.expand(child: ColoredBox(color: primary))),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

/// The in-player episodes panel (landscape side panel, portrait sheet, wide sidebar): the season selector on top
/// (chips, or a menu past six seasons), up next, then that season's episodes in compact rows, opening on the playing
/// episode's season.
class PlayerEpisodesPanel extends StatefulWidget {
  const PlayerEpisodesPanel({super.key, required this.model, this.closesSheet = true});

  final PlayerModel model;
  final bool closesSheet;

  @override
  State<PlayerEpisodesPanel> createState() => _PlayerEpisodesPanelState();
}

class _PlayerEpisodesPanelState extends State<PlayerEpisodesPanel> {
  int? _picked;
  int? _lastPlaying;

  void _play(PlayerEpisode episode) {
    if (widget.closesSheet) widget.model.closeSheet();
    widget.model.play(episode);
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    if (_lastPlaying != model.episode.id) {
      _picked = null;
      _lastPlaying = model.episode.id;
    }
    final list = PlayerSeasonList(all: model.episodes, playing: model.episode, picked: _picked);
    final next = model.nextEpisode;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [
        if (list.seasons.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: PlayerSeasonSelector(seasons: list.seasons, shown: list.shown, onPick: (s) => setState(() => _picked = s)),
          ),
        if (next != null) ...[
          PlayerSectionHeader(context.l10n.mediaUpNext),
          PlayerEpisodeRow(episode: next, current: false, artwork: model.session.artworkUrl, stillWidth: 96, compact: true, onTap: () => _play(next)),
          PlayerSectionHeader(list.shownLabel ?? context.l10n.mediaAllEpisodes),
        ],
        for (final episode in list.episodes)
          PlayerEpisodeRow(
            key: ValueKey(episode.id),
            episode: episode,
            current: episode.id == model.episode.id,
            artwork: model.session.artworkUrl,
            stillWidth: 96,
            showsSeason: list.seasons.isEmpty,
            compact: true,
            onTap: () => _play(episode),
          ),
      ]),
    );
  }
}
