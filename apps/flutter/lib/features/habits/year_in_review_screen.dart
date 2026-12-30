/// The year in review, in the recaps' style, shared as an image from the toolbar (iOS `YearInReviewView`).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../design/theme.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/large_title_page.dart';
import '../../l10n/l10n.dart';
import 'habit_widgets.dart';
import 'recap_share.dart';
import 'year_review.dart';
import '../../design/widgets/bottom_inset.dart';

final yearReviewProvider = Provider.family<YearReview, int>((ref, year) {
  final stats = ref.watch(statsRepositoryProvider);
  // Recomputed when chapters are finished or read.
  ref.watch(_yearTick);
  final from = DateTime(year).millisecondsSinceEpoch;
  final to = DateTime(year + 1).millisecondsSinceEpoch;
  final log = stats.readingLog(since: from);
  final historyTime = log.where((e) => e.lastRead < to).fold<int>(0, (a, e) => a + (e.timeRead < 0 ? 0 : e.timeRead));
  return YearReview.from(
    year: year,
    finishes: stats.chapterFinishes(from, to),
    times: stats.readingTimes(since: '${year.toString().padLeft(4, '0')}-01-01'),
    historyTime: historyTime,
  );
});

final _yearTick = StreamProvider<int>((ref) {
  var n = 0;
  return ref.watch(databaseProvider).watch({'chapter_finishes', 'reading_days', 'history'}, () => n++);
});

class YearInReviewScreen extends ConsumerStatefulWidget {
  const YearInReviewScreen({super.key, required this.year});

  final int year;

  @override
  ConsumerState<YearInReviewScreen> createState() => _YearInReviewScreenState();
}

class _YearInReviewScreenState extends ConsumerState<YearInReviewScreen> {
  bool _sharing = false;

  MangaRecord? _manga(int id) => ref.read(mangaRepositoryProvider).byId(id);

  Future<void> _share(YearReview review) async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      final covers = <int, ImageProvider>{};
      for (final s in review.topSeries) {
        final m = _manga(s.mangaId);
        final p = shareCoverProvider(m?.thumbnailUrl, m == null ? const {} : habitSourceHeaders(ref, m.source));
        if (p != null) covers[s.mangaId] = p;
      }
      final accent = context.palette.primary;
      await shareCardImage(
        context: context,
        ref: ref,
        card: YearShareCard(review: review, covers: covers, accent: accent),
        images: covers.values.toList(),
        name: context.l10n.habitsYearInReviewShareName('${widget.year}'),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final review = ref.watch(yearReviewProvider(widget.year));
    final palette = context.palette;
    return InlineTitlePage(
      title: context.l10n.habitsYearInReviewTitle('${widget.year}'),
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        onPressed: review.isEmpty || _sharing ? null : () => _share(review),
        child: _sharing
            ? const CupertinoActivityIndicator()
            : Icon(CupertinoIcons.share, semanticLabel: context.l10n.habitsShareYearInReview),
      ),
      child: CustomScrollView(
        slivers: [
          if (review.isEmpty)
            SliverToBoxAdapter(
              child: HabitEmpty(
                icon: CupertinoIcons.book,
                title: context.l10n.habitsNothingRead,
                message: context.l10n.habitsNoChaptersIn('${widget.year}'),
              ),
            )
          else
            HabitScroll(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: YearShareCard(review: review, covers: const {}, accent: palette.primary, compact: true),
              ),
              HabitSection(
                title: context.l10n.habitsTopSeries,
                icon: CupertinoIcons.rosette,
                child: HabitCard(
                  child: Column(
                    spacing: 12,
                    children: [
                      for (var i = 0; i < review.topSeries.length; i++)
                        () {
                          final s = review.topSeries[i];
                          final m = _manga(s.mangaId);
                          return Row(
                            spacing: 12,
                            children: [
                              SizedBox(width: 22, child: Text('${i + 1}', style: IosType.headline.tabular.copyWith(color: palette.onSurface))),
                              SizedBox(width: 40, child: CoverImage(url: m?.thumbnailUrl, headers: m == null ? const {} : habitSourceHeaders(ref, m.source))),
                              Expanded(child: Text(s.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface))),
                              Text(context.l10n.habitsChapterCount(s.chapters), style: IosType.caption.tabular.copyWith(color: palette.secondaryText)),
                            ],
                          );
                        }(),
                    ],
                  ),
                ),
              ),
            ]),
          const SliverBottomInset(),
        ],
      ),
    );
  }
}
