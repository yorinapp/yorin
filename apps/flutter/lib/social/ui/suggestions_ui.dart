/// Manga suggestions between Arena players: the "Suggest to a friend" sheet, the Suggestions list, the Arena's
/// section, the toolbar badge and the toast (iOS `SuggestSheet.swift`, `SuggestionsView.swift`,
/// `SuggestionsArenaViews.swift`).
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/states.dart';
import '../../features/settings/widgets/settings_group.dart';
import '../../l10n/l10n.dart';
import '../core/suggestions.dart';
import '../state/friends_store.dart';
import '../state/social_providers.dart';
import '../state/social_stores.dart';
import 'arena_widgets.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../features/search/global_search_screen.dart' show openGlobalSearch;
import '../../design/widgets/page_sheet.dart';

/// Opens what a suggestion points at: its details, or a search for its title.
void openSuggestion(BuildContext context, WidgetRef ref, Suggestion suggestion) {
  switch (ref.read(suggestionsProvider.notifier).destination(suggestion)) {
    case SuggestionDetails(:final sourceId, :final manga):
      context.push(Routes.manga(sourceId), extra: manga);
    case SuggestionSearch(:final query):
      openGlobalSearch(context, query);
  }
}

Future<void> addSuggestion(BuildContext context, WidgetRef ref, Suggestion suggestion) async {
  final next = await ref.read(suggestionsProvider.notifier).addToLibrary(suggestion);
  if (next is SuggestionSearch && context.mounted) openGlobalSearch(context, next.query);
}

// MARK: Suggest sheet

Future<void> showSuggestSheet(BuildContext context, SuggestionDraft draft) => Navigator.of(context, rootNavigator: true)
    .push(pageSheetRoute<void>((context) => SuggestSheet(draft: draft)));

class SuggestSheet extends ConsumerStatefulWidget {
  const SuggestSheet({super.key, required this.draft});
  final SuggestionDraft draft;

  @override
  ConsumerState<SuggestSheet> createState() => _SuggestSheetState();
}

class _SuggestSheetState extends ConsumerState<SuggestSheet> {
  final _note = TextEditingController();
  final _chosen = <String>{};
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(friendsStoreProvider.notifier).loadArena());
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final ok = await ref.read(suggestionsProvider.notifier).send(widget.draft, _chosen.toList(), _note.text);
    if (!mounted) return;
    setState(() => _sending = false);
    if (ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    ref.watch(friendsStoreProvider);
    final friends = ref.read(suggestionsProvider.notifier).friendsToSuggest;
    final arena = ref.read(friendsStoreProvider).arena;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        backgroundColor: palette.background,
        middle: Text(context.l10n.socialSuggestToFriend),
        leading: CupertinoButton(padding: EdgeInsets.zero, onPressed: () => Navigator.of(context).pop(), child: Text(context.l10n.commonCancel)),
        trailing: _sending
            ? const CupertinoActivityIndicator()
            : CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: _chosen.isEmpty ? null : _send,
                child: Text(context.l10n.socialCommentSend, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
      ),
      child: SafeArea(
        child: ListView(children: [
          Padding(
            padding: const EdgeInsets.all(Spacing.l).plusBottomInset(context),
            child: Row(children: [
              ArenaCover(title: widget.draft.title, url: widget.draft.localCoverUrl ?? widget.draft.coverUrl, width: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(widget.draft.title, style: IosType.headline.copyWith(color: palette.onSurface)),
                  if (widget.draft.sourceName case final String source)
                    Text(source, style: IosType.footnote.copyWith(color: palette.secondaryText)),
                ]),
              ),
            ]),
          ),
          SettingsGroup(
            header: context.l10n.socialSuggestFriends,
            children: [
              if (friends.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(Spacing.l),
                  child: Text(context.l10n.socialSuggestNobody, style: IosType.body.copyWith(color: palette.secondaryText)),
                ),
              for (final f in friends)
                PressableFriendRow(
                  name: f.name,
                  avatarUrl: f.avatarUrl,
                  color: arena == null ? palette.primary : ArenaColors.player(arena, f.id, palette),
                  selected: _chosen.contains(f.id),
                  onTap: () => setState(() => _chosen.contains(f.id) ? _chosen.remove(f.id) : _chosen.add(f.id)),
                ),
            ],
          ),
          SettingsGroup(
            hasLeading: false,
            footer: '${_note.text.length}/${SuggestionDraft.maxNote}',
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
                child: CupertinoTextField.borderless(
                  controller: _note,
                  placeholder: context.l10n.socialSuggestNotePlaceholder,
                  maxLines: 4,
                  minLines: 1,
                  maxLength: SuggestionDraft.maxNote,
                  onChanged: (_) => setState(() {}),
                  style: IosType.body.copyWith(color: palette.onSurface),
                ),
              ),
            ],
          ),
        ]),
      ),
    );
  }
}

class PressableFriendRow extends StatelessWidget {
  const PressableFriendRow({
    super.key,
    required this.name,
    this.avatarUrl,
    required this.color,
    required this.selected,
    required this.onTap,
  });
  final String name;
  final String? avatarUrl;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 8),
        child: Row(children: [
          FriendsAvatar(name: name, url: avatarUrl, size: 30, color: color),
          const SizedBox(width: 12),
          Expanded(child: Text(name, style: IosType.body.copyWith(color: palette.onSurface))),
          Icon(selected ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
              color: selected ? palette.primary : palette.secondaryText),
        ]),
      ),
    );
  }
}

// MARK: Suggestions list

enum _Tab { forMe, sent }

class SuggestionsScreen extends ConsumerStatefulWidget {
  const SuggestionsScreen({super.key});

  @override
  ConsumerState<SuggestionsScreen> createState() => _SuggestionsScreenState();
}

class _SuggestionsScreenState extends ConsumerState<SuggestionsScreen> {
  _Tab _tab = _Tab.forMe;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(suggestionsProvider.notifier).load(force: true));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = ref.watch(suggestionsProvider);
    final store = ref.read(suggestionsProvider.notifier);
    final me = store.me;
    final list = me == null
        ? const <Suggestion>[]
        : _tab == _Tab.forMe
            ? SuggestionRules.forMe(state.all, me)
            : SuggestionRules.sent(state.all, me);
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        backgroundColor: palette.background,
        middle: Text(context.l10n.socialSuggestions),
        trailing: CupertinoButton(padding: EdgeInsets.zero, onPressed: () => Navigator.of(context).pop(), child: Text(context.l10n.commonDone)),
      ),
      child: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(Spacing.l),
            child: SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<_Tab>(
                groupValue: _tab,
                children: {
                  _Tab.forMe: Text(store.badge > 0 ? context.l10n.socialSuggestionsForMeCount(store.badge) : context.l10n.socialSuggestionsForMe),
                  _Tab.sent: Text(context.l10n.socialSuggestionsSent),
                },
                onValueChanged: (t) => setState(() => _tab = t ?? _tab),
              ),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? (state.loading
                    ? const LoadingView()
                    : EmptyStateView(
                        icon: CupertinoIcons.gift,
                        title: _tab == _Tab.forMe ? context.l10n.socialSuggestionsNoneForMe : context.l10n.socialSuggestionsNoneSent,
                        message: context.l10n.socialSuggestionsHowTo,
                      ))
                : ListView(children: [for (final s in list) SuggestionRow(suggestion: s, incoming: _tab == _Tab.forMe)]),
          ),
        ]),
      ),
    );
  }
}

class SuggestionRow extends ConsumerWidget {
  const SuggestionRow({super.key, required this.suggestion, required this.incoming, this.compact = false});
  final Suggestion suggestion;
  final bool incoming;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final store = ref.read(suggestionsProvider.notifier);
    final other = incoming ? suggestion.fromUser : suggestion.toUser;
    final pending = suggestion.status == SuggestionStatus.pending;
    Widget action(String label, IconData icon, VoidCallback onTap, {bool destructive = false}) => CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          minimumSize: const Size(0, 30),
          color: destructive ? null : palette.surface,
          onPressed: onTap,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 14, color: destructive ? CupertinoColors.destructiveRed : palette.primary),
            const SizedBox(width: 4),
            Text(label,
                style: IosType.footnote.semibold.copyWith(color: destructive ? CupertinoColors.destructiveRed : palette.primary)),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          onTap: () => openSuggestion(context, ref, suggestion),
          child: ArenaCover(title: suggestion.title, url: suggestion.coverUrl, width: compact ? 40 : 52, base: ref.read(friendsConfigProvider)?.base),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                '${incoming ? context.l10n.socialSuggestionFrom(store.name(context.l10n, other)) : context.l10n.socialSuggestionTo(store.name(context.l10n, other))}'
                ' · ${_relative(context.l10n, suggestion.createdAt)}',
                style: IosType.caption.semibold.copyWith(color: palette.secondaryText)),
            Text(suggestion.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.headline.copyWith(color: palette.onSurface)),
            if (suggestion.sourceName case final String source) Text(source, style: IosType.caption.copyWith(color: palette.secondaryText)),
            if (suggestion.note case final String note)
              Text('“$note”', maxLines: 2, style: IosType.footnote.copyWith(fontStyle: FontStyle.italic, color: palette.secondaryText)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              if (incoming && pending) ...[
                action(compact ? context.l10n.socialSuggestionAdd : context.l10n.socialSuggestionAddToLibrary, CupertinoIcons.add, () => addSuggestion(context, ref, suggestion)),
                action(context.l10n.socialSuggestionDismiss, CupertinoIcons.xmark, () => store.answer(suggestion, SuggestionStatus.dismissed)),
              ],
              if (incoming && suggestion.status == SuggestionStatus.added)
                action(context.l10n.socialSuggestionReadIt, CupertinoIcons.book, () => store.answer(suggestion, SuggestionStatus.read)),
              if (!incoming && pending)
                action(context.l10n.socialSuggestionWithdraw, CupertinoIcons.arrow_uturn_left, () => store.withdraw(suggestion), destructive: true),
              if (!pending || !incoming)
                Text(pending ? '⏳ ${suggestion.status.label(context.l10n)}' : suggestion.status.label(context.l10n),
                    style: IosType.caption.semibold.copyWith(color: palette.secondaryText)),
            ]),
          ]),
        ),
      ]),
    );
  }

  static String _relative(L10n l10n, DateTime date) {
    final d = DateTime.now().difference(date);
    if (d.inMinutes < 1) return l10n.socialRelativeNow;
    if (d.inHours < 1) return l10n.socialAgoMinutes(d.inMinutes);
    if (d.inDays < 1) return l10n.socialRelativeHours(d.inHours);
    if (d.inDays < 7) return l10n.socialRelativeDays(d.inDays);
    return l10n.socialRelativeWeeks((d.inDays / 7).floor());
  }
}

Future<void> showSuggestions(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push(pageSheetRoute<void>((_) => const SuggestionsScreen()));

/// The Arena toolbar's gift with the count of new suggestions.
class SuggestionsToolbarButton extends ConsumerWidget {
  const SuggestionsToolbarButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(suggestionsProvider);
    final badge = ref.read(suggestionsProvider.notifier).badge;
    final palette = context.palette;
    return Semantics(
      label: context.l10n.socialSuggestions,
      button: true,
      child: GestureDetector(
        onTap: () => showSuggestions(context),
        child: Stack(clipBehavior: Clip.none, children: [
          Icon(CupertinoIcons.gift, color: palette.primary),
          if (badge > 0)
            Positioned(
              right: -8,
              top: -6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: CupertinoColors.destructiveRed, borderRadius: BorderRadius.circular(10)),
                child: Text('$badge', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFFFFFFF))),
              ),
            ),
        ]),
      ),
    );
  }
}

/// "📬 2 new suggestions" under the library card.
class SuggestionsChip extends StatelessWidget {
  const SuggestionsChip({super.key, required this.count});
  final int count;
  static const height = 26.0;

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: const Color(0xFFFFFFFF), borderRadius: BorderRadius.circular(height)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Text('📬'),
          const SizedBox(width: 4),
          Text(context.l10n.socialSuggestionsNew(count),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: arenaNight)),
        ]),
      );
}

/// Arena section after the feed: new suggestions for me, the open ones with their actions, the latest events.
class ArenaSuggestionsCard extends ConsumerWidget {
  const ArenaSuggestionsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final state = ref.watch(suggestionsProvider);
    final store = ref.read(suggestionsProvider.notifier);
    final me = store.me;
    if (me == null) return const SizedBox.shrink();
    final badge = store.badge;
    final open = SuggestionRules.open(state.all, me);
    final events = SuggestionRules.events(context.l10n, state.all, me, (id) => store.name(context.l10n, id));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArenaSectionTitle(context.l10n.socialSuggestions, icon: CupertinoIcons.gift_fill),
      const SizedBox(height: 12),
      ArenaCard(
        padding: const EdgeInsets.symmetric(vertical: Spacing.m),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(badge > 0 ? context.l10n.socialSuggestionsNewForYou(badge) : context.l10n.socialSuggestionsNothingNew, style: IosType.headline.copyWith(color: palette.onSurface)),
              if (state.all.isEmpty)
                Text(context.l10n.socialSuggestionsHowTo, style: IosType.caption.copyWith(color: palette.secondaryText)),
            ]),
          ),
          for (final s in open) SuggestionRow(suggestion: s, incoming: true, compact: true),
          for (final e in events)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 3),
              child: Text('${e.emoji} ${e.text}', style: IosType.footnote.copyWith(color: palette.secondaryText)),
            ),
          if (state.all.isNotEmpty)
            CupertinoButton(
              onPressed: () => showSuggestions(context),
              child: Text(context.l10n.socialCardsSeeAll, style: IosType.subheadline.semibold.copyWith(color: palette.primary)),
            ),
        ]),
      ),
    ]);
  }
}

/// Shows the suggestions store's toast over [child] for a few seconds (iOS `.suggestionToast()`).
class SuggestionToast extends ConsumerStatefulWidget {
  const SuggestionToast({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<SuggestionToast> createState() => _SuggestionToastState();
}

class _SuggestionToastState extends ConsumerState<SuggestionToast> {
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final toast = ref.watch(suggestionsProvider.select((s) => s.toast));
    ref.listen(suggestionsProvider.select((s) => s.toast), (_, next) {
      _timer?.cancel();
      if (next != null) _timer = Timer(const Duration(seconds: 3), ref.read(suggestionsProvider.notifier).clearToast);
    });
    return Stack(children: [
      widget.child,
      Positioned(
        left: Spacing.l,
        right: Spacing.l,
        bottom: MediaQuery.paddingOf(context).bottom + 60,
        child: IgnorePointer(
          ignoring: toast == null,
          child: AnimatedOpacity(
            opacity: toast == null ? 0 : 1,
            duration: const Duration(milliseconds: 250),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(color: const Color(0xE6202020), borderRadius: BorderRadius.circular(20)),
                child: Text(toast ?? '', textAlign: TextAlign.center, style: IosType.subheadline.semibold.copyWith(color: const Color(0xFFFFFFFF))),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}
