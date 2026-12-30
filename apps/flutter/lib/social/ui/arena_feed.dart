/// The Arena's activity feed with reactions and comments (iOS `LeagueBoardViews.swift` feed, `ArenaSocialViews.swift`).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/detent_sheet.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../features/browse/swipe_actions.dart';
import '../../l10n/l10n.dart';
import '../core/arena_snapshot.dart';
import '../core/friends_models.dart';
import '../state/social_providers.dart';
import '../state/social_stores.dart';
import 'arena_widgets.dart';
import 'player_profile.dart';

class LeagueFeedCard extends ConsumerStatefulWidget {
  const LeagueFeedCard({super.key, required this.arena, required this.snapshot});
  final ArenaSnapshot arena;
  final LeagueSnapshot snapshot;

  @override
  ConsumerState<LeagueFeedCard> createState() => _LeagueFeedCardState();
}

class _LeagueFeedCardState extends ConsumerState<LeagueFeedCard> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(arenaSocialProvider.notifier).load(widget.snapshot.feed));
  }

  @override
  void didUpdateWidget(LeagueFeedCard old) {
    super.didUpdateWidget(old);
    if (old.snapshot.feed != widget.snapshot.feed) {
      Future.microtask(() => ref.read(arenaSocialProvider.notifier).load(widget.snapshot.feed));
    }
  }

  @override
  Widget build(BuildContext context) {
    final feed = widget.snapshot.feed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ArenaSectionTitle(context.l10n.socialActivity, icon: CupertinoIcons.bolt_fill),
        const SizedBox(height: 12),
        ArenaCard(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: feed.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(Spacing.l),
                  child: Text(
                    context.l10n.socialActivityEmpty,
                    style: IosType.subheadline.copyWith(color: context.palette.secondaryText),
                  ),
                )
              : Column(
                  children: [for (final row in feed) FeedRowView(arena: widget.arena, row: row)],
                ),
        ),
      ],
    );
  }
}

class FeedRowView extends ConsumerWidget {
  const FeedRowView({super.key, required this.arena, required this.row});
  final ArenaSnapshot arena;
  final FeedRow row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final read = row.ref;
    final social = ref.watch(arenaSocialProvider);
    final reactions = read == null ? const <FeedReaction>[] : social.reactions[read] ?? const [];
    final comments = read == null ? const <FeedComment>[] : social.comments[read] ?? const [];
    final player = arena.player(row.userId);
    final l10n = context.l10n;
    final name = row.userId == arena.me ? l10n.socialYou : player?.name ?? l10n.socialSomeone;
    final mine = reactions.where((r) => r.reactorId == arena.me).firstOrNull?.emoji;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => showPlayerProfile(context, row.userId),
            child: FriendsAvatar(
              name: name,
              url: player?.avatarUrl,
              size: 30,
              color: ArenaColors.player(arena, row.userId, palette),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: _readSpans(l10n, name, row.chapterText(l10n), row.seriesTitle),
                  ),
                  style: IosType.subheadline.copyWith(color: palette.onSurface),
                ),
                Text(_ago(l10n, row.readAt, arena.now), style: IosType.caption.copyWith(color: palette.secondaryText)),
                if (read != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      for (final (emoji, count) in ArenaSocialStore.counts(reactions))
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: GestureDetector(
                            onTap: read.owner == arena.me
                                ? null
                                : () => ref.read(arenaSocialProvider.notifier).toggle(emoji, read),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                color: mine == emoji ? palette.primary.withValues(alpha: 0.2) : palette.surface,
                                border: mine == emoji ? Border.all(color: palette.primary) : null,
                              ),
                              child: Text(
                                count > 0 ? '$emoji $count' : emoji,
                                style: IosType.caption.copyWith(color: palette.onSurface),
                              ),
                            ),
                          ),
                        ),
                      const Spacer(),
                      GestureDetector(
                        onTap: () => showCommentsSheet(context, arena, read),
                        child: Row(
                          children: [
                            Icon(CupertinoIcons.chat_bubble, size: 15, color: palette.secondaryText),
                            if (comments.isNotEmpty) ...[
                              const SizedBox(width: 3),
                              Text('${comments.length}', style: IosType.caption.copyWith(color: palette.secondaryText)),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          ArenaCover(title: row.seriesTitle, url: row.coverUrl, width: 34, base: ref.read(friendsConfigProvider)?.base),
        ],
      ),
    );
  }

  /// "Riku read Ch. 40 of Vagabond", the name and title in semibold, in the language's word order.
  static List<InlineSpan> _readSpans(L10n l10n, String name, String chapter, String title) {
    const nameMark = '\u{E000}';
    const titleMark = '\u{E001}';
    final text = l10n.socialFeedRead(nameMark, chapter, titleMark);
    final spans = <InlineSpan>[];
    var start = 0;
    for (final match in RegExp('$nameMark|$titleMark').allMatches(text)) {
      if (match.start > start) spans.add(TextSpan(text: text.substring(start, match.start)));
      spans.add(TextSpan(text: match[0] == nameMark ? name : title, style: IosType.subheadline.semibold));
      start = match.end;
    }
    if (start < text.length) spans.add(TextSpan(text: text.substring(start)));
    return spans;
  }

  static String _ago(L10n l10n, DateTime date, DateTime now) {
    final d = now.difference(date);
    if (d.inMinutes < 1) return l10n.socialAgoNow;
    if (d.inHours < 1) return l10n.socialAgoMinutes(d.inMinutes);
    if (d.inDays < 1) return l10n.socialAgoHours(d.inHours);
    return l10n.socialAgoDays(d.inDays);
  }
}

/// A read's comments and a field to add one.
/// iOS `FeedCommentsSheet` in a `NavigationStack` `.sheet` with `.presentationDetents([.medium, .large])`
/// (`ArenaSocialViews.swift:41-43`).
Future<void> showCommentsSheet(BuildContext context, ArenaSnapshot arena, ReadRef read) => showDetentSheet<void>(
  context,
  builder: (_) => _CommentsSheet(arena: arena, read: read),
);

class _CommentsSheet extends ConsumerStatefulWidget {
  const _CommentsSheet({required this.arena, required this.read});
  final ArenaSnapshot arena;
  final ReadRef read;

  @override
  ConsumerState<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<_CommentsSheet> {
  final _text = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending || FeedComment.validBody(_text.text) == null) return;
    setState(() => _sending = true);
    final ok = await ref.read(arenaSocialProvider.notifier).addComment(_text.text, widget.read);
    if (!mounted) return;
    setState(() => _sending = false);
    if (ok) _text.clear();
  }

  /// `.swipeActions { Button("Delete", role: .destructive) }` on your own comments.
  Widget _swipe(FeedComment comment, Widget row) {
    if (comment.authorId != widget.arena.me) return row;
    return SwipeActionsRow(
      actions: [
        SwipeAction(
          label: context.l10n.commonDelete,
          color: CupertinoColors.systemRed,
          onTap: () => ref.read(arenaSocialProvider.notifier).delete(comment),
        ),
      ],
      child: row,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final comments = ref.watch(arenaSocialProvider.select((s) => s.comments[widget.read])) ?? const <FeedComment>[];
    final empty = FeedComment.validBody(_text.text) == null;
    // `.navigationTitle("Comments")` inline, Done as the `.cancellationAction`, the composer in
    // `.safeAreaInset(edge: .bottom)`; a comment of yours deletes with a swipe (`role: .destructive`).
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        automaticallyImplyLeading: false,
        backgroundColor: palette.background,
        middle: Text(context.l10n.socialComments),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonDone, style: IosType.body.copyWith(color: palette.onSurface)),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(top: Spacing.m),
                  children: [
                    GroupedSection(
                      header: context.l10n.socialComments,
                      children: [
                        if (comments.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 11),
                            child: Text(
                              context.l10n.socialCommentsEmpty,
                              style: IosType.body.copyWith(color: palette.secondaryText),
                            ),
                          ),
                        for (final c in comments)
                          _swipe(
                            c,
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 8),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  FriendsAvatar(
                                    name: widget.arena.player(c.authorId)?.name ?? '?',
                                    url: widget.arena.player(c.authorId)?.avatarUrl,
                                    size: 30,
                                    color: ArenaColors.player(widget.arena, c.authorId, palette),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      spacing: 2,
                                      children: [
                                        Text(
                                          c.authorId == widget.arena.me
                                              ? context.l10n.socialYou
                                              : widget.arena.player(c.authorId)?.name ?? context.l10n.socialSomeone,
                                          style: IosType.subheadline.semibold.copyWith(color: palette.onSurface),
                                        ),
                                        Text(c.body, style: IosType.subheadline.copyWith(color: palette.onSurface)),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.s, Spacing.l, Spacing.s),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: CupertinoTextField(
                        controller: _text,
                        placeholder: context.l10n.socialCommentPlaceholder,
                        minLines: 1,
                        maxLines: 4,
                        maxLength: FeedComment.maxLength,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    Text(
                      '${_text.text.characters.length}/${FeedComment.maxLength}',
                      style: IosType.caption2.copyWith(
                        color: palette.secondaryText,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(44, 44),
                      onPressed: empty || _sending ? null : _send,
                      child: Text(context.l10n.socialCommentSend),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
