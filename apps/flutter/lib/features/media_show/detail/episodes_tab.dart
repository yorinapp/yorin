/// The Episodes tab: season chips, the count with search and display options, and the rows or tiles (port of
/// `MediaEpisodesTab`, `MediaEpisodeRow`, `SeasonPicker`).
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart' show HapticFeedback, TextInputAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/media_records.dart';
import '../../../data/downloads/download_providers.dart' show mediaDownloadCenterProvider;
import '../../../data/downloads/media_download_center.dart';
import '../../../data/downloads/media_download_models.dart' show MediaDownloadPhase;
import '../../../domain/media/media.dart' show MediaStream;
import '../../../design/adaptive_layout.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart' show Palette;
import '../../../design/widgets/ios_type.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../data/settings/setting_keys.dart' show StringKey;
import '../../../data/settings/setting_value.dart' show SettingKind;
import '../../../design/widgets/palette_extras.dart';
import '../../sources/sheet_frame.dart';
import '../media_target.dart';
import '../media_widgets.dart';
import 'episode_display.dart';
import '../../recents/row_swipe_actions.dart';
import 'media_playback.dart' show playStreamPickerProvider;
import 'media_detail_model.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/grouped_section.dart' show SectionHeaderText;
import '../../../design/widgets/sf_symbol.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../library/library_headers.dart' show LibraryUnavailableView;
import '../../downloads/media_downloads_screen.dart' show MediaDownloadButton;
import '../../../l10n/l10n.dart';

/// Starts a download of an episode (Downloads feature, P8); while null the rows show no download button. [from] is the
/// stream "Download from…" picked; null lets the download center choose.
typedef EpisodeDownloader = void Function(MediaRecord media, MediaEpisodeRecord episode, {MediaStream? from});

final episodeDownloaderProvider = Provider<EpisodeDownloader?>((ref) => null);

class EpisodeCallbacks {
  const EpisodeCallbacks({
    required this.play,
    required this.playFromStart,
    required this.chooseSource,
    this.download,
    this.chooseDownloadSource,
    this.bulkDownload,
  });

  final void Function(MediaEpisodeRecord episode) play;
  final void Function(MediaEpisodeRecord episode) playFromStart;
  final void Function(MediaEpisodeRecord episode) chooseSource;

  /// Downloads one episode (the page asks "Download from…" first when the title needs it); null hides downloads.
  final void Function(MediaEpisodeRecord episode)? download;

  /// "Download from…" again, for titles that choose where to download from; null hides it.
  final void Function(MediaEpisodeRecord episode)? chooseDownloadSource;

  /// "Download…": Next 5 / Next 10 / All unwatched / All, queued in watching order.
  final void Function(EpisodeBulkDownload choice)? bulkDownload;
}

/// The tab as a sliver, for the scaffold's scroll view.
class MediaEpisodesTab extends ConsumerStatefulWidget {
  const MediaEpisodesTab({super.key, required this.target, required this.callbacks});
  final MediaTarget target;
  final EpisodeCallbacks callbacks;

  @override
  ConsumerState<MediaEpisodesTab> createState() => _MediaEpisodesTabState();
}

class _MediaEpisodesTabState extends ConsumerState<MediaEpisodesTab> {
  bool _searching = false;
  final _search = TextEditingController();
  EpisodeDisplay? _display;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  EpisodeDisplayStore get _store => EpisodeDisplayStore(ref.read(settingsStoreProvider).value);

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(mediaDetailProvider(widget.target));
    final model = ref.read(mediaDetailProvider(widget.target).notifier);
    final palette = context.palette;
    _display ??= _store.get(model.displayKey);
    final display = _display!;
    final rows = display.apply(model.decoratedEpisodes, state.query);
    final seasons = model.seasons;
    final shown = model.shownSeason;
    final downloader = ref.watch(episodeDownloaderProvider);
    // iOS counts every episode of the shown season, whatever the filters hide.
    final count = model.decoratedEpisodes.length;
    return SliverMainAxisGroup(slivers: [
      if (seasons.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 14),
            child: SeasonPicker(
              seasons: seasons,
              counts: model.seasonEpisodeCounts,
              selected: shown,
              onPick: model.pickSeason,
              nameOf: (season) => model.seasonName(season, context.l10n),
              posterOf: (season) => state.info?.tmdb?.seasonArt[season.toInt()]?.posterUrl ?? model.coverUrl,
            ),
          ),
        ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 10, 4),
          child: Column(children: [
            Row(children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(context.l10n.mediaEpisodeCount(count),
                      style: IosType.headline.copyWith(color: palette.onSurface)),
                ),
              ),
              if (state.loading) const Padding(padding: EdgeInsets.only(left: 6), child: CupertinoActivityIndicator(radius: 8)),
              ...[
                if (model.media != null && count > 0 && widget.callbacks.bulkDownload != null)
                  YorinMenuButton(
                    semanticLabel: context.l10n.mediaDownloadEllipsis,
                    entries: () => [
                      YorinMenuHeader(context.l10n.mediaDownload),
                      for (final choice in EpisodeBulkDownload.values)
                        YorinMenuAction(label: choice.label(context.l10n), onTap: () => widget.callbacks.bulkDownload!(choice)),
                      const YorinMenuDivider(),
                      YorinMenuAction(
                        label: context.l10n.mediaSelectEpisodes,
                        icon: CupertinoIcons.checkmark_circle,
                        symbol: 'checkmark.circle',
                        onTap: model.startSelecting,
                      ),
                    ],
                    child: _IconGlyph(icon: CupertinoIcons.arrow_down_circle, label: context.l10n.mediaDownloadEllipsis),
                  ),
                _IconAction(
                  icon: _searching ? CupertinoIcons.xmark : CupertinoIcons.search,
                  label: _searching ? context.l10n.mediaCloseSearch : context.l10n.mediaSearchEpisodes,
                  onTap: () => setState(() {
                    _searching = !_searching;
                    if (!_searching) {
                      _search.clear();
                      model.setQuery('');
                    }
                  }),
                ),
                _IconAction(
                  icon: CupertinoIcons.slider_horizontal_3,
                  label: context.l10n.mediaDisplayOptions,
                  onTap: () => _showOptions(context, model, display),
                ),
              ],
            ]),
            // iOS: a 40-point capsule, "Episode number or title".
            if (_searching)
              Padding(
                padding: const EdgeInsets.only(top: 4, right: 10, bottom: 6),
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: ShapeDecoration(color: palette.onSurface.withValues(alpha: 0.07), shape: const StadiumBorder()),
                  child: Row(children: [
                    Icon(CupertinoIcons.search, size: 15, color: palette.secondaryText),
                    const SizedBox(width: 8),
                    Expanded(
                      child: CupertinoTextField.borderless(
                        controller: _search,
                        autofocus: true,
                        autocorrect: false,
                        padding: EdgeInsets.zero,
                        textInputAction: TextInputAction.search,
                        placeholder: context.l10n.mediaEpisodeSearchPlaceholder,
                        placeholderStyle: IosType.subheadline.copyWith(color: palette.secondaryText),
                        style: IosType.subheadline.copyWith(color: palette.onSurface),
                        onChanged: model.setQuery,
                      ),
                    ),
                  ]),
                ),
              ),
          ]),
        ),
      ),
      // iOS: `ContentUnavailableView("No episodes yet", systemImage: "film")`, only once the title is stored and
      // nothing is loading.
      if (state.episodes.isEmpty)
        if (!state.loading && model.media != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: LibraryUnavailableView(
                icon: CupertinoIcons.film,
                iconWidget: SfSymbol('film', size: 42, color: palette.secondaryText, fallback: CupertinoIcons.film),
                title: context.l10n.mediaNoEpisodesYet,
                message: context.l10n.mediaPullToCheckAgain,
              ),
            ),
          )
        else
          const SliverToBoxAdapter(child: SizedBox.shrink())
      else if (rows.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            // iOS: `.frame(maxWidth: .infinity)` and `.padding(.vertical, 40)`.
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Center(child: Text(context.l10n.mediaNoEpisodesMatch, style: IosType.subheadline.copyWith(color: palette.secondaryText))),
          ),
        )
      else if (display.grid)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
          // iOS: five flexible columns, 10 points apart.
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 5,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, i) => _tile(context, state, model, rows[i]),
              childCount: rows.length,
            ),
          ),
        )
      else if (AdaptiveLayout.isPadRegular(context) && MediaQuery.sizeOf(context).width >= 620)
        // The tablet: the episodes as cards, two to a row (the approved redesign).
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisExtent: 96,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
            ),
            itemCount: rows.length,
            itemBuilder: (context, i) => DecoratedBox(
              decoration: BoxDecoration(color: palette.card(dark: context.isDark), borderRadius: BorderRadius.circular(14)),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Align(alignment: Alignment.center, child: _row(context, state, model, rows[i], display, downloader)),
              ),
            ),
          ),
        )
      else
        SliverList.builder(
          itemCount: rows.length,
          itemBuilder: (context, i) => _row(context, state, model, rows[i], display, downloader),
        ),
    ]);
  }

  Widget _row(BuildContext context, MediaDetailState state, MediaDetailModel model, ShowEpisode row,
      EpisodeDisplay display, EpisodeDownloader? downloader) {
    final selecting = state.selecting;
    final download = downloader == null || model.media == null ? null : widget.callbacks.download;
    final e = row.record;
    final palette = context.palette;
    final downloaded = _downloadedItem(e.id);
    // iOS `MediaSwipeRow`: swipe right for Watched / Unwatched, left for Download or Delete download.
    return RowSwipeActions(
      key: ValueKey('episode-${row.id}'),
      leading: [
        RowSwipeAction(
          label: e.seen ? context.l10n.mediaUnwatched : context.l10n.mediaWatched,
          icon: e.seen ? CupertinoIcons.eye_slash : CupertinoIcons.checkmark_circle,
          color: e.seen ? CupertinoColors.systemGrey : palette.primary,
          onTap: () => model.setSeen([row.id], !e.seen),
        ),
      ],
      trailing: [
        if (downloaded != null)
          RowSwipeAction(
            label: context.l10n.commonDelete,
            icon: CupertinoIcons.trash,
            color: CupertinoColors.systemRed,
            onTap: () => unawaited(_center?.delete(downloaded)),
          )
        else if (download != null)
          RowSwipeAction(
            label: context.l10n.mediaDownload,
            icon: CupertinoIcons.arrow_down_circle,
            color: CupertinoColors.systemGrey,
            onTap: () => download(e),
          ),
      ],
      child: YorinContextMenu(
        entries: () => _menu(context, model, row),
        onTap: () => _tapped(model, state, row),
        cornerRadius: 0,
        child: EpisodeRowView(
          row: row,
          fallbackArt: model.anilist?.banner ?? model.backdropUrl,
          showAirDate: display.showAirDates,
          showRating: display.showRatings,
          selected: selecting ? state.selected.contains(row.id) : null,
          onDownload: download == null ? null : () => download(e),
          onChooseDownloadSource: _canDownloadFrom(model) ? () => widget.callbacks.chooseDownloadSource!(e) : null,
        ),
      ),
    );
  }

  /// Whether "Download from…" is offered (a title that chooses where to download from, with a downloader).
  bool _canDownloadFrom(MediaDetailModel model) =>
      widget.callbacks.chooseDownloadSource != null &&
      model.media != null &&
      ref.read(episodeDownloaderProvider) != null &&
      ref.read(playStreamPickerProvider) != null;

  /// Plays, or ticks the episode while selecting (with a selection haptic, as iOS).
  void _tapped(MediaDetailModel model, MediaDetailState state, ShowEpisode row) {
    if (!state.selecting) {
      widget.callbacks.play(row.record);
      return;
    }
    HapticFeedback.selectionClick();
    model.toggleSelected(row.id);
  }

  MediaDownloadCenter? get _center => ref.read(mediaDownloadCenterProvider).value;

  /// The id of [episodeId]'s finished download, for the swipe's Delete.
  String? _downloadedItem(int? episodeId) {
    final center = _center;
    if (center == null || episodeId == null) return null;
    for (final item in center.items) {
      if (item.episodeId == episodeId && item.phase == MediaDownloadPhase.downloaded) return item.id;
    }
    return null;
  }

  Widget _tile(BuildContext context, MediaDetailState state, MediaDetailModel model, ShowEpisode row) {
    final palette = context.palette;
    final selected = state.selected.contains(row.id);
    final number = ShowEpisode.episodeNumberLabel(row.record).split(' ').last.substring(1);
    // iOS: a tap plays (or ticks while selecting); a long press chooses the source.
    return GestureDetector(
      onTap: () => _tapped(model, state, row),
      onLongPress: () {
        HapticFeedback.mediumImpact();
        widget.callbacks.chooseSource(row.record);
      },
      child: Semantics(
        button: true,
        label: [context.l10n.mediaEpisodeNumber(number), if (row.record.filler) context.l10n.mediaFiller, if (row.record.seen) context.l10n.mediaWatched].join(', '),
        customSemanticsActions: {CustomSemanticsAction(label: context.l10n.mediaChooseSource): () => widget.callbacks.chooseSource(row.record)},
        excludeSemantics: true,
        child: Container(
          decoration: ShapeDecoration(
            color: palette.onSurface.withValues(alpha: 0.07),
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(12),
              side: state.selecting && selected ? BorderSide(color: palette.primary, width: 3) : BorderSide.none,
            ),
          ),
          child: Stack(alignment: Alignment.center, children: [
            Opacity(
              opacity: row.record.seen ? 0.4 : 1,
              child: Text(number,
                  style: IosType.body.semibold.copyWith(color: palette.onSurface)),
            ),
            if (row.record.seen)
              Positioned(top: 6, right: 6, child: Icon(CupertinoIcons.checkmark, size: 9, color: palette.secondaryText))
            else if (row.record.filler)
              Positioned(
                top: 7,
                right: 7,
                child: Container(width: 6, height: 6, decoration: const BoxDecoration(color: Color(0xFFFF9500), shape: BoxShape.circle)),
              ),
            if (row.progress > 0)
              Positioned(left: 8, right: 8, bottom: 6, child: MediaProgressBar(value: row.progress, tint: palette.primary, height: 3)),
          ]),
        ),
      ),
    );
  }

  /// The episode's context menu (`MediaEpisodesTab.menu`): play, sources, watched state, select.
  List<YorinMenuEntry> _menu(BuildContext context, MediaDetailModel model, ShowEpisode row) {
    final e = row.record;
    final chooseDownloadSource = widget.callbacks.chooseDownloadSource;
    final canDownloadFrom = chooseDownloadSource != null &&
        model.media != null && ref.read(episodeDownloaderProvider) != null && ref.read(playStreamPickerProvider) != null;
    return [
      YorinMenuAction(label: context.l10n.mediaPlay, icon: CupertinoIcons.play_fill, symbol: 'play.fill', onTap: () => widget.callbacks.play(e)),
      if (e.positionMs > 0)
        YorinMenuAction(
          label: context.l10n.mediaPlayFromStart,
          icon: CupertinoIcons.backward_end_fill,
          symbol: 'backward.end.fill',
          onTap: () => widget.callbacks.playFromStart(e),
        ),
      YorinMenuAction(
        label: context.l10n.mediaChooseSourceEllipsis,
        icon: CupertinoIcons.square_stack_3d_up,
        symbol: 'server.rack',
        onTap: () => widget.callbacks.chooseSource(e),
      ),
      if (canDownloadFrom)
        YorinMenuAction(
          label: context.l10n.mediaDownloadFromEllipsis,
          icon: CupertinoIcons.arrow_down_circle,
          symbol: 'arrow.down.circle',
          onTap: () => chooseDownloadSource(e),
        ),
      const YorinMenuDivider(),
      YorinMenuAction(
        label: e.seen ? context.l10n.mediaMarkUnwatched : context.l10n.mediaMarkWatched,
        icon: e.seen ? CupertinoIcons.eye_slash : CupertinoIcons.eye,
        symbol: e.seen ? 'eye.slash' : 'eye',
        onTap: () => model.setSeen([row.id], !e.seen),
      ),
      YorinMenuAction(
        label: context.l10n.mediaMarkPreviousAsWatched,
        icon: CupertinoIcons.checkmark_alt_circle,
        symbol: 'text.badge.checkmark',
        onTap: () => model.markPreviousSeen(e),
      ),
      if (!ref.read(mediaDetailProvider(widget.target)).selecting) ...[
        const YorinMenuDivider(),
        YorinMenuAction(
          label: context.l10n.mediaSelect,
          icon: CupertinoIcons.checkmark_circle,
          symbol: 'checkmark.circle',
          onTap: () {
            model.startSelecting();
            if (e.id != null) model.toggleSelected(e.id!);
          },
        ),
      ],
    ];
  }

  void _showOptions(BuildContext context, MediaDetailModel model, EpisodeDisplay current) {
    showSourcesSheet<void>(
      context,
      title: context.l10n.mediaDisplayOptions,
      heightFactor: 0.7,
      builder: (_) => _DisplayOptions(
        initial: current,
        own: _store.hasOwn(model.displayKey),
        onChanged: (d) {
          setState(() => _display = d);
          _store.set(model.displayKey, d);
        },
        onUseForAll: (d) {
          HapticFeedback.lightImpact();
          setState(() => _display = d);
          _store.setDefault(model.displayKey, d);
        },
      ),
    );
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: _IconGlyph(icon: icon, label: label),
        ),
      );
}

/// A header icon: 17 pt in a 40 pt square, as `MediaEpisodesTab.header`.
class _IconGlyph extends StatelessWidget {
  const _IconGlyph({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
        label: label,
        child: SizedBox(width: 40, height: 40, child: Icon(icon, size: 19, color: context.palette.onSurface)),
      );
}

/// "Download…" (iOS `EpisodeBulkDownload`): the next 5 or 10 to watch, every unwatched episode, or all.
enum EpisodeBulkDownload {
  next5('Next 5'),
  next10('Next 10'),
  unwatched('All unwatched'),
  all('All');

  const EpisodeBulkDownload(this.title);

  /// The English name, for logs; the menu shows [label].
  final String title;

  String label(L10n l10n) => switch (this) {
        next5 => l10n.mediaBulkNext5,
        next10 => l10n.mediaBulkNext10,
        unwatched => l10n.mediaBulkAllUnwatched,
        all => l10n.mediaBulkAll,
      };

  /// The episodes to queue, by id, in [entries]' (watching) order. Next 5 / Next 10: the unwatched episodes after
  /// the last watched one (from the start when none is); the ones already downloaded count toward N but aren't
  /// queued again.
  List<int> episodes(List<BulkEntry> entries) {
    final chosen = switch (this) {
      EpisodeBulkDownload.next5 => upNext(entries).take(5),
      EpisodeBulkDownload.next10 => upNext(entries).take(10),
      EpisodeBulkDownload.unwatched => entries.where((e) => !e.seen),
      EpisodeBulkDownload.all => entries,
    };
    return [for (final e in chosen) if (!e.downloaded) e.id];
  }

  /// The unwatched episodes after the last watched one.
  static List<BulkEntry> upNext(List<BulkEntry> entries) {
    final last = entries.lastIndexWhere((e) => e.seen);
    return entries.skip(last + 1).where((e) => !e.seen).toList();
  }

  /// "Download selected": the picked episodes in watching order, skipping the downloaded ones.
  static List<int> selected(Set<int> ids, List<BulkEntry> entries) =>
      [for (final e in entries) if (ids.contains(e.id) && !e.downloaded) e.id];
}

/// One episode as "Download…" sees it: queued and downloaded ones aren't queued again (a failed one is).
class BulkEntry {
  const BulkEntry({required this.id, required this.seen, this.downloaded = false});
  final int id;
  final bool seen;
  final bool downloaded;
}

/// [episodes] in watching order (season, then number).
List<MediaEpisodeRecord> watchingOrder(List<MediaEpisodeRecord> episodes) => [...episodes]..sort((a, b) {
    final s = a.seasonNumber.compareTo(b.seasonNumber);
    return s != 0 ? s : a.episodeNumber.compareTo(b.episodeNumber);
  });

/// How a series page shows its seasons (`media.seasons.style`): poster cards, or plain text tabs.
enum SeasonPickerStyle {
  cards,
  tabs;

  static const key = StringKey('media.seasons.style', SettingKind.string, 'cards', synced: false);

  static SeasonPickerStyle of(String raw) => raw == 'tabs' ? tabs : cards;
}

/// A series' seasons on its Episodes tab (iOS `SeasonPicker`): a "Seasons" headline with a button that switches
/// between a row of season cards (the season's poster, else the show's, its name and episode count, the picked one
/// outlined) and text tabs "Season 1 · Season 2 …". The choice is remembered, and the row opens on the picked season.
class SeasonPicker extends ConsumerStatefulWidget {
  const SeasonPicker({
    super.key,
    required this.seasons,
    required this.counts,
    required this.selected,
    required this.onPick,
    required this.nameOf,
    required this.posterOf,
  });
  final List<double> seasons;
  final Map<double, int> counts;
  final double? selected;
  final ValueChanged<double> onPick;
  final String Function(double) nameOf;
  final String? Function(double) posterOf;

  static const cardWidth = 96.0;

  @override
  ConsumerState<SeasonPicker> createState() => _SeasonPickerState();
}

class _SeasonPickerState extends ConsumerState<SeasonPicker> {
  final _controller = ScrollController();
  final _keys = <double, GlobalKey>{};
  SeasonPickerStyle? _style;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(animated: false));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// iOS `proxy.scrollTo(selected, anchor: .center)`.
  void _reveal({bool animated = true}) {
    final selected = widget.selected;
    final context = selected == null ? null : _keys[selected]?.currentContext;
    if (context == null || !mounted) return;
    Scrollable.ensureVisible(
      context,
      alignment: 0.5,
      duration: animated ? const Duration(milliseconds: 250) : Duration.zero,
    );
  }

  void _toggleStyle(SeasonPickerStyle style) {
    HapticFeedback.lightImpact();
    final next = style == SeasonPickerStyle.cards ? SeasonPickerStyle.tabs : SeasonPickerStyle.cards;
    setState(() => _style = next);
    unawaited(ref.read(settingsStoreProvider).value?.set(SeasonPickerStyle.key, next.name));
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(animated: false));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final style = _style ??
        SeasonPickerStyle.of(ref.read(settingsStoreProvider).value?.get(SeasonPickerStyle.key) ?? 'cards');
    final cards = style == SeasonPickerStyle.cards;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.only(left: 20, right: 12),
        child: Row(children: [
          Semantics(header: true, child: Text(context.l10n.mediaSeasons, style: IosType.headline.copyWith(color: palette.onSurface))),
          const Spacer(),
          Semantics(
            button: true,
            label: cards ? context.l10n.mediaShowSeasonsAsText : context.l10n.mediaShowSeasonsAsCards,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _toggleStyle(style),
              child: SizedBox(
                width: 36,
                height: 30,
                child: Icon(
                  cards ? CupertinoIcons.textformat : CupertinoIcons.rectangle_grid_1x2,
                  size: 15,
                  weight: 500,
                  color: palette.secondaryText,
                ),
              ),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      SingleChildScrollView(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, season) in widget.seasons.indexed) ...[
            if (i > 0) SizedBox(width: cards ? 12 : 8),
            KeyedSubtree(
              key: _keys.putIfAbsent(season, GlobalKey.new),
              child: Semantics(
                button: true,
                selected: season == widget.selected,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.onPick(season);
                  },
                  child: cards ? _card(season, palette) : _tab(season, palette),
                ),
              ),
            ),
          ],
        ]),
      ),
    ]);
  }

  Widget _card(double season, Palette palette) {
    final selected = season == widget.selected;
    final count = widget.counts[season] ?? 0;
    final name = widget.nameOf(season);
    return SizedBox(
      width: SeasonPicker.cardWidth,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Opacity(
          opacity: selected ? 1 : 0.75,
          child: Stack(children: [
            MediaPoster(title: name, coverUrl: widget.posterOf(season)),
            Positioned.fill(
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  shape: RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: BorderSide(
                      color: selected ? palette.primary : const Color(0x00000000),
                      width: 3,
                      strokeAlign: BorderSide.strokeAlignInside,
                    ),
                  ),
                ),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 4),
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: IosType.subheadline.copyWith(
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? palette.primary : palette.onSurface,
          ),
        ),
        const SizedBox(height: 4),
        Text(context.l10n.mediaEpisodeCount(count), style: IosType.caption.copyWith(color: palette.secondaryText)),
      ]),
    );
  }

  Widget _tab(double season, Palette palette) {
    final selected = season == widget.selected;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: selected ? palette.primary : palette.onSurface.withValues(alpha: 0.07),
      ),
      child: Text(
        MediaDetailModel.seasonTitle(season, context.l10n),
        style: IosType.subheadline.semibold.copyWith(color: selected ? palette.onPrimary : palette.onSurface),
      ),
    );
  }
}

/// One episode as a row (`MediaEpisodeRow`).
class EpisodeRowView extends StatelessWidget {
  const EpisodeRowView({
    super.key,
    required this.row,
    this.fallbackArt,
    this.showAirDate = false,
    this.showRating = true,
    this.selected,
    this.onDownload,
    this.onChooseDownloadSource,
  });

  final ShowEpisode row;
  final String? fallbackArt;
  final bool showAirDate;
  final bool showRating;
  final bool? selected;
  final VoidCallback? onDownload;

  /// "Download from…" (the idle button's long press) and "Download from another source…" (a failed download).
  final VoidCallback? onChooseDownloadSource;

  String? _detail(L10n l10n) {
    final parts = <String>[];
    if (row.durationMs > 0) {
      if (row.record.positionMs > 0 && !row.record.seen && row.durationMs > row.record.positionMs) {
        parts.add(l10n.mediaTimeLeft(MediaCountdown.leftText(row.durationMs - row.record.positionMs)));
      } else {
        parts.add(l10n.mediaMinutes((row.durationMs ~/ 60000).clamp(1, 1 << 30)));
      }
    }
    final d = row.airDate;
    if (showAirDate && d != null) parts.add(l10n.mediaAirDate(d));
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final seen = row.record.seen;
    final rating = showRating ? row.rating : null;
    final detail = _detail(context.l10n);
    return Semantics(
      button: true,
      label: [
        row.heading.replaceAll('·', ' '),
        if (row.record.filler) context.l10n.mediaFiller,
        if (rating != null) context.l10n.mediaRated(rating.toStringAsFixed(1)),
        ?detail,
        if (seen) context.l10n.mediaWatched,
      ].join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(left: 20, right: 10, top: 9, bottom: 9),
        child: Row(children: [
          if (selected != null) ...[
            Icon(selected! ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                size: 22, color: selected! ? palette.primary : palette.secondaryText),
            const SizedBox(width: 14),
          ],
          SizedBox(
            width: 128,
            child: Stack(alignment: Alignment.center, children: [
              Opacity(opacity: seen ? 0.5 : 1, child: MediaStill(url: row.still ?? fallbackArt, seed: row.title, radius: 8)),
              if (row.progress > 0)
                Positioned(left: 6, right: 6, bottom: 5, child: MediaProgressBar(value: row.progress, tint: palette.primary, height: 3)),
              if (seen) const Icon(CupertinoIcons.checkmark_circle_fill, size: 24, color: Color(0xFFFFFFFF)),
            ]),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(row.heading,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.subheadline.semibold.copyWith(color: seen ? palette.secondaryText : palette.onSurface)),
              if (row.record.filler || detail != null || rating != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (row.record.filler) TagCapsule(text: context.l10n.mediaFiller, tint: Color(0xFFFF9500), filled: true),
                    if (rating != null)
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(CupertinoIcons.star_fill, size: 11, color: Color(0xFFFFCC00)),
                        const SizedBox(width: 3),
                        Text(rating.toStringAsFixed(1), style: IosType.caption.semibold.copyWith(color: palette.onSurface)),
                      ]),
                    if (detail != null) Text(detail, maxLines: 1, style: IosType.caption.copyWith(color: palette.secondaryText)),
                  ]),
                ),
            ]),
          ),
          // iOS `MediaEpisodeDownloadButton`: the download's live glyph and its menu once started.
          if (onDownload != null) ...[
            const SizedBox(width: 4),
            MediaDownloadButton(episodeId: row.id, onStart: onDownload!, chooseSource: onChooseDownloadSource),
          ],
        ]),
      ),
    );
  }
}

class _DisplayOptions extends StatefulWidget {
  const _DisplayOptions({required this.initial, required this.own, required this.onChanged, required this.onUseForAll});
  final EpisodeDisplay initial;
  final bool own;
  final ValueChanged<EpisodeDisplay> onChanged;
  final ValueChanged<EpisodeDisplay> onUseForAll;

  @override
  State<_DisplayOptions> createState() => _DisplayOptionsState();
}

class _DisplayOptionsState extends State<_DisplayOptions> {
  late EpisodeDisplay _d = widget.initial;
  late bool _own = widget.own;

  void _set(EpisodeDisplay d) {
    setState(() {
      _d = d;
      _own = true;
    });
    widget.onChanged(d);
  }

  /// iOS `MediaEpisodeOptionsSheet`: a Form with Sort, Layout, Show and Filter, the Filter footer saying whose
  /// options these are, with "Use for all titles" while the title has its own.
  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(36, 0, 36, 6),
          child: SectionHeaderText(text),
        );
    Widget section(String title, List<Widget> rows, {Widget? footer}) => Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            header(title),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              decoration: ShapeDecoration(color: card, shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14))),
              child: Column(children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) Container(height: 0.5, margin: const EdgeInsets.only(left: 16), color: palette.separator),
                  rows[i],
                ],
              ]),
            ),
            ?footer,
          ]),
        );
    Widget switchRow(String label, bool value, ValueChanged<bool> onChanged) => Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.only(left: 16, right: 12),
          child: Row(children: [
            Expanded(child: Text(label, style: IosType.body.copyWith(color: palette.onSurface))),
            CupertinoSwitch(value: value, onChanged: onChanged),
          ]),
        );
    Widget segmented(Map<bool, String> labels, bool value, ValueChanged<bool> onChanged) => Padding(
          padding: const EdgeInsets.all(8),
          child: SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<bool>(
              groupValue: value,
              children: {for (final e in labels.entries) e.key: Text(e.value)},
              onValueChanged: (v) => onChanged(v ?? false),
            ),
          ),
        );
    return ListView(padding: const EdgeInsets.only(top: 8, bottom: 24).plusBottomInset(context), children: [
      section(context.l10n.mediaOptionsSort, [segmented({false: context.l10n.mediaOldestFirst, true: context.l10n.mediaNewestFirst}, _d.descending, (v) => _set(_d.copyWith(descending: v)))]),
      section(context.l10n.mediaOptionsLayout, [segmented({false: context.l10n.mediaLayoutList, true: context.l10n.mediaLayoutGrid}, _d.grid, (v) => _set(_d.copyWith(grid: v)))]),
      section(context.l10n.mediaOptionsShow, [
        switchRow(context.l10n.mediaAirDates, _d.showAirDates, (v) => _set(_d.copyWith(showAirDates: v))),
        switchRow(context.l10n.mediaEpisodeRatings, _d.showRatings, (v) => _set(_d.copyWith(showRatings: v))),
      ]),
      section(
        context.l10n.mediaOptionsFilter,
        [
          switchRow(context.l10n.mediaHideWatched, _d.hideWatched, (v) => _set(_d.copyWith(hideWatched: v))),
          switchRow(context.l10n.mediaHideFiller, _d.hideFiller, (v) => _set(_d.copyWith(hideFiller: v))),
        ],
        footer: Padding(
          padding: const EdgeInsets.fromLTRB(36, 6, 36, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              _own ? context.l10n.mediaOptionsSavedForTitle : context.l10n.mediaOptionsFollowDefault,
              style: IosType.footnote.copyWith(color: palette.secondaryText),
            ),
            if (_own)
              CupertinoButton(
                padding: const EdgeInsets.only(top: 12),
                minimumSize: Size.zero,
                onPressed: () {
                  widget.onUseForAll(_d);
                  setState(() => _own = false);
                },
                child: Text(context.l10n.mediaUseForAllTitles, style: IosType.subheadline.semibold.copyWith(color: palette.primary)),
              ),
          ]),
        ),
      ),
    ]);
  }
}
