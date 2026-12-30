import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/account/account_models.dart';
import '../../../design/theme.dart';
import '../../../design/widgets/cover_image.dart';
import '../../../l10n/l10n.dart';
import '../../browse/swipe_actions.dart';
import '../../settings/widgets/settings_group.dart';
import '../account_controller.dart';
import '../account_state.dart';
import '../widgets/account_widgets.dart';
import 'recommendations.dart';
import '../../../design/widgets/yorin_nav_bar.dart';

enum _Tab { friends, inbox, feed }

/// Friends on the Yorin account (iOS `AccountFriendsView`): add by code, requests, the list, recommendations sent to
/// me, and the activity feed.
class AccountFriendsScreen extends ConsumerStatefulWidget {
  const AccountFriendsScreen({super.key});

  @override
  ConsumerState<AccountFriendsScreen> createState() => _AccountFriendsScreenState();
}

class _AccountFriendsScreenState extends ConsumerState<AccountFriendsScreen> {
  _Tab _tab = _Tab.friends;
  final _code = TextEditingController();
  bool _adding = false;
  String? _addResult;
  String? _opening;
  RecommendationFilter _filter = RecommendationFilter.all;
  final _marks = <String, RecommendationStatus>{};
  final _addingMarks = <String>{};

  AccountController get _account => ref.read(accountControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    _code.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_account.refreshSocial()));
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  static String _cleaned(String code) => code.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final account = ref.watch(accountControllerProvider);
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(context.l10n.accountFriends),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
      ),
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            CupertinoSliverRefreshControl(onRefresh: _account.refreshSocial),
            SliverList.list(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                  child: CupertinoSlidingSegmentedControl<_Tab>(
                    groupValue: _tab,
                    onValueChanged: (tab) => setState(() => _tab = tab ?? _tab),
                    children: {for (final tab in _Tab.values) tab: Text(_label(tab, account))},
                  ),
                ),
                ...switch (_tab) {
                  _Tab.friends => _friendsTab(account),
                  _Tab.inbox => _inboxTab(account),
                  _Tab.feed => _feedTab(account),
                },
                const SizedBox(height: 32),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _label(_Tab tab, AccountState account) => switch (tab) {
    _Tab.friends => account.incomingRequests > 0 ? context.l10n.accountFriendsTabCount(account.incomingRequests) : context.l10n.accountFriends,
    _Tab.inbox => account.unseenRecommendations > 0 ? context.l10n.accountForYouCount(account.unseenRecommendations) : context.l10n.accountForYou,
    _Tab.feed => context.l10n.accountActivity,
  };

  // Friends.

  List<Widget> _friendsTab(AccountState account) {
    final palette = context.palette;
    final mine = account.profile?.friendCode ?? '';
    final canAdd = _cleaned(_code.text).length >= 8 && !_adding;
    return [
      SettingsGroup(
        header: context.l10n.accountAddAFriend,
        hasLeading: false,
        footer: _addResult ??
            context.l10n.accountAddFriendFooter,
        children: [
          if (mine.isNotEmpty)
            AccountListRow(
              title: Text(context.l10n.accountYourCode, style: accountRowTitleStyle(context, color: palette.secondaryText)),
              trailing: FriendCodeChip(code: mine),
            ),
          AccountListRow(
            title: CupertinoTextField(
              controller: _code,
              placeholder: context.l10n.accountFriendsCodePlaceholder,
              decoration: null,
              padding: EdgeInsets.zero,
              autocorrect: false,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.send,
              style: accountRowTitleStyle(context).copyWith(fontFamily: 'Menlo', fontFamilyFallback: const ['monospace']),
              onSubmitted: (_) => _add(),
            ),
            trailing: _adding
                ? const CupertinoActivityIndicator()
                : CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(32, 32),
                    onPressed: canAdd ? _add : null,
                    child: Text(context.l10n.accountAdd, style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
          ),
        ],
      ),
      if (account.friendRequests.isNotEmpty)
        SettingsGroup(
          header: context.l10n.accountRequests,
          children: [
            // iOS: HStack(spacing: 12) of the avatar (40 pt), the name over "Wants to be friends" (caption), Accept
            // and an ✕.
            for (final friend in account.friendRequests)
              AccountListRow(
                leading: AccountAvatar(url: friend.avatarUrl, name: friend.displayName),
                leadingWidth: 40,
                minHeight: 62,
                title: Text(friend.displayName.isEmpty ? context.l10n.accountSomeone : friend.displayName, style: accountRowTitleStyle(context)),
                subtitle: Text(
                  friend.incoming ? context.l10n.accountWantsToBeFriends : context.l10n.accountWaitingForThem,
                  style: accountRowCaptionStyle(context),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (friend.incoming) ...[
                      ProminentButton(
                        title: context.l10n.accountAccept,
                        small: true,
                        expand: false,
                        onPressed: () => unawaited(_account.accept(friend)),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Semantics(
                      label: friend.incoming ? context.l10n.accountDecline : context.l10n.accountCancelRequest,
                      button: true,
                      excludeSemantics: true,
                      child: TintedButton(title: '✕', onPressed: () => unawaited(_account.remove(friend))),
                    ),
                  ],
                ),
              ),
          ],
        ),
      SettingsGroup(
        header: context.l10n.accountFriends,
        children: [
          if (account.acceptedFriends.isEmpty)
            AccountListRow(title: Text(context.l10n.accountNoFriendsYet, style: accountRowTitleStyle(context, color: palette.secondaryText))),
          // `.swipeActions { Button("Remove", role: .destructive) }`.
          for (final friend in account.acceptedFriends)
            _Inset(
              inset: SettingsMetrics.inset + 40 + 12,
              child: SwipeActionsRow(
                key: ValueKey(friend.userId),
                actions: [
                  SwipeAction(
                    label: context.l10n.commonRemove,
                    color: CupertinoColors.systemRed,
                    onTap: () => unawaited(_account.remove(friend)),
                  ),
                ],
                child: ColoredBox(
                  color: settingsCardColor(context),
                  child: AccountListRow(
                    leading: AccountAvatar(url: friend.avatarUrl, name: friend.displayName),
                    leadingWidth: 40,
                    minHeight: 62,
                    title: Text(friend.displayName.isEmpty ? context.l10n.accountFriend : friend.displayName, style: accountRowTitleStyle(context)),
                  ),
                ),
              ),
            ),
        ],
      ),
    ];
  }

  Future<void> _add() async {
    final cleaned = _cleaned(_code.text);
    if (cleaned.length < 8 || _adding) return;
    setState(() => _adding = true);
    final l10n = context.l10n;
    try {
      final result = await _account.addFriend(cleaned);
      _addResult = switch (result) {
        FriendRequestResult.requested => l10n.accountRequestSent,
        FriendRequestResult.accepted => l10n.accountNowFriends,
        FriendRequestResult.notFound => l10n.accountNoOneHasCode,
        FriendRequestResult.self => l10n.accountOwnCode,
      };
      _code.clear();
    } catch (error) {
      _addResult = accountErrorText(error);
    }
    if (mounted) setState(() => _adding = false);
  }

  // For you.

  /// The chosen filter, or All once nothing is left under it.
  RecommendationFilter _shownFilter(AccountState account) {
    final counts = RecommendationList(account.inbox, dismissed: account.dismissed).counts;
    return _filter == RecommendationFilter.all || (counts[_filter] ?? 0) > 0 ? _filter : RecommendationFilter.all;
  }

  List<Widget> _inboxTab(AccountState account) {
    final palette = context.palette;
    final shown = _shownFilter(account);
    final list = RecommendationList(account.inbox, filter: shown, dismissed: account.dismissed);
    if ((list.counts[RecommendationFilter.all] ?? 0) == 0) {
      return [
        _Empty(
          icon: CupertinoIcons.sparkles,
          title: context.l10n.accountNoRecommendations,
          text: context.l10n.accountNoRecommendationsText,
        ),
      ];
    }
    unawaited(_refreshMarks([...list.fresh, ...list.earlier]));
    Widget markAll() => CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(0, 24),
      onPressed: () {
        HapticFeedback.selectionClick();
        unawaited(_account.markAllSeen(list.fresh));
      },
      child: Text(context.l10n.accountMarkAllAsSeen, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
    );
    return [
      SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          children: [
            for (final item in list.filters)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _filter = item);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: shown == item ? palette.primary : palette.onSurface.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(100),
                    ),
                    child: Text(
                      '${item.title} ${list.counts[item] ?? 0}',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: shown == item ? const Color(0xFFFFFFFF) : palette.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      if (list.fresh.isNotEmpty)
        SettingsGroup(
          header: context.l10n.accountNewCountHeader(list.fresh.length),
          headerTrailing: Text(context.l10n.accountNewestFirst, style: _headerStyle),
          hasLeading: false,
          children: [for (final r in list.fresh) _recommendationRow(r, account)],
        ),
      if (list.earlier.isNotEmpty)
        SettingsGroup(
          header: context.l10n.accountEarlier,
          headerTrailing: list.fresh.isNotEmpty ? markAll() : null,
          hasLeading: false,
          children: [for (final r in list.earlier) _recommendationRow(r, account)],
        )
      else if (list.fresh.isNotEmpty)
        SettingsGroup(hasLeading: false, children: [AccountListRow(title: markAll())]),
    ];
  }

  TextStyle get _headerStyle =>
      CupertinoTheme.of(context).textTheme.textStyle.copyWith(fontSize: 17, color: settingsSecondaryLabel(context));

  Future<void> _refreshMarks(List<AccountRecommendation> recommendations) async {
    final bridge = ref.read(recommendationBridgeProvider);
    var changed = false;
    for (final r in recommendations) {
      if (_marks.containsKey(r.id)) continue;
      final status = await bridge.status(r.item, kind: r.kind);
      if (status != null) {
        _marks[r.id] = status;
        changed = true;
      }
    }
    if (changed && mounted) setState(() {});
  }

  Widget _recommendationRow(AccountRecommendation recommendation, AccountState account) {
    final mark = _marks[recommendation.id];
    // `.swipeActions(edge: .trailing, allowsFullSwipe: true) { Button(role: .destructive) { Label("Dismiss",
    // systemImage: "xmark") } }`.
    return SwipeActionsRow(
      key: ValueKey('rec-${recommendation.id}'),
      actions: [
        SwipeAction(
          label: context.l10n.accountDismiss,
          icon: CupertinoIcons.xmark,
          color: CupertinoColors.systemRed,
          onTap: () {
            HapticFeedback.lightImpact();
            unawaited(_account.dismiss(recommendation));
          },
        ),
      ],
      child: ColoredBox(
        color: settingsCardColor(context),
        child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _openRecommendation(recommendation),
              child: _TitleRow(
                item: recommendation.item,
                kind: recommendation.kind,
                headline: context.l10n.accountFromName(account.nameOf(recommendation.sender)),
                note: recommendation.note,
                date: recommendation.createdAt,
                unseen: !recommendation.seen,
                loading: _opening == recommendation.id,
              ),
            ),
          ),
          if (mark != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: RecommendationMark(
                status: mark,
                adding: _addingMarks.contains(recommendation.id),
                title: recommendation.item.title,
                onAdd: () => _addMark(recommendation),
                onOpen: () => _openRecommendation(recommendation),
              ),
            ),
        ],
        ),
      ),
    );
  }

  Future<void> _addMark(AccountRecommendation recommendation) async {
    if (!_addingMarks.add(recommendation.id)) return;
    setState(() {});
    final added = await ref.read(recommendationBridgeProvider).add(recommendation.item, kind: recommendation.kind);
    _addingMarks.remove(recommendation.id);
    if (added) _marks[recommendation.id] = RecommendationStatus.inLibrary;
    if (mounted) setState(() {});
  }

  void _openRecommendation(AccountRecommendation recommendation) {
    unawaited(_open(recommendation.item, kind: recommendation.kind, id: recommendation.id));
    unawaited(_account.markSeen(recommendation));
  }

  Future<void> _open(SharedTitle item, {String? kind, required String id}) async {
    if (_opening != null) return;
    setState(() => _opening = id);
    try {
      await ref.read(recommendationBridgeProvider).open(context, item, kind: kind);
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  // Activity.

  List<Widget> _feedTab(AccountState account) => [
    if (account.feed.isEmpty)
      _Empty(
        icon: CupertinoIcons.person_2,
        title: context.l10n.accountNothingHereYet,
        text: context.l10n.accountActivityEmpty,
      )
    else
      SettingsGroup(
        hasLeading: false,
        footer: account.profile?.shareActivity != true
            ? context.l10n.accountTurnOnShareActivity
            : null,
        children: [
          for (final event in account.feed)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => unawaited(_open(event.item, id: event.id)),
              child: _TitleRow(
                item: event.item,
                headline: _verb(context.l10n, event.kind, account.nameOf(event.userId)),
                note: '',
                date: event.createdAt,
                unseen: false,
                loading: _opening == event.id,
              ),
            ),
        ],
      ),
    if (account.feed.isEmpty && account.profile?.shareActivity != true)
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Text(
          context.l10n.accountTurnOnShareActivity,
          style: TextStyle(fontSize: 13, color: context.palette.secondaryText),
        ),
      ),
  ];

  static String _verb(L10n l10n, String kind, String name) => switch (kind) {
    'finished' => l10n.accountActivityFinished(name),
    'started' => l10n.accountActivityStarted(name),
    'rated' => l10n.accountActivityRated(name),
    _ => l10n.accountActivityAdded(name),
  };
}

/// "In library", or a + that adds the title (or opens it when it can't be added without choosing).
class RecommendationMark extends StatelessWidget {
  const RecommendationMark({
    super.key,
    required this.status,
    required this.adding,
    required this.title,
    required this.onAdd,
    required this.onOpen,
  });

  final RecommendationStatus status;
  final bool adding;
  final String title;
  final VoidCallback onAdd;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (adding) return const SizedBox(width: 22, height: 22, child: CupertinoActivityIndicator(radius: 8));
    if (status == RecommendationStatus.inLibrary) {
      return Semantics(
        label: context.l10n.accountInLibrary,
        child: Container(
          width: 22,
          height: 22,
          decoration: const BoxDecoration(color: CupertinoColors.systemGreen, shape: BoxShape.circle),
          child: const Icon(CupertinoIcons.checkmark, size: 12, color: Color(0xFFFFFFFF)),
        ),
      );
    }
    return Semantics(
      label: context.l10n.accountAddToLibrary(title),
      button: true,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: status == RecommendationStatus.addable ? onAdd : onOpen,
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(color: palette.primary, shape: BoxShape.circle),
          child: const Icon(CupertinoIcons.add, size: 13, color: Color(0xFFFFFFFF)),
        ),
      ),
    );
  }
}

/// A title with who sent it and the note.
class _TitleRow extends StatelessWidget {
  const _TitleRow({
    required this.item,
    this.kind,
    required this.headline,
    required this.note,
    required this.date,
    required this.unseen,
    required this.loading,
  });

  final SharedTitle item;
  final String? kind;
  final String headline;
  final String note;
  final DateTime? date;
  final bool unseen;
  final bool loading;

  static String _kindTitle(L10n l10n, String kind) => switch (kind) {
    'anime' => l10n.accountKindAnime,
    'movie' => l10n.accountKindMovie,
    'tv' => l10n.accountKindTv,
    'book' || 'novel' => l10n.accountKindBook,
    _ => l10n.accountKindManga,
  };

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 52, child: CoverImage(url: item.cover)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (unseen) ...[
                      Container(width: 7, height: 7, decoration: BoxDecoration(color: palette.primary, shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        headline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: palette.secondaryText),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: palette.onSurface),
                ),
                if (note.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    '“$note”',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, color: palette.secondaryText),
                  ),
                ],
                const SizedBox(height: 3),
                Row(
                  children: [
                    if (kind case final kind?) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: palette.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(100),
                        ),
                        child: Text(
                          _kindTitle(context.l10n, kind),
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: palette.onSurface),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (date case final date?)
                      Text(
                        accountNamedAgo(date),
                        style: TextStyle(fontSize: 11, color: palette.onSurface.withValues(alpha: 0.3)),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          loading
              ? const CupertinoActivityIndicator()
              : Icon(CupertinoIcons.chevron_right, size: 13, color: palette.onSurface.withValues(alpha: 0.3)),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 48, 32, 16),
      child: Column(
        children: [
          Icon(icon, size: 44, color: palette.secondaryText),
          const SizedBox(height: 12),
          Text(title, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: palette.onSurface)),
          const SizedBox(height: 6),
          Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: palette.secondaryText)),
        ],
      ),
    );
  }
}

/// A row in a group whose hairline above starts at [inset] (a List row's separator follows its text).
class _Inset extends StatelessWidget implements SettingsSeparatorInset {
  const _Inset({required this.inset, required this.child});
  final double inset;
  final Widget child;

  @override
  double get separatorInset => inset;

  @override
  Widget build(BuildContext context) => child;
}
