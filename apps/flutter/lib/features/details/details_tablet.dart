part of 'details_screen.dart';

/// The chapter cards of the tablet page: two to a row.
const tabletChapterColumns = 2;
const tabletChapterExtent = 76.0;
const tabletChapterGap = 10.0;

/// The tablet manga page v2 of [_MangaDetailsScreenState] (the approved redesign): the backdrop header with Continue and
/// one action row, the pinned bar, a quick row, two columns of chapter cards and the chapter scrubber.
extension _TabletManga on _MangaDetailsScreenState {
  Widget _tabletManga({
    required DetailsState state,
    required ChapterRecord? next,
    required bool started,
    required List<ChapterRecord> shown,
    required List<String> trackedBy,
    required TitlePageLayout layout,
    required Map<String, String> headers,
    required String sourceName,
    required String displayTitle,
    required List<Widget> notices,
    required VoidCallback showOptions,
    required List<Widget> slivers,
    required Widget trailing,
  }) {
    final palette = context.palette;
    final l10n = context.l10n;
    final manga = state.shown;
    final media = MediaQuery.of(context);
    final barBottom = media.padding.top + AdaptiveLayout.titlePinnedBarHeight;
    final flags = state.flags;
    final unread = state.chapters.where((c) => !c.read).length;

    String number(ChapterRecord c) {
      final n = c.chapterNumber;
      return n == n.roundToDouble() ? n.toInt().toString() : n.toString();
    }

    final nextNumber = next != null && next.isRecognizedNumber ? number(next) : null;
    final readLabel = next == null
        ? null
        : nextNumber == null
            ? (started ? l10n.coreContinueReading : l10n.coreStartReading)
            : (started ? l10n.detailsContinueChapter(nextNumber) : l10n.detailsStartChapter(nextNumber));
    final open = next == null || _selecting ? null : () => _open(state, next);
    final onLong = open;

    final card = palette.card(dark: context.isDark);
    final meta = [
      if (manga.author case final author? when author.isNotEmpty) author,
      if (manga.artist case final artist? when artist.isNotEmpty && artist != manga.author) artist,
      statusTitle(manga.status),
      if (state.chapters.isNotEmpty) l10n.detailsChaptersCount(state.chapters.length),
    ].join(' \u00b7 ');
    final cover = CoverImage(url: state.coverUrl, headers: headers, radius: 0, framed: false);

    final header = TabletTitleHeader(
      backdrop: MangaHeaderBackdrop(url: state.coverUrl, headers: headers),
      poster: cover,
      title: displayTitle,
      eyebrow: sourceName,
      meta: meta,
      synopsis: manga.description,
      actions: [
        if (readLabel != null) TabletPrimaryButton(label: readLabel, accent: palette.primary, onAccent: palette.onPrimary, onTap: open, onLongPress: onLong),
      ],
      // The phone's labelled buttons, the ones and the order Customize page picks.
      actionBar: TitleActionBar(layout: layout, card: card, items: _barItems(state, trackedBy)),
    );
    final pinned = TabletPinnedBar(
      poster: cover,
      title: displayTitle,
      subtitle: [
        l10n.detailsChaptersCount(state.chapters.length),
        if (unread > 0) l10n.detailsUnreadCount(unread),
      ].join(' \u00b7 '),
      primary: readLabel == null
          ? const SizedBox.shrink()
          : TabletPrimaryButton(label: readLabel, accent: palette.primary, onAccent: palette.onPrimary, compact: true, onTap: open),
    );

    // Where the first chapter row starts, with the row under the pinned bar as offset zero of the scrubber.
    const quickRowHeight = 72.0;
    final scrub = ChapterScrubberMath(
      count: shown.length,
      columns: tabletChapterColumns,
      rowExtent: tabletChapterExtent + tabletChapterGap,
      listTop: AdaptiveLayout.titleHeaderHeight + quickRowHeight - barBottom,
      viewport: media.size.height - barBottom,
    );
    final nextIndex = next == null ? -1 : shown.indexWhere((c) => c.id == next.id);
    void jump() {
      if (nextIndex < 0 || !_scroll.hasClients) return;
      unawaited(_scroll.animateTo(scrub.offsetOf(nextIndex), duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic));
    }

    final filtered = flags.bookmarkedFilter != TriFilter.all || state.hiddenScanlatorCount > 0;
    return TabletTitlePage(
      controller: _scroll,
      trailing: trailing,
      header: header,
      pinned: pinned,
      onRefresh: () {
        HapticFeedback.mediumImpact();
        return _model.refresh();
      },
      slivers: [
        if (notices.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(AdaptiveLayout.titleMargin, Spacing.l, AdaptiveLayout.titleMargin, 0),
            sliver: SliverToBoxAdapter(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: notices)),
          ),
        SliverToBoxAdapter(
          child: MangaQuickRow(
            jumpLabel: nextNumber == null || nextIndex < 0 ? null : l10n.detailsJumpToChapter(nextNumber),
            onJump: jump,
            newestFirst: flags.sortDescending,
            onSort: () => _model.setFlags(flags.withSortDescending(!flags.sortDescending)),
            unreadOnly: flags.unreadFilter == TriFilter.only,
            onUnread: () => _model.setFlags(flags.withUnreadFilter(flags.unreadFilter == TriFilter.only ? TriFilter.all : TriFilter.only)),
            filtered: filtered,
            onOptions: showOptions,
            busy: state.refreshing,
          ),
        ),
        ...slivers,
      ],
      overlay: Stack(children: [
        Padding(
          padding: EdgeInsets.only(top: barBottom + Spacing.l, bottom: media.padding.bottom + Spacing.xl, right: AdaptiveLayout.titleMargin / 2),
          child: Align(
            alignment: Alignment.centerRight,
            child: ChapterScrubber(controller: _scroll, math: scrub, labels: (i) => number(shown[i])),
          ),
        ),
        // Selecting chapters: Done and the count where the bar would be.
        if (_selecting)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: Container(
              height: barBottom,
              padding: EdgeInsets.fromLTRB(AdaptiveLayout.titleMargin, media.padding.top, AdaptiveLayout.titleMargin, 0),
              color: palette.background,
              child: Row(children: [
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 32),
                  onPressed: _endSelection,
                  child: Text(l10n.commonDone, style: IosType.body.semibold.copyWith(color: palette.onSurface)),
                ),
                Expanded(
                  child: Text(
                    l10n.detailsSelectedCount(_selected.length),
                    textAlign: TextAlign.center,
                    style: IosType.headline.copyWith(color: palette.onSurface),
                  ),
                ),
                const SizedBox(width: 44),
              ]),
            ),
          ),
      ]),
    );
  }
}
