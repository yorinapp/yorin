import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../design/widgets/ios_type.dart';
import '../../domain/media/media.dart';
import '../../player/player_logic.dart';
import '../../player/player_model.dart';
import '../../player/player_settings.dart';
import 'player_sheets.dart';
import 'player_translate_subtitles.dart';
import 'player_subtitle_overlay.dart';
import 'player_widgets.dart';
import '../../l10n/l10n.dart';

/// One group in the subtitle list.
class SubtitleGroup {
  const SubtitleGroup({required this.title, required this.icon, required this.tracks, this.origin});

  final String title;
  final IconData icon;
  final List<SubtitleRef> tracks;
  final String? Function(SubtitleRef ref)? origin;
}

class SubtitleListing {
  const SubtitleListing({required this.groups, required this.hidden, required this.filters});

  final List<SubtitleGroup> groups;
  final int hidden;
  final bool filters;
}

/// The subtitle list's groups, in panel order; empty groups are left out. Once the language list is chosen, every
/// section lists only its languages (the selected track always), tracks without a language go under Other, custom
/// files always show.
SubtitleListing subtitleListing(PlayerModel model) {
  final settings = model.settings;
  final chosen = settings.subtitleLanguagesChosen;
  ShownSubtitles shown(List<SubtitleRef> refs) => SubtitleLanguages.shown(
        refs,
        languages: settings.subtitleLanguages,
        chosen: chosen,
        showAll: model.showAllSubtitleLanguages,
        selected: model.selectedSubtitle,
      );
  final embedded = shown([for (final t in model.subtitleTracks) if (SubtitleSelection.embeddedId(t) != null) t]);
  final stream = shown([for (final t in model.subtitleTracks) if (SubtitleSelection.embeddedId(t) == null) t]);
  final online = [for (final r in model.onlineSubtitles) if (!model.subtitleTracks.any((t) => t.url == r.url)) r];
  // Online results show once picked (or when few); the full list lives in Search online.
  final shownOnline = shown([
    ...online.where((r) => r == model.selectedSubtitle),
    if (online.length <= 6) ...online.where((r) => r != model.selectedSubtitle),
  ]);
  String? onlineOrigin(SubtitleRef _) => 'OpenSubtitles';
  final groups = [
    SubtitleGroup(title: currentL10n().mediaEmbedded, icon: CupertinoIcons.film, tracks: embedded.known),
    SubtitleGroup(title: currentL10n().mediaFromTheStream, icon: CupertinoIcons.antenna_radiowaves_left_right, tracks: stream.known),
    SubtitleGroup(title: currentL10n().mediaOnline, icon: CupertinoIcons.globe, tracks: shownOnline.known, origin: onlineOrigin),
    SubtitleGroup(
      title: currentL10n().mediaOther,
      icon: CupertinoIcons.question_circle,
      tracks: [...embedded.other, ...stream.other, ...shownOnline.other],
      origin: (ref) => shownOnline.other.contains(ref) ? onlineOrigin(ref) : null,
    ),
    SubtitleGroup(title: currentL10n().mediaCustom, icon: CupertinoIcons.doc_text, tracks: model.customSubtitles, origin: (_) => currentL10n().mediaYourFile),
  ];
  return SubtitleListing(
    groups: [for (final g in groups) if (g.tracks.isNotEmpty) g],
    hidden: embedded.hidden + stream.hidden + shownOnline.hidden,
    filters: chosen && settings.subtitleLanguages.isNotEmpty,
  );
}

/// Audio, then the subtitle tracks by where they come from (Embedded, From the stream, Online, Custom) with the
/// selected one marked, the actions (Search online, Load file...), and the settings grouped as Appearance and Timing.
class PlayerTracksPanel extends StatelessWidget {
  const PlayerTracksPanel({super.key, required this.model});

  final PlayerModel model;

  @override
  Widget build(BuildContext context) {
    final listing = subtitleListing(model);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [
        if (model.availableKinds.length > 1) ...[
          PlayerSectionHeader(model.availableKinds.contains(StreamKind.raw) ? context.l10n.mediaVersion : context.l10n.mediaSubDub),
          PlayerKindPicker(model: model),
        ],
        if (model.audioOptions.length > 1) ...[
          PlayerSectionHeader(context.l10n.mediaAudio),
          for (final option in model.audioOptions)
            PlayerChoiceRow(
              title: option.name,
              detail: option.language == null ? null : MediaLanguage.displayName(option.language),
              selected: model.selectedAudioId == option.id,
              onTap: () => model.chooseAudio(option.id),
            ),
        ],
        PlayerSectionHeader(context.l10n.mediaSubtitles),
        PlayerChoiceRow(title: context.l10n.commonOff, selected: model.selectedSubtitle == null, onTap: () => model.chooseSubtitle(null)),
        for (final group in listing.groups) ...[
          PlayerSubheader(title: group.title, icon: group.icon),
          for (final ref in group.tracks)
            PlayerSubtitleRow(
              key: ValueKey(ref.url),
              ref: ref,
              origin: group.origin?.call(ref),
              selected: model.selectedSubtitle == ref,
              onTap: () => model.chooseSubtitle(ref),
            ),
        ],
        if (listing.hidden > 0 || (model.showAllSubtitleLanguages && listing.filters))
          PlayerShowAllLanguagesRow(model: model, detail: context.l10n.mediaMoreInOtherLanguages(listing.hidden)),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(spacing: 8, children: [
            Expanded(
              child: PlayerPanelButton(
                title: context.l10n.mediaSearchOnline,
                icon: CupertinoIcons.search,
                onTap: () => model.openSheet(PlayerSheet.onlineSubtitles),
              ),
            ),
            Expanded(
              child: PlayerPanelButton(title: context.l10n.mediaLoadFile, icon: CupertinoIcons.doc_text, onTap: model.pickSubtitleFile),
            ),
          ]),
        ),
        if (model.canTranslateSubtitles) PlayerTranslateSubtitles(model: model),
        PlayerSectionHeader(context.l10n.mediaAppearance),
        PlayerNavRow(
          title: context.l10n.mediaStyleSizePosition,
          icon: CupertinoIcons.textformat,
          value: context.l10n.mediaPoints(model.settings.subtitleSize.round()),
          onTap: () => model.openSheet(PlayerSheet.subtitleStyle),
        ),
        if (model.selectedSubtitle != null) PlayerSubtitleTiming(model: model),
      ]),
    );
  }
}

/// "3 more in other languages" with the Show all languages switch (this playback only).
class PlayerShowAllLanguagesRow extends StatelessWidget {
  const PlayerShowAllLanguagesRow({super.key, required this.model, required this.detail});

  final PlayerModel model;
  final String detail;

  @override
  Widget build(BuildContext context) => Container(
        key: const Key('player.subtitles.showAll'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        decoration: BoxDecoration(color: playerWhite.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
        child: PlayerSwitchRow(
          title: context.l10n.mediaShowAllLanguages,
          detail: model.showAllSubtitleLanguages ? context.l10n.mediaShowingEveryLanguage : detail,
          value: model.showAllSubtitleLanguages,
          onChanged: (v) {
            model.showAllSubtitleLanguages = v;
            model.changed();
          },
        ),
      );
}

/// A subtitle track: flag and language name, the track's own label and origin under it, a check when selected.
class PlayerSubtitleRow extends StatelessWidget {
  const PlayerSubtitleRow({super.key, required this.ref, this.origin, required this.selected, required this.onTap});

  final SubtitleRef ref;
  final String? origin;
  final bool selected;
  final VoidCallback onTap;

  /// The language's name, or the label when the language is unknown (custom files without a hint).
  String get _title {
    final lang = ref.lang;
    if (lang == null || lang.isEmpty) return ref.label;
    return MediaLanguage.displayName(lang);
  }

  String? get _detail {
    final parts = [if (ref.label != _title) ref.label, ?origin];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) => PlayerTap(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
          decoration: BoxDecoration(
            color: playerWhite.withValues(alpha: selected ? 0.16 : 0.06),
            borderRadius: BorderRadius.circular(12),
            border: selected ? Border.all(color: playerWhite.withValues(alpha: 0.5)) : null,
          ),
          child: Row(spacing: 12, children: [
            SizedBox(
              width: 28,
              child: Text(SubtitleLanguages.flag(ref.lang) ?? '\u{1F4AC}', style: const TextStyle(fontSize: 20, decoration: TextDecoration.none)),
            ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, spacing: 2, children: [
                Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis, style: playerText(IosType.body, weight: selected ? FontWeight.w600 : FontWeight.w400)),
                if (_detail case final detail?)
                  Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: playerText(IosType.caption, opacity: 0.6)),
              ]),
            ),
            if (selected) const Icon(CupertinoIcons.checkmark_circle_fill, size: 20, color: playerWhite),
          ]),
        ),
      );
}

/// The delay stepper and two-tap sync.
class PlayerSubtitleTiming extends StatelessWidget {
  const PlayerSubtitleTiming({super.key, required this.model});

  final PlayerModel model;

  String get _hint => switch (model.syncSession.waitingFor) {
        SyncMark.voice => currentL10n().mediaSyncHintVoice,
        SyncMark.subtitle => currentL10n().mediaSyncHintSubtitle,
        null => currentL10n().mediaSyncHint,
      };

  @override
  Widget build(BuildContext context) {
    final delay = model.subtitleDelayMs;
    // iOS `String(format: "%+.1f s")`: an ASCII sign.
    final sign = delay >= 0 ? '+' : '-';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [
      PlayerSectionHeader(context.l10n.mediaTiming),
      Row(children: [
        Semantics(
          label: context.l10n.mediaEarlier,
          button: true,
          excludeSemantics: true,
          child: CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(32, 32),
            onPressed: () => model.setSubtitleDelay(delay - 100),
            child: const Icon(CupertinoIcons.minus_circle_fill, size: 26, color: playerWhite),
          ),
        ),
        Expanded(
          child: PlayerSlider(
            value: delay / 1000,
            min: -10,
            max: 10,
            onChanged: (v) => model.setSubtitleDelay((v * 10).round() * 100),
          ),
        ),
        Semantics(
          label: context.l10n.mediaLater,
          button: true,
          excludeSemantics: true,
          child: CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(32, 32),
            onPressed: () => model.setSubtitleDelay(delay + 100),
            child: const Icon(CupertinoIcons.plus_circle_fill, size: 26, color: playerWhite),
          ),
        ),
      ]),
      Row(children: [
        Text('$sign${(delay.abs() / 1000).toStringAsFixed(1)} s', style: playerText(IosType.subheadline, weight: FontWeight.w600, tabular: true)),
        if ((model.subtitleSkew - 1).abs() > 0.0005) ...[
          const SizedBox(width: 6),
          Text('· ${model.subtitleSkew.toStringAsFixed(3)}×', style: playerText(IosType.subheadline, opacity: 0.7, tabular: true)),
        ],
        const Spacer(),
        if (delay != 0 || model.subtitleSkew != 1)
          PlayerTap(onTap: model.resetSync, child: Text(context.l10n.mediaResetSync, style: playerText(IosType.subheadline))),
      ]),
      Row(spacing: 8, children: [
        Expanded(child: _syncButton(context.l10n.mediaVoiceHeard, CupertinoIcons.waveform, SyncMark.voice)),
        Expanded(child: _syncButton(context.l10n.mediaSubtitleSeen, CupertinoIcons.captions_bubble_fill, SyncMark.subtitle)),
      ]),
      Text(_hint, style: playerText(IosType.caption, opacity: 0.6)),
    ]);
  }

  Widget _syncButton(String title, IconData icon, SyncMark mark) {
    final waiting = model.syncSession.waitingFor == mark;
    return PlayerTap(
      onTap: () => model.markSync(mark),
      haptic: false,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(color: playerWhite.withValues(alpha: waiting ? 0.3 : 0.1), borderRadius: BorderRadius.circular(12)),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 6, children: [
          Icon(icon, size: 15, color: playerWhite),
          Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: playerText(IosType.subheadline, weight: FontWeight.w600))),
        ]),
      ),
    );
  }
}

/// The style sheet inside the player: live preview on top, controls below.
class PlayerSubtitleStylePanel extends StatelessWidget {
  const PlayerSubtitleStylePanel({super.key, required this.model});

  final PlayerModel model;

  @override
  Widget build(BuildContext context) {
    final settings = model.settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => Padding(
        key: const Key('player.subtitleStyle'),
        padding: const EdgeInsets.only(top: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16, children: [
          SubtitleStylePreview(style: settings.subtitleStyle),
          _row(context.l10n.mediaSize, trailing: context.l10n.mediaPoints(settings.subtitleSize.round()), child: PlayerSlider(value: settings.subtitleSize, min: 12, max: 40, divisions: 28, onChanged: (v) => settings.subtitleSize = v)),
          _row(
            context.l10n.mediaWeight,
            child: SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<SubtitleWeight>(
                groupValue: settings.subtitleWeight,
                thumbColor: playerWhite.withValues(alpha: 0.28),
                backgroundColor: playerWhite.withValues(alpha: 0.1),
                children: {
                  for (final w in SubtitleWeight.values)
                    w: Text(
                      switch (w) {
                        SubtitleWeight.regular => context.l10n.mediaWeightShortRegular,
                        SubtitleWeight.semibold => context.l10n.mediaWeightShortSemibold,
                        _ => w.title,
                      },
                      style: playerText(IosType.caption, weight: w.font)),
                },
                onValueChanged: (w) {
                  if (w != null) settings.subtitleWeight = w;
                },
              ),
            ),
          ),
          _row(
            context.l10n.mediaTextColour,
            child: Row(spacing: 12, children: [
              for (final c in SubtitleColor.values)
                Semantics(
                  button: true,
                  label: c.title,
                  selected: settings.subtitleColor == c,
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      settings.subtitleColor = c;
                    },
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: c.color,
                        shape: BoxShape.circle,
                        border: Border.all(color: playerWhite.withValues(alpha: settings.subtitleColor == c ? 1 : 0.25), width: settings.subtitleColor == c ? 3 : 1),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
          _row(
            context.l10n.mediaBackground,
            trailing: '${(settings.subtitleBackgroundOpacity * 100).round()}%',
            child: PlayerSlider(value: settings.subtitleBackgroundOpacity, min: 0, max: 1, divisions: 20, onChanged: (v) => settings.subtitleBackgroundOpacity = v),
          ),
          _row(
            context.l10n.mediaEdge,
            child: PlayerSegmented<SubtitleEdge>(values: SubtitleEdge.values, selected: settings.subtitleEdge, label: (e) => e.title, onChanged: (e) => settings.subtitleEdge = e),
          ),
          _row(
            context.l10n.mediaPosition,
            child: PlayerSlider(value: settings.subtitlePosition, min: 0, max: 0.4, onChanged: (v) => settings.subtitlePosition = v),
          ),
          PlayerTap(
            onTap: settings.resetSubtitleStyle,
            child: Center(child: Text(context.l10n.mediaResetToDefault, style: playerText(IosType.subheadline, weight: FontWeight.w600))),
          ),
        ]),
      ),
    );
  }

  Widget _row(String title, {String? trailing, required Widget child}) => Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6, children: [
        Row(children: [
          Text(title.toUpperCase(), style: playerText(IosType.caption, opacity: 0.6, weight: FontWeight.w600)),
          const Spacer(),
          if (trailing != null) Text(trailing, style: playerText(IosType.caption, opacity: 0.6, tabular: true)),
        ]),
        child,
      ]);
}

/// Online subtitles for this episode: OpenSubtitles (fetched when the sheet opens, wanted languages first). They show
/// only the subtitle languages from Settings unless "Show all languages" is on.
class PlayerOnlineSubtitlesPanel extends StatefulWidget {
  const PlayerOnlineSubtitlesPanel({super.key, required this.model});

  final PlayerModel model;

  @override
  State<PlayerOnlineSubtitlesPanel> createState() => _PlayerOnlineSubtitlesPanelState();
}

class _PlayerOnlineSubtitlesPanelState extends State<PlayerOnlineSubtitlesPanel> {
  @override
  void initState() {
    super.initState();
    // After the first frame: loading notifies the model, which this panel is built under.
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.model.loadOnlineSubtitles());
  }

  String get _languagesLine {
    final names = [for (final l in widget.model.settings.subtitleLanguages) MediaLanguage.displayName(l)];
    return names.isEmpty ? context.l10n.mediaEveryLanguage : context.l10n.mediaOtherwiseOnly(names.join(', '));
  }

  Widget _message(String title, String detail) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Column(spacing: 6, children: [
          Text(title, style: playerText(IosType.headline)),
          Text(detail, textAlign: TextAlign.center, style: playerText(IosType.footnote, opacity: 0.7)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(color: playerWhite.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
          child: PlayerSwitchRow(
            title: context.l10n.mediaShowAllLanguages,
            detail: _languagesLine,
            value: model.showAllSubtitleLanguages,
            onChanged: (v) {
              model.showAllSubtitleLanguages = v;
              model.changed();
            },
          ),
        ),
        const PlayerSectionHeader('OpenSubtitles'),
        switch (model.onlineState) {
          OnlineSubtitlesState.idle || OnlineSubtitlesState.loading => Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 8, children: [
                const CupertinoActivityIndicator(radius: 8, color: playerWhite),
                Text(context.l10n.mediaSearchingOpenSubtitles, style: playerText(IosType.subheadline)),
              ]),
            ),
          OnlineSubtitlesState.unavailable => _message(
              context.l10n.mediaNoImdbId,
              context.l10n.mediaNoImdbIdDetail,
            ),
          OnlineSubtitlesState.loaded => _loaded(model),
        },
      ]),
    );
  }

  Widget _loaded(PlayerModel model) {
    final shown = model.shownOnlineSubtitles;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [
      if (shown.isEmpty)
        _message(
          context.l10n.mediaNothingInYourLanguages,
          model.onlineSubtitles.isEmpty
              ? context.l10n.mediaOpenSubtitlesNone(model.episode.shortLabel)
              : context.l10n.mediaInOtherLanguages(model.onlineSubtitles.length),
        ),
      for (final ref in shown)
        PlayerSubtitleRow(
          key: ValueKey(ref.url),
          ref: ref,
          origin: 'OpenSubtitles',
          selected: model.selectedSubtitle == ref,
          onTap: () => model.chooseSubtitle(ref),
        ),
    ]);
  }
}
