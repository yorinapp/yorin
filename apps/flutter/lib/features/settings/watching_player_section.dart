/// The sections of Settings > Watching (iOS `WatchingSettingsView`), in its order: Player, Playback flow, Audio and
/// subtitles, Offline, Quality and data, Stremio add-ons and Discover. They read and write [PlayerSettings], the same
/// object the in-player panel uses, so a change shows in both at once.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../domain/media/media_language.dart';
import '../../domain/media/subtitle_files.dart';
import '../../player/player_settings.dart';
import '../../app/tv/is_television.dart';
import '../../data/downloads/download_providers.dart';
import '../browse/browse_prefs.dart';
import '../downloads/media_storage_settings_screen.dart';
import '../media_providers/providers.dart' show torBoxStateProvider;
import '../media_providers/torrent/torrent_settings.dart' show torrentSettingsProvider;
import '../media_providers/ui/torbox_settings_screen.dart';
import '../media_providers/ui/torrent_settings_screen.dart';
import '../media_show/discover/edit_discover_sheet.dart';
import '../media_show/discover/discover_layout.dart' show DiscoverKeys;
import '../player/player_subtitle_overlay.dart' show SubtitleStylePreview;
import '../search/search_screen.dart' show GlassSearchField;
import '../translation/translation_settings_screen.dart';
import 'settings_format.dart';
import 'settings_screen.dart' show SettingsActiveSearchBar;
import 'widgets/settings_controls.dart';
import 'widgets/settings_edit_row.dart';
import 'widgets/settings_group.dart';
import 'widgets/settings_page.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../l10n/l10n.dart';

/// What the Offline and Stremio add-ons rows show: the size of the video downloads and whether torrents and TorBox
/// are on. Tests override [watchingSummaryProvider].
typedef WatchingSummary = ({int downloadedBytes, bool torrents, bool torbox});

final watchingSummaryProvider = Provider<WatchingSummary>((ref) {
  ref.watch(mediaDownloadItemsProvider);
  return (
    downloadedBytes: ref.watch(mediaDownloadCenterProvider).value?.totalBytes ?? 0,
    torrents: ref.watch(torrentSettingsProvider).enabled,
    torbox: ref.watch(torBoxStateProvider).value?.connected ?? false,
  );
});

/// The page: a large title (iOS leaves the title display mode at its default) over the sections.
class WatchingSettingsPage extends ConsumerWidget {
  const WatchingSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(playerSettingsProvider);
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => SettingsPage(
        title: context.l10n.settingsWatching,
        largeTitle: true,
        firstGap: 12,
        children: watchingSections(context, ref, settings),
      ),
    );
  }
}

/// The sections, one after the other, for the Watching page.
List<Widget> watchingSections(BuildContext context, WidgetRef ref, PlayerSettings settings) {
  final television = ref.watch(isTelevisionProvider).value ?? false;
  final adult = ref.watch(boolPrefProvider(DiscoverKeys.adult));
  final summaryOf = ref.watch(watchingSummaryProvider);
  void push(String title, Widget page) => pushSettingsPage(context, title, page);
  final languages = settings.subtitleLanguages;
  final names = [for (final c in languages) MediaLanguage.displayName(c)];
  final l10n = context.l10n;
  final summary = names.isEmpty ? l10n.settingsNone : names.take(2).join(', ') + (names.length > 2 ? ' …' : '');
  return [
    SettingsGroup(
      header: l10n.settingsWatchingOpeningHeader,
      hasLeading: false,
      footer: l10n.settingsWatchingOpeningFooter,
      children: [
        // Hidden on a television, which plays full screen already.
        if (!television)
          SettingsSwitchRow(
            title: l10n.settingsWatchingStartFullScreen,
            subtitle: l10n.settingsWatchingStartFullScreenSubtitle,
            value: settings.startInFullScreen,
            onChanged: (v) => settings.startInFullScreen = v,
            identifier: 'settings.watching.startFullScreen',
          ),
        SettingsPickerRow<ResumeBehavior>(
          title: l10n.settingsWatchingWhenEpisodeOpens,
          value: settings.resume,
          options: [for (final r in ResumeBehavior.values) (r, r.title)],
          onChanged: (v) => settings.resume = v,
        ),
      ],
    ),
    SettingsGroup(
      header: l10n.settingsWatchingPlayerHeader,
      hasLeading: false,
      footer: settings.engine.footer,
      children: [
        SettingsPickerRow<int>(
          title: l10n.settingsWatchingDoubleTapSeek,
          value: settings.doubleTapStep,
          options: [for (final s in PlayerSettings.doubleTapSteps) (s, l10n.settingsWatchingSeconds(s))],
          onChanged: (v) => settings.doubleTapStep = v,
        ),
        SettingsSwitchRow(
          title: l10n.settingsWatchingAutoPip,
          value: settings.autoPip,
          onChanged: (v) => settings.autoPip = v,
        ),
        if (defaultTargetPlatform == TargetPlatform.android)
          SettingsSwitchRow(
            key: const ValueKey('settings.watching.backgroundPlay'),
            title: l10n.settingsWatchingBackgroundPlay,
            subtitle: l10n.settingsWatchingBackgroundPlaySubtitle,
            value: settings.backgroundPlay,
            onChanged: (v) => settings.backgroundPlay = v,
          ),
        SettingsSwitchRow(
          title: l10n.settingsWatchingVolumeBoost,
          value: settings.volumeBoost,
          onChanged: (v) => settings.volumeBoost = v,
        ),
        SettingsPickerRow<PlayerEnginePreference>(
          key: const ValueKey('settings.watching.engine'),
          title: l10n.settingsWatchingPlayerEngine,
          value: settings.engine,
          options: [for (final e in PlayerEnginePreference.values) (e, e.title)],
          onChanged: (v) => settings.engine = v,
        ),
      ],
    ),
    SettingsGroup(
      header: l10n.settingsWatchingPlaybackFlow,
      hasLeading: false,
      footer: l10n.settingsWatchingPlaybackFlowFooter,
      children: [
        SettingsSwitchRow(
          title: l10n.settingsWatchingAutoplay,
          value: settings.autoplay,
          onChanged: (v) => settings.autoplay = v,
        ),
        SettingsSwitchRow(
          title: l10n.settingsWatchingSkipFiller,
          value: settings.skipFillerOnAutoplay,
          onChanged: (v) => settings.skipFillerOnAutoplay = v,
        ),
        SettingsPickerRow<SkipMode>(
          title: l10n.settingsWatchingSkipIntro,
          value: settings.skipIntro,
          options: [for (final m in SkipMode.values) (m, m.title)],
          onChanged: (v) => settings.skipIntro = v,
        ),
        SettingsPickerRow<SkipMode>(
          title: l10n.settingsWatchingSkipOutro,
          value: settings.skipOutro,
          options: [for (final m in SkipMode.values) (m, m.title)],
          onChanged: (v) => settings.skipOutro = v,
        ),
        SettingsPickerRow<SkipMode>(
          title: l10n.settingsWatchingSkipRecap,
          value: settings.skipRecap,
          options: [for (final m in SkipMode.values) (m, m.title)],
          onChanged: (v) => settings.skipRecap = v,
        ),
        SettingsPickerRow<double>(
          title: l10n.settingsWatchingMarkWatchedAt,
          value: PlayerSettings.watchedThresholds.contains(settings.watchedThreshold)
              ? settings.watchedThreshold
              : PlayerSettings.watchedThresholds[1],
          options: [for (final t in PlayerSettings.watchedThresholds) (t, '${(t * 100).round()}%')],
          onChanged: (v) => settings.watchedThreshold = v,
        ),
      ],
    ),
    SettingsGroup(
      header: l10n.settingsWatchingAudioSubtitles,
      hasLeading: false,
      footer: l10n.settingsWatchingAudioSubtitlesFooter,
      children: [
        SettingsSegmented<AudioPreference>(
          value: settings.audioPreference,
          options: [for (final a in AudioPreference.values) (a, a.title)],
          onChanged: (v) => settings.audioPreference = v,
        ),
        SettingsValueRow(
          title: l10n.settingsWatchingSubtitleLanguages,
          value: summary,
          onTap: () => pushSettingsPage(context, l10n.settingsWatchingSubtitleLanguages, const SubtitleLanguagesScreen()),
        ),
        SettingsSwitchRow(
          title: l10n.settingsWatchingOpenSubtitles,
          value: settings.onlineSubtitlesAuto,
          onChanged: (v) => settings.onlineSubtitlesAuto = v,
        ),
        SettingsRow(
          title: l10n.settingsWatchingSubtitleStyle,
          onTap: () => pushSettingsPage(context, l10n.settingsWatchingSubtitleStyle, const SubtitleStyleSettingsScreen()),
        ),
        // `.listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))`.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: SubtitleStylePreview(style: settings.subtitleStyle),
        ),
        SettingsRow(
          title: l10n.translationTitle,
          onTap: () => pushSettingsPage(context, l10n.translationTitle, const TranslationSettingsScreen()),
        ),
      ],
    ),
    SettingsGroup(
      header: l10n.settingsWatchingOffline,
      hasLeading: false,
      children: [
        SettingsValueRow(
          title: l10n.settingsWatchingDownloadsStorage,
          value: formattedSize(summaryOf.downloadedBytes, l10n: l10n),
          onTap: () => push(l10n.settingsWatchingDownloadsStorage, const MediaStorageSettingsScreen()),
        ),
      ],
    ),
    SettingsGroup(
      header: l10n.settingsWatchingQualityData,
      hasLeading: false,
      footer: l10n.settingsWatchingQualityFooter,
      children: [
        SettingsPickerRow<int?>(
          title: l10n.settingsWatchingQualityWifi,
          value: settings.defaultQuality,
          options: [for (final h in PlayerSettings.qualityChoices) (h, h == null ? l10n.settingsWatchingQualityAuto : '${h}p')],
          onChanged: (v) => settings.defaultQuality = v,
        ),
        SettingsPickerRow<int?>(
          title: l10n.settingsWatchingQualityCellular,
          value: settings.defaultQualityCellular,
          options: [for (final h in PlayerSettings.qualityChoices) (h, h == null ? l10n.settingsWatchingQualityAuto : '${h}p')],
          onChanged: (v) => settings.defaultQualityCellular = v,
        ),
        SettingsPickerRow<CellularPolicy>(
          title: l10n.settingsWatchingStreamCellular,
          value: settings.cellularPolicy,
          options: [for (final c in CellularPolicy.values) (c, c.title)],
          onChanged: (v) => settings.cellularPolicy = v,
        ),
      ],
    ),
    SettingsGroup(
      header: l10n.settingsWatchingStremioAddons,
      hasLeading: false,
      footer:
          l10n.settingsWatchingStremioFooter,
      children: [
        SettingsValueRow(
          title: l10n.settingsTorrentStreaming,
          value: summaryOf.torrents ? l10n.settingsOn : l10n.commonOff,
          onTap: () => push(l10n.settingsTorrentStreaming, const TorrentSettingsScreen()),
        ),
        SettingsValueRow(
          title: 'TorBox',
          value: summaryOf.torbox ? l10n.settingsOn : l10n.commonOff,
          onTap: () => push('TorBox', const TorBoxSettingsScreen()),
        ),
      ],
    ),
    SettingsGroup(
      header: l10n.settingsWatchingDiscover,
      hasLeading: false,
      children: [
        SettingsRow(
          title: l10n.settingsWatchingEditDiscover,
          subtitle: l10n.settingsWatchingEditDiscoverSubtitle,
          onTap: () => push(l10n.settingsWatchingDiscover, const EditDiscoverPage()),
        ),
        SettingsSwitchRow(
          title: l10n.settingsWatchingShowAdult,
          subtitle: l10n.settingsWatchingShowAdultSubtitle,
          value: adult,
          onChanged: (v) => ref.read(boolPrefProvider(DiscoverKeys.adult).notifier).set(v),
        ),
      ],
    ),
  ];
}

/// The subtitle languages (`docs/subtitle-languages.md`, iOS `SubtitleLanguagesView`): a themed inset-grouped list in
/// edit mode. Yours first, in order (drag to reorder, delete control or swipe to remove), then every language to
/// tick, with the search field always in the bar's drawer.
class SubtitleLanguagesScreen extends ConsumerStatefulWidget {
  const SubtitleLanguagesScreen({super.key});

  @override
  ConsumerState<SubtitleLanguagesScreen> createState() => _SubtitleLanguagesScreenState();
}

class _SubtitleLanguagesScreenState extends ConsumerState<SubtitleLanguagesScreen> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  final _fieldKey = GlobalKey(debugLabel: 'subtitleLanguages.search');

  /// Every language, alphabetical by name.
  static final choices = [...MediaLanguage.pickerCodes]
    ..sort((a, b) => MediaLanguage.displayName(a).compareTo(MediaLanguage.displayName(b)));

  @override
  void initState() {
    super.initState();
    _focus.addListener(_changed);
  }

  @override
  void dispose() {
    _focus.removeListener(_changed);
    _focus.dispose();
    _query.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  /// `.searchable` hides the bar while the field is in use (`hidesNavigationBarDuringPresentation`).
  bool get _active => _focus.hasFocus || _query.text.isNotEmpty;

  static bool matches(String code, String query) {
    final text = query.trim().toLowerCase();
    return text.isEmpty ||
        MediaLanguage.displayName(code).toLowerCase().contains(text) ||
        code.toLowerCase().contains(text);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final settings = ref.watch(playerSettingsProvider);
    final active = _active;
    final field = KeyedSubtree(
      key: _fieldKey,
      child: GlassSearchField(
        key: const ValueKey('settings.subtitleLanguages.search'),
        controller: _query,
        focusNode: _focus,
        placeholder: context.l10n.settingsWatchingSearchLanguages,
        filled: !active,
        onChanged: (_) => setState(() {}),
      ),
    );
    // iOS sets no display mode, so the page keeps Watching's large title.
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      child: ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final query = _query.text;
          final mine = settings.subtitleLanguages;
          final shownMine = [
            for (final c in mine)
              if (matches(c, query)) c,
          ];
          final others = [
            for (final c in choices)
              if (!mine.any((m) => MediaLanguage.matches(m, c)) && matches(c, query)) c,
          ];
          final card = settingsCardColor(context);
          final accent = palette.readableAccent(card);
          // `HStack(spacing: 12) { flag.frame(width: 28); name; Spacer; checkmark.circle.fill or plus.circle }`.
          Widget label(String code, {required bool chosen}) => Row(
            children: [
              SizedBox(
                width: 28,
                child: Center(child: Text(SubtitleLanguages.flag(code) ?? '\u{1F4AC}', style: IosType.body)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  MediaLanguage.displayName(code),
                  style: IosType.body.copyWith(color: palette.onSurface),
                ),
              ),
              const SizedBox(width: 12),
              chosen
                  ? SfSymbol(
                      'checkmark.circle.fill',
                      size: 17,
                      color: accent,
                      fallback: CupertinoIcons.checkmark_alt_circle_fill,
                    )
                  : SfSymbol(
                      'plus.circle',
                      size: 17,
                      color: settingsSecondaryLabel(context),
                      fallback: CupertinoIcons.add_circled,
                    ),
            ],
          );
          void remove(String code) => settings.subtitleLanguages = [
            for (final c in settings.subtitleLanguages)
              if (c != code) c,
          ];
          return CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            slivers: [
              if (active)
                SliverPersistentHeader(
                  pinned: true,
                  delegate: SettingsActiveSearchBar(top: MediaQuery.paddingOf(context).top, field: field, palette: palette),
                )
              else ...[
                YorinSliverNavigationBar(
                  largeTitle: Text(context.l10n.settingsWatchingSubtitleLanguages),
                  scrollEdgeStyle: ScrollEdgeStyle.bar,
                  hairline: true,
                ),
                // `.navigationBarDrawer(displayMode: .always)`: the field stays under the large title.
                SliverToBoxAdapter(
                  child: Padding(
                    // 10.5 pt from the field to the first section, as Settings' drawer.
                    padding: const EdgeInsets.only(bottom: 10.5),
                    child: field,
                  ),
                ),
              ],
              SliverList.list(
                children: [
                  SettingsFirstSection(
                    gap: active ? SettingsMetrics.firstGap : 0,
                    headerGap: active ? SettingsMetrics.firstHeaderGap : 0,
                    child: SettingsGroup(
                      header: context.l10n.settingsWatchingYourLanguages,
                      hasLeading: false,
                      footer: context.l10n.settingsWatchingYourLanguagesFooter,
                      children: [
                        if (shownMine.isNotEmpty)
                          ReorderableList(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: shownMine.length,
                            onReorderItem: (from, to) {
                              final next = [...settings.subtitleLanguages];
                              next.insert(to, next.removeAt(from));
                              settings.subtitleLanguages = next;
                            },
                            itemBuilder: (context, i) => SettingsEditRow(
                              key: ValueKey('mine-${shownMine[i]}'),
                              separated: i > 0,
                              deleteLabel: context.l10n.settingsDeleteNamed(MediaLanguage.displayName(shownMine[i])),
                              // `.moveDisabled(!query.isEmpty)`.
                              reorderIndex: query.isEmpty ? i : null,
                              onDelete: () => remove(shownMine[i]),
                              child: label(shownMine[i], chosen: true),
                            ),
                          ),
                      ],
                    ),
                  ),
                  SettingsGroup(
                    header: context.l10n.settingsWatchingAllLanguages,
                    hasLeading: false,
                    children: [
                      for (final code in others)
                        SettingsRowBody(
                          key: ValueKey('other-$code'),
                          identifier: 'settings.subtitleLanguages.add.$code',
                          minHeight: SettingsMetrics.rowHeight,
                          background: card,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            settings.subtitleLanguages = [...settings.subtitleLanguages, code];
                          },
                          child: label(code, chosen: false),
                        ),
                    ],
                  ),
                ],
              ),
              const SliverBottomInset(extra: Spacing.xxl),
            ],
          );
        },
      ),
    );
  }
}

/// The style editor with its live preview pinned on top (iOS `SubtitleStyleSettingsView`): the preview with 16 pt
/// padding, then the controls scrolling below it on the themed background, with no cards.
class SubtitleStyleSettingsScreen extends ConsumerWidget {
  const SubtitleStyleSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final settings = ref.watch(playerSettingsProvider);
    // iOS sets no display mode, so the page keeps Watching's large title; the preview and the title stay put while
    // the controls scroll.
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      child: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => Column(
          children: [
            CustomScrollView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              slivers: [YorinSliverNavigationBar(largeTitle: Text(context.l10n.settingsWatchingSubtitleStyle))],
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SubtitleStylePreview(style: settings.subtitleStyle),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16).plusBottomInset(context),
                child: SubtitleStyleControls(settings: settings),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// iOS `SubtitleStyleControls(inPlayer: false)`: a 14 pt stack of uppercase captioned controls in this order: Size,
/// Weight, Text colour, Background, Edge, Position, then a plain accent Reset to default.
class SubtitleStyleControls extends StatelessWidget {
  const SubtitleStyleControls({super.key, required this.settings});

  final PlayerSettings settings;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final ink = palette.onSurface;
    Widget slider(double value, double min, double max, ValueChanged<double> set, {int? divisions}) => Expanded(
      child: CupertinoSlider(
        value: value.clamp(min, max),
        min: min,
        max: max,
        divisions: divisions,
        activeColor: palette.primary,
        onChanged: set,
      ),
    );
    Widget icon(String name, IconData fallback) => SfSymbol(name, size: 17, color: ink, fallback: fallback);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        _row(context, context.l10n.settingsSubtitleSize, Row(
          children: [
            icon('textformat.size.smaller', CupertinoIcons.textformat_size),
            slider(settings.subtitleSize, 12, 40, (v) => settings.subtitleSize = v.roundToDouble(), divisions: 28),
            icon('textformat.size.larger', CupertinoIcons.textformat_size),
          ],
        )),
        _row(context, context.l10n.settingsSubtitleWeight, SegmentedCapsule<SubtitleWeight>(
          key: const ValueKey('settings.subtitleStyle.weight'),
          value: settings.subtitleWeight,
          options: [for (final w in SubtitleWeight.values) (w, w.title)],
          onChanged: (v) => settings.subtitleWeight = v,
        )),
        _row(context, context.l10n.settingsSubtitleTextColour, Row(
          spacing: 12,
          children: [
            for (final c in SubtitleColor.values)
              Semantics(
                button: true,
                label: c.title,
                selected: settings.subtitleColor == c,
                child: GestureDetector(
                  key: ValueKey('settings.subtitleStyle.color.${c.name}'),
                  behavior: HitTestBehavior.opaque,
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
                      border: Border.all(color: ink.withValues(alpha: 0.25)),
                    ),
                    alignment: Alignment.center,
                    // `Image(systemName: "checkmark").font(.caption.weight(.bold))` in black.
                    child: settings.subtitleColor == c
                        ? const SfSymbol(
                            'checkmark',
                            size: 12,
                            weight: FontWeight.w700,
                            color: Color(0xFF000000),
                            fallback: CupertinoIcons.checkmark_alt,
                          )
                        : null,
                  ),
                ),
              ),
          ],
        )),
        _row(
          context,
          context.l10n.settingsSubtitleBackground((settings.subtitleBackgroundOpacity * 100).round()),
          Row(children: [
            slider(settings.subtitleBackgroundOpacity, 0, 1, (v) => settings.subtitleBackgroundOpacity = v, divisions: 20),
          ]),
        ),
        _row(context, context.l10n.settingsSubtitleEdge, SegmentedCapsule<SubtitleEdge>(
          key: const ValueKey('settings.subtitleStyle.edge'),
          value: settings.subtitleEdge,
          options: [for (final e in SubtitleEdge.values) (e, e.title)],
          onChanged: (v) => settings.subtitleEdge = v,
        )),
        _row(context, context.l10n.settingsSubtitlePosition, Row(
          children: [
            icon('arrow.down.to.line', CupertinoIcons.arrow_down_to_line),
            slider(settings.subtitlePosition, 0, 0.4, (v) => settings.subtitlePosition = v),
            icon('arrow.up.to.line', CupertinoIcons.arrow_up_to_line),
          ],
        )),
        // `Button("Reset to default")` with `.font(.subheadline)`: plain accent text, left-aligned in the stack.
        Align(
          alignment: Alignment.centerLeft,
          child: CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: Size.zero,
            onPressed: settings.resetSubtitleStyle,
            child: Text(context.l10n.settingsCustomizeResetAction, style: IosType.subheadline.copyWith(color: palette.primary)),
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, String title, Widget content) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      Text(
        title.toUpperCase(),
        style: IosType.caption.semibold.copyWith(color: context.palette.secondaryText),
      ),
      content,
    ],
  );
}
