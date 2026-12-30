/// One period's full recap (iOS `RecapDetailView`): the headline card, top series with covers, reading by day and
/// time of day, genres, new and finished series, and the comparison with the period before. Shared as an image.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/yorin_database.dart';
import '../../design/theme.dart';
import '../../design/widgets/large_title_page.dart';
import '../../l10n/l10n.dart';
import 'habit_settings.dart';
import 'habit_widgets.dart';
import 'recap_cards.dart';
import 'recap_models.dart';
import 'recap_share.dart';
import '../../design/widgets/bottom_inset.dart';

class RecapDetailScreen extends ConsumerStatefulWidget {
  const RecapDetailScreen({super.key, required this.period, this.library, this.recap});

  final RecapPeriod period;

  /// Already loaded by the recaps list; loaded here when opened from Recents.
  final RecapLibrary? library;

  /// Already worked out by the recaps list (this week's and month's tiles).
  final Recap? recap;

  @override
  ConsumerState<RecapDetailScreen> createState() => _RecapDetailScreenState();
}

class _RecapDetailScreenState extends ConsumerState<RecapDetailScreen> {
  bool _sharing = false;

  /// The recap, worked out off the UI thread; null until it is there (a moment, during the slide).
  Recap? _recap;
  void Function()? _stopWatching;
  int _loads = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(recapsSeenProvider.notifier).markSeen(widget.period.key));
    _recap = widget.recap;
    final db = ref.read(databaseProvider);
    if (_recap == null) unawaited(_load(db, library: widget.library));
    // Reading elsewhere (another device's sync, a finish) changes the recap: read it again, from the database.
    _stopWatching = onRecapTablesChanged(db, () => unawaited(_load(db)));
  }

  Future<void> _load(YorinDatabase db, {RecapLibrary? library}) async {
    final load = ++_loads;
    final recap = await loadRecap(db, widget.period, library: library);
    if (mounted && load == _loads) setState(() => _recap = recap);
  }

  @override
  void dispose() {
    _stopWatching?.call();
    super.dispose();
  }

  Future<void> _share(Recap recap) async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      final covers = <int, ImageProvider>{};
      for (final s in recap.topSeries.take(shareCoverCount)) {
        final m = recap.manga[s.mangaId];
        final p = shareCoverProvider(m?.thumbnailUrl, m == null ? const {} : habitSourceHeaders(ref, m.source));
        if (p != null) covers[s.mangaId] = p;
      }
      final accent = context.palette.primary;
      await shareCardImage(
        context: context,
        ref: ref,
        card: RecapShareCard(recap: recap, covers: covers, accent: accent),
        images: covers.values.toList(),
        name: context.l10n.habitsRecapShareName(recap.period.kind.noun, recap.period.title()),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recap = _recap;
    return InlineTitlePage(
      title: widget.period.relativeTitle(),
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        onPressed: recap == null || recap.isEmpty || _sharing ? null : () => _share(recap),
        child: _sharing
            ? const CupertinoActivityIndicator()
            : Icon(CupertinoIcons.share, semanticLabel: context.l10n.habitsShareRecap),
      ),
      child: CustomScrollView(
        slivers: [
          if (recap == null)
            const SliverToBoxAdapter(child: SizedBox.shrink())
          else if (recap.isEmpty)
            SliverToBoxAdapter(
              child: HabitEmpty(
                icon: CupertinoIcons.book,
                title: context.l10n.habitsNothingRead,
                message: context.l10n.habitsNoChaptersThis(widget.period.kind.noun),
              ),
            )
          else
            HabitScroll(children: [RecapSections(recap: recap)]),
          const SliverBottomInset(),
        ],
      ),
    );
  }
}
