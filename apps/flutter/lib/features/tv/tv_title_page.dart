/// The title page on TV (Android `TvTitlePage.kt`): a full-bleed backdrop behind the title, facts and description, a big
/// Play (focused first), Where to watch, Library and Track, then the seasons and a row of episode stills (shows only),
/// then cast, more like this, relations and details, so a movie page has rows too.
///
/// The page only draws; the show page ([MediaDetailScreen]) hands it what it shows and what its buttons do.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../design/tokens.dart';
import '../../design/tv/tv.dart';
import '../../design/widgets/source_image.dart';
import '../../l10n/l10n.dart';
import 'tv_models.dart';
import 'tv_panels.dart';
import 'tv_search_page.dart' show TvChip;
import 'tv_widgets.dart';

/// One choice of "Watch from" (a source the title can move to).
class TvWatchChoice {
  const TvWatchChoice({required this.key, required this.name});

  final String key;
  final String name;
}

/// What the page shows.
class TvTitleData {
  const TvTitleData({
    required this.title,
    this.cover,
    this.backdrop,
    this.facts = '',
    this.genres = const [],
    this.description,
    required this.playLabel,
    this.canPlay = false,
    this.watchFromLabel,
    this.watchChoices = const [],
    this.currentWatch,
    this.canChooseAnother = false,
    this.showsSubDub = false,
    this.dub = false,
    this.inLibrary = false,
    this.offersMoveToAnime = false,
    this.tracking = false,
    this.hasTrailer = false,
    this.seasons = const [],
    this.season,
    this.episodes = const [],
    this.cast = const [],
    this.more = const [],
    this.relations = const [],
    this.details = const [],
    this.hint,
    this.logo,
    this.resumeIndex = 0,
    this.seasonPrompt,
  });

  final String title;
  final String? cover;
  final String? backdrop;

  /// "2021  ·  PG-13  ·  ★ 8.1 TMDB".
  final String facts;
  final List<String> genres;
  final String? description;
  final String playLabel;
  final bool canPlay;

  /// The "Watching from: ..." button of an anime with sources to switch to; null hides it.
  final String? watchFromLabel;
  final List<TvWatchChoice> watchChoices;
  final String? currentWatch;
  final bool canChooseAnother;
  final bool showsSubDub;
  final bool dub;
  final bool inLibrary;
  final bool offersMoveToAnime;
  final bool tracking;
  final bool hasTrailer;

  /// The source's seasons as chips; [season] is the shown one.
  final List<(double, String)> seasons;
  final double? season;
  final List<TvItem> episodes;
  final List<TvItem> cast;
  final List<TvItem> more;
  final List<TvItem> relations;
  final List<(String, String)> details;

  /// "Continue at 12:31 · Phone": another device's position, a button above Play.
  final ({String label, String caption, VoidCallback onSelect})? hint;

  /// The title's wordmark picture (Stremio's logo); the text shows while it loads and when it fails.
  final String? logo;

  /// The episode the row opens scrolled to (the one to resume).
  final int resumeIndex;

  /// An anime season the source does not have: "Not on [source]", with what to do about it.
  final ({String text, String caption, String action, bool searching, VoidCallback onSelect})? seasonPrompt;
}

/// What the buttons do; the show page's own handlers.
class TvTitleActions {
  const TvTitleActions({
    required this.onPlay,
    required this.onSources,
    required this.onToggleLibrary,
    required this.onTrack,
    required this.onDub,
    required this.onSeason,
    required this.onWatchFrom,
    this.onChooseAnother,
    this.onMoveToAnime,
    this.onTrailer,
    this.onRecommendations,
  });

  final VoidCallback onPlay;

  /// Where to watch (also held OK on Play).
  final VoidCallback onSources;
  final VoidCallback onToggleLibrary;
  final VoidCallback onTrack;
  final ValueChanged<bool> onDub;
  final ValueChanged<double> onSeason;
  final ValueChanged<String> onWatchFrom;
  final VoidCallback? onChooseAnother;
  final VoidCallback? onMoveToAnime;
  final VoidCallback? onTrailer;

  /// The full Recommendations list; null while that row is off.
  final VoidCallback? onRecommendations;
}

class TvTitlePage extends StatefulWidget {
  const TvTitlePage({super.key, required this.data, required this.actions});

  final TvTitleData data;
  final TvTitleActions actions;

  @override
  State<TvTitlePage> createState() => _TvTitlePageState();
}

class _TvTitlePageState extends State<TvTitlePage> {
  final _scroll = ScrollController();
  final _play = FocusNode(debugLabel: 'TvTitle play');
  final _library = FocusNode(debugLabel: 'TvTitle library');
  final _hint = FocusNode(debugLabel: 'TvTitle hint');

  /// The page starts on Play, or on Library while there is nothing to play yet; Play takes over once it can, unless the
  /// user moved.
  bool _moved = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusStart());
  }

  @override
  void didUpdateWidget(TvTitlePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final d = widget.data;
    final o = oldWidget.data;
    if (!_moved && (d.canPlay != o.canPlay || (d.hint == null) != (o.hint == null))) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _focusStart());
    }
  }

  void _focusStart() {
    if (!mounted || _moved) return;
    final d = widget.data;
    final node = d.hint != null && d.canPlay ? _hint : (d.canPlay ? _play : _library);
    node.requestFocus();
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _play.dispose();
    _library.dispose();
    _hint.dispose();
    super.dispose();
  }

  Future<void> _chooseSource() async {
    final d = widget.data;
    final choice = await showTvChoicePanel<String>(
      context,
      title: context.l10n.tvWatchFrom,
      choices: [for (final c in d.watchChoices) (c.key, c.name)],
    );
    if (choice != null && choice != d.currentWatch) widget.actions.onWatchFrom(choice);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final layout = TvLayout.of(context);
    final d = widget.data;
    final a = widget.actions;
    final accent = TvAccent.of(context);
    final side = layout.px(TvMetrics.safeHorizontal);
    return TvPageFrame(
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent) _moved = true;
          return KeyEventResult.ignored;
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            TvBackdrop(url: d.backdrop ?? d.cover),
            FocusTraversalGroup(
              child: SingleChildScrollView(
                controller: _scroll,
                clipBehavior: Clip.none,
                padding: EdgeInsets.only(top: layout.px(TvMetrics.safeVertical + 48), bottom: layout.px(TvMetrics.safeVertical)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(left: side),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: layout.px(1100)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _TvTitleMark(title: d.title, logo: d.logo),
                            if (d.facts.isNotEmpty)
                              Padding(
                                padding: EdgeInsets.only(top: layout.px(10)),
                                child: Text(d.facts, style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), color: TvMetrics.secondaryText)),
                              ),
                            if (d.genres.isNotEmpty)
                              Padding(
                                padding: EdgeInsets.only(top: layout.px(8)),
                                child: Text(
                                  d.genres.take(4).join('  ·  '),
                                  style: TextStyle(fontSize: layout.px(TvSizes.small + 2), color: accent),
                                ),
                              ),
                            if (d.description != null)
                              Padding(
                                padding: EdgeInsets.only(top: layout.px(24)),
                                child: Text(
                                  d.description!,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: layout.px(TvSizes.small + 2), color: TvMetrics.text.withValues(alpha: 0.85)),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    // Back on the buttons, the whole header shows again, title included.
                    Focus(
                      canRequestFocus: false,
                      skipTraversal: true,
                      onFocusChange: (focused) {
                        if (focused && _scroll.hasClients) {
                          unawaited(_scroll.animateTo(0, duration: TvMotion.scroll, curve: TvMotion.focusCurve));
                        }
                      },
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(side, layout.px(40), side, 0),
                        child: Wrap(
                          spacing: layout.px(24),
                          runSpacing: layout.px(20),
                          children: [
                            if (d.hint != null && d.canPlay)
                              TvButton(
                                label: d.hint!.label,
                                icon: CupertinoIcons.device_phone_portrait,
                                focusNode: _hint,
                                onSelect: d.hint!.onSelect,
                              ),
                            TvButton(
                              label: d.playLabel,
                              icon: CupertinoIcons.play_fill,
                              focusNode: _play,
                              enabled: d.canPlay,
                              onSelect: a.onPlay,
                              onHold: a.onSources,
                            ),
                            if (d.watchFromLabel != null && d.watchChoices.isNotEmpty) ...[
                              TvButton(
                                label: d.watchFromLabel!,
                                trailingIcon: CupertinoIcons.chevron_down,
                                onSelect: () => unawaited(_chooseSource()),
                              ),
                              if (d.canChooseAnother && a.onChooseAnother != null)
                                TvButton(label: l10n.mediaNotRightChooseAnother, onSelect: a.onChooseAnother),
                            ],
                            TvButton(
                              label: l10n.mediaWhereToWatch,
                              icon: CupertinoIcons.square_stack_3d_up,
                              enabled: d.canPlay,
                              onSelect: a.onSources,
                            ),
                            if (d.showsSubDub)
                              TvButton(label: d.dub ? l10n.mediaDub : l10n.mediaSub, onSelect: () => a.onDub(!d.dub)),
                            TvButton(
                              label: d.inLibrary ? l10n.coreInLibrary : l10n.mediaAddToLibrary,
                              icon: d.inLibrary ? CupertinoIcons.checkmark : CupertinoIcons.add,
                              focusNode: _library,
                              onSelect: a.onToggleLibrary,
                            ),
                            if (d.offersMoveToAnime && a.onMoveToAnime != null)
                              TvButton(label: l10n.mediaMoveToAnime, onSelect: a.onMoveToAnime),
                            TvButton(
                              label: d.tracking ? l10n.coreTrackingTitle : l10n.mediaTrack,
                              icon: CupertinoIcons.arrow_2_circlepath,
                              onSelect: a.onTrack,
                            ),
                            if (d.hasTrailer && a.onTrailer != null)
                              TvButton(label: l10n.mediaTrailer, icon: CupertinoIcons.film, onSelect: a.onTrailer),
                            if (a.onRecommendations != null)
                              TvButton(label: l10n.detailsSuggestionsRecommendations, icon: CupertinoIcons.sparkles, onSelect: a.onRecommendations),
                          ],
                        ),
                      ),
                    ),
                    if (d.hint != null && d.canPlay && d.hint!.caption.isNotEmpty)
                      Padding(
                        padding: EdgeInsets.only(left: side, top: layout.px(14)),
                        child: Text(d.hint!.caption, style: TextStyle(fontSize: layout.px(TvSizes.small + 2), color: TvMetrics.secondaryText)),
                      ),
                    if (d.seasons.length > 1) _seasons(layout, d, a),
                    if (d.seasonPrompt case final prompt?)
                      Padding(
                        padding: EdgeInsets.only(left: side, top: layout.px(8)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: layout.px(10),
                          children: [
                            Text(prompt.text, style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), fontWeight: FontWeight.w600, color: TvMetrics.text)),
                            Text(prompt.caption, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: layout.px(TvSizes.small + 2), color: TvMetrics.secondaryText)),
                            TvButton(label: prompt.action, icon: CupertinoIcons.search, enabled: !prompt.searching, onSelect: prompt.onSelect),
                          ],
                        ),
                      ),
                    if (d.episodes.isNotEmpty) TvTitledRow(row: TvRowData(key: 'episodes', title: l10n.mediaTabEpisodes, items: d.episodes, wide: true, initialIndex: d.resumeIndex)),
                    if (d.cast.isNotEmpty) TvTitledRow(row: TvRowData(key: 'cast', title: l10n.mediaTabCast, items: d.cast)),
                    if (d.more.isNotEmpty) TvTitledRow(row: TvRowData(key: 'more', title: l10n.mediaTabMoreLikeThis, items: d.more)),
                    if (d.relations.isNotEmpty) TvTitledRow(row: TvRowData(key: 'relations', title: l10n.mediaTabRelations, items: d.relations)),
                    if (d.details.isNotEmpty) _TvDetailsRow(rows: d.details),
                  ],
                ),
              ),
            ),
            // The accent is only read through the page's own colours.
          ],
        ),
      ),
    );
  }

  Widget _seasons(TvLayout layout, TvTitleData d, TvTitleActions a) => Padding(
        padding: EdgeInsets.fromLTRB(layout.px(TvMetrics.safeHorizontal), layout.px(32), layout.px(TvMetrics.safeHorizontal), 0),
        child: FocusTraversalGroup(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: Row(
              spacing: layout.px(12),
              children: [
                for (final (number, label) in d.seasons)
                  TvChip(label: label, selected: number == d.season, onSelect: () => a.onSeason(number)),
              ],
            ),
          ),
        ),
      );
}

/// The facts the phone's Details tab lists (format, runtime, director, rating, ...) as focusable cards.
class _TvDetailsRow extends StatelessWidget {
  const _TvDetailsRow({required this.rows});

  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final width = layout.px(340);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(left: layout.px(TvSizes.rowPad), top: layout.px(10)),
          child: Text(
            context.l10n.mediaTabDetails,
            style: TextStyle(fontSize: layout.px(TvSizes.rowTitle), fontWeight: FontWeight.w600, color: TvMetrics.text),
          ),
        ),
        TvRow(
          itemCount: rows.length,
          itemWidth: width,
          height: layout.px(190),
          itemBuilder: (context, index) => SizedBox(
            height: layout.px(140),
            child: TvFocusable(
              semanticLabel: '${rows[index].$1}: ${rows[index].$2}',
              borderRadius: BorderRadius.circular(layout.px(20)),
              child: ColoredBox(
                color: TvMetrics.raised,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: layout.px(24), vertical: layout.px(18)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        rows[index].$1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: layout.px(TvSizes.small), color: TvMetrics.secondaryText),
                      ),
                      SizedBox(height: layout.px(8)),
                      Text(
                        rows[index].$2,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), color: TvMetrics.text),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The title as its logo (the transparent wordmark), else as large text; the text also stands in while the logo loads
/// and when it fails (Android `TvTitleMark`).
class _TvTitleMark extends StatelessWidget {
  const _TvTitleMark({required this.title, required this.logo});

  final String title;
  final String? logo;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    Widget text() => Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: layout.px(64), fontWeight: FontWeight.w700, color: TvMetrics.text),
        );
    final url = logo;
    if (url == null) return text();
    return Semantics(
      label: title,
      image: true,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: layout.px(460), maxHeight: layout.px(130)),
        child: Image(
          image: sourceImageProvider(url, cacheWidth: 920),
          fit: BoxFit.contain,
          alignment: Alignment.centerLeft,
          frameBuilder: (context, child, frame, sync) => frame == null && !sync ? text() : child,
          errorBuilder: (context, error, stack) => text(),
        ),
      ),
    );
  }
}
