/// See all on TV (`docs/design/see-all/a-tv-seeall-*`): the row's list as a D-pad grid under its filter buttons; each
/// opens a side panel, and Back closes it.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/tokens.dart';
import '../../design/tv/tv.dart';
import '../../design/tv/tv_indexed_focus.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';
import '../media_show/discover/see_all/see_all_feed.dart';
import '../media_show/discover/see_all/see_all_model.dart';
import 'tv_items.dart';
import 'tv_pages.dart' show TvCatalogHost;
import 'tv_widgets.dart';

/// Pushes the grid over the shell.
void openTvSeeAll(BuildContext context, SeeAllFeed feed) {
  // The section's accent goes with it: the page is above the shell that sets it.
  final accent = TvAccent.of(context);
  Navigator.of(context, rootNavigator: true)
      .push(YorinPageRoute<void>(builder: (_) => TvSeeAllPage(feed: feed, accent: accent)));
}

class TvSeeAllPage extends StatelessWidget {
  const TvSeeAllPage({super.key, required this.feed, required this.accent});
  final SeeAllFeed feed;
  final Color accent;

  @override
  Widget build(BuildContext context) => TvShortcuts(
        child: TvAccent(
          color: accent,
          child: TvPageFrame(child: TvCatalogHost(child: _Grid(feed: feed))),
        ),
      );
}

class _Grid extends ConsumerStatefulWidget {
  const _Grid({required this.feed});
  final SeeAllFeed feed;

  @override
  ConsumerState<_Grid> createState() => _GridState();
}

class _GridState extends ConsumerState<_Grid> {
  static const columns = 7;

  late SeeAllFeed _feed = widget.feed;
  int _focused = 0;

  /// The grid of the current feed, to send focus back to its first card.
  GlobalKey<State<TvGrid>> _grid = GlobalKey();

  void _show(SeeAllFeed feed) => setState(() {
        _feed = feed;
        _focused = 0;
        _grid = GlobalKey();
      });

  Future<void> _pick(SeeAllCapsule capsule) async {
    final next = await showTvSeeAllPanel(context, title: _feed.title, capsule: capsule);
    if (next != null && mounted) _show(next);
  }

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final l10n = context.l10n;
    final state = ref.watch(seeAllProvider(_feed));
    final notifier = ref.read(seeAllProvider(_feed).notifier);
    final capsules = _feed.capsules(l10n);
    final items = TvItems(context, ref);
    final side = layout.px(72);
    // At the end of the list, Back first returns to the top.
    final toTop = state.ended && _focused >= columns;

    return PopScope(
      canPop: !toTop,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        (_grid.currentState as TvIndexedFocus<TvGrid>?)?.focusIndex(0);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(side, layout.px(54), side, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: layout.px(30),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  spacing: layout.px(24),
                  children: [
                    Flexible(
                      child: Text(
                        _feed.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: layout.px(51), fontWeight: FontWeight.w700, color: TvMetrics.text),
                      ),
                    ),
                    Text(
                      _feed.sourceName,
                      style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), color: TvMetrics.secondaryText),
                    ),
                  ],
                ),
                if (capsules.isNotEmpty)
                  Wrap(
                    spacing: layout.px(21),
                    children: [
                      for (final c in capsules)
                        TvButton(
                          label: '${c.name}: ${c.value}',
                          trailingIcon: CupertinoIcons.chevron_down,
                          highlighted: c.filled,
                          onSelect: () => unawaited(_pick(c)),
                        ),
                      if (_feed.isFiltered)
                        TvButton(label: l10n.mediaSeeAllClearFilters, onSelect: () => _show(_feed.cleared)),
                    ],
                  ),
              ],
            ),
          ),
          Expanded(child: _body(layout, state, notifier, items, side)),
        ],
      ),
    );
  }

  Widget _body(TvLayout layout, SeeAllState state, SeeAllNotifier notifier, TvItems items, double side) {
    final l10n = context.l10n;
    if (state.entries.isEmpty) {
      if (state.failed) {
        return _TvMessage(
          title: l10n.mediaCouldNotLoadRow(_feed.title),
          message: l10n.mediaSeeAllSourceError(_feed.sourceName),
          buttons: [
            TvButton(label: l10n.commonRetry, autofocus: true, onSelect: notifier.retry),
            TvButton(label: l10n.coreBack, onSelect: () => Navigator.of(context).pop()),
          ],
        );
      }
      if (state.isEmpty) {
        return _TvMessage(
          title: l10n.mediaSeeAllEmptyTitle,
          message: _feed.emptyHint(l10n),
          buttons: [
            if (_feed.isFiltered)
              TvButton(label: l10n.mediaSeeAllClearFilters, autofocus: true, onSelect: () => _show(_feed.cleared))
            else
              TvButton(label: l10n.coreBack, autofocus: true, onSelect: () => Navigator.of(context).pop()),
          ],
        );
      }
    }
    return LayoutBuilder(
      builder: (context, box) {
        final spacing = layout.px(30);
        final cell = (box.maxWidth - side * 2 - spacing * (columns - 1)) / columns;
        final height = TvCard.height(layout, cell, false);
        final loading = state.entries.isEmpty;
        return TvGrid(
          // A new filter starts at the top.
          key: _grid,
          columns: columns,
          spacing: spacing,
          itemCount: loading ? columns * 2 : state.entries.length,
          childAspectRatio: cell / height,
          padding: EdgeInsets.fromLTRB(side, layout.px(45), side, layout.px(TvMetrics.safeVertical)),
          footer: _footer(layout, state, notifier),
          itemBuilder: (context, i) {
            if (loading) return TvPlaceholderCard(width: cell, wide: false);
            final item = switch (state.entries[i]) {
              SeeAllCatalogEntry(:final media) => items.catalog(media),
              SeeAllStremioEntry(item: final preview) => items.stremio(preview),
            };
            return TvCard(
              item: item,
              width: cell,
              autofocus: i == 0,
              onFocus: (_) {
                setState(() => _focused = i);
                if (i >= state.entries.length - columns * 2) unawaited(notifier.loadMore());
              },
            );
          },
        );
      },
    );
  }

  Widget? _footer(TvLayout layout, SeeAllState state, SeeAllNotifier notifier) {
    final l10n = context.l10n;
    final small = TextStyle(fontSize: layout.px(TvSizes.cardTitle), color: TvMetrics.secondaryText);
    final child = state.failed
        ? Column(
            spacing: layout.px(20),
            children: [
              Text(l10n.mediaCouldNotLoadRow(_feed.title), style: small),
              TvButton(label: l10n.commonRetry, onSelect: notifier.retry),
            ],
          )
        : state.ended
            ? Column(
                spacing: layout.px(9),
                children: [
                  Text(l10n.mediaSeeAllEnd(state.entries.length), style: small),
                  Text(l10n.mediaSeeAllPressBack, style: small.copyWith(fontSize: layout.px(TvSizes.small))),
                ],
              )
            : null;
    if (child == null) return null;
    return Padding(padding: EdgeInsets.only(top: layout.px(50)), child: Center(child: child));
  }
}

class _TvMessage extends StatelessWidget {
  const _TvMessage({required this.title, required this.message, required this.buttons});
  final String title;
  final String message;
  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return Padding(
      padding: EdgeInsets.only(top: layout.px(165)),
      child: Align(
        alignment: Alignment.topCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: layout.px(20),
          children: [
            Text(title, style: TextStyle(fontSize: layout.px(42), fontWeight: FontWeight.w700, color: TvMetrics.text)),
            Text(message, style: TextStyle(fontSize: layout.px(27), color: TvMetrics.secondaryText)),
            Row(mainAxisSize: MainAxisSize.min, spacing: layout.px(24), children: buttons),
          ],
        ),
      ),
    );
  }
}

/// The side panel of one filter: a radio list with the current choice focused. Null when Back closed it.
Future<SeeAllFeed?> showTvSeeAllPanel(BuildContext context, {required String title, required SeeAllCapsule capsule}) =>
    showGeneralDialog<SeeAllFeed>(
      context: context,
      barrierDismissible: true,
      barrierLabel: capsule.name,
      barrierColor: const Color(0x8C000000),
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (context, _, _) {
        final layout = TvLayout.of(context);
        final focus = capsule.options.indexWhere((o) => o.selected);
        return TvShortcuts(
          child: Align(
            alignment: Alignment.centerRight,
            child: DefaultTextStyle(
              style: TextStyle(color: TvMetrics.text, fontSize: layout.px(TvRailMetrics.body), decoration: TextDecoration.none),
              child: Container(
                width: layout.px(960),
                height: double.infinity,
                color: TvMetrics.surface,
                padding: EdgeInsets.fromLTRB(layout.px(60), layout.px(60), layout.px(60), 0),
                child: FocusScope(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: TextStyle(fontSize: layout.px(23), color: TvMetrics.secondaryText)),
                      Text(capsule.name, style: TextStyle(fontSize: layout.px(45), fontWeight: FontWeight.w700)),
                      SizedBox(height: layout.px(27)),
                      Expanded(
                        child: SingleChildScrollView(
                          child: Column(
                            spacing: layout.px(6),
                            children: [
                              for (final (i, o) in capsule.options.indexed)
                                _TvPanelRow(
                                  option: o,
                                  autofocus: i == (focus < 0 ? 0 : focus),
                                  onSelect: () => Navigator.of(context).pop(o.next),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

class _TvPanelRow extends StatefulWidget {
  const _TvPanelRow({required this.option, required this.autofocus, required this.onSelect});
  final SeeAllOption option;
  final bool autofocus;
  final VoidCallback onSelect;

  @override
  State<_TvPanelRow> createState() => _TvPanelRowState();
}

class _TvPanelRowState extends State<_TvPanelRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final color = _focused ? const Color(0xFF121216) : TvMetrics.text;
    return Semantics(
      button: true,
      selected: widget.option.selected,
      child: Actions(
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onSelect())},
        child: Focus(
          autofocus: widget.autofocus,
          onFocusChange: (focused) {
            setState(() => _focused = focused);
            if (focused) Scrollable.ensureVisible(context, alignment: 0.5, duration: TvMotion.scroll);
          },
          child: GestureDetector(
            onTap: widget.onSelect,
            child: Container(
              height: layout.px(78),
              padding: EdgeInsets.symmetric(horizontal: layout.px(33)),
              decoration: BoxDecoration(
                color: _focused ? const Color(0xFFFFFFFF) : null,
                borderRadius: BorderRadius.circular(layout.px(18)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.option.label,
                      style: TextStyle(fontSize: layout.px(29), fontWeight: FontWeight.w500, color: color),
                    ),
                  ),
                  if (widget.option.selected) Icon(CupertinoIcons.checkmark_alt, size: layout.px(34), color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
