import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/account/account_models.dart';
import '../../../design/theme.dart';
import '../../../design/widgets/cover_image.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../l10n/l10n.dart';
import '../../settings/widgets/settings_group.dart';
import '../account_controller.dart';
import '../widgets/account_widgets.dart';
import 'account_friends_screen.dart';
import 'recommendations.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../../design/widgets/page_sheet.dart';
import '../../../design/widgets/yorin_page_route.dart';

/// "Recommend to a friend" from a manga or media title page (iOS `RecommendSheet`): pick friends, add a note, send.
/// [kind] is `manga`, `anime`, `movie` or `tv`.
Future<void> showRecommendSheet(BuildContext context, {required SharedTitle item, required String kind}) =>
    Navigator.of(context, rootNavigator: true).push(
      pageSheetRoute<void>((_) => RecommendSheet(item: item, kind: kind)),
    );

class RecommendSheet extends ConsumerStatefulWidget {
  const RecommendSheet({super.key, required this.item, required this.kind});

  final SharedTitle item;
  final String kind;

  @override
  ConsumerState<RecommendSheet> createState() => _RecommendSheetState();
}

class _RecommendSheetState extends ConsumerState<RecommendSheet> {
  final _chosen = <String>{};
  final _note = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (ref.read(accountControllerProvider).friends.isEmpty) {
        unawaited(ref.read(accountControllerProvider.notifier).refreshSocial());
      }
    });
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final targets = ref.read(accountControllerProvider).acceptedFriends.where((f) => _chosen.contains(f.userId)).toList();
    setState(() => _sending = true);
    try {
      await ref
          .read(accountControllerProvider.notifier)
          .recommend(widget.item, kind: widget.kind, to: targets, note: _note.text);
      unawaited(HapticFeedback.mediumImpact());
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = accountErrorText(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final friends = ref.watch(accountControllerProvider).acceptedFriends;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(context.l10n.accountRecommend),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
        automaticallyImplyLeading: false,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
        trailing: _sending
            ? const CupertinoActivityIndicator()
            : CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: _chosen.isEmpty ? null : _send,
                child: Text(context.l10n.accountSend, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
      ),
      child: SafeArea(
        bottom: false,
        child: ListView(
          children: [
            SettingsGroup(
              hasLeading: false,
              children: [
                AccountListRow(
                  leading: SizedBox(width: 44, child: CoverImage(url: widget.item.cover)),
                  leadingWidth: 44,
                  title: Text(
                    widget.item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: accountRowTitleStyle(context, weight: FontWeight.w600),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: CupertinoTextField(
                    controller: _note,
                    placeholder: context.l10n.accountAddNoteOptional,
                    decoration: null,
                    padding: EdgeInsets.zero,
                    minLines: 2,
                    maxLines: 5,
                    maxLength: 280,
                    style: TextStyle(color: palette.onSurface),
                  ),
                ),
              ],
            ),
            SettingsGroup(
              header: context.l10n.accountSendTo,
              footer: _error,
              children: [
                if (friends.isEmpty)
                  AccountListRow(
                    title: Text(
                      context.l10n.accountAddFriendsFirst,
                      style: accountRowTitleStyle(context, color: palette.secondaryText),
                    ),
                  ),
                for (final friend in friends)
                  Semantics(
                    selected: _chosen.contains(friend.userId),
                    child: AccountListRow(
                      leading: AccountAvatar(url: friend.avatarUrl, name: friend.displayName, size: 34),
                      leadingWidth: 34,
                      title: Text(friend.displayName.isEmpty ? context.l10n.accountFriend : friend.displayName, style: accountRowTitleStyle(context)),
                      trailing: Icon(
                        _chosen.contains(friend.userId) ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                        size: 22,
                        color: _chosen.contains(friend.userId) ? palette.primary : palette.secondaryText,
                      ),
                      onTap: () => setState(() {
                        if (!_chosen.remove(friend.userId)) _chosen.add(friend.userId);
                      }),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "From friends" at the top of a library (iOS `FromFriendsRow`): the unseen recommendations for that mode as a
/// horizontal row. A tap opens the title and marks it seen; the close button marks the whole row seen (they stay
/// under Settings › Friends › For you). Nothing shows when signed out or when there is nothing new.
/// [mode] is `manga`, `anime`, `moviesTV` or `novels`.
class FromFriendsRow extends ConsumerStatefulWidget {
  const FromFriendsRow({super.key, required this.mode, required this.mediaEnabled});

  final String mode;

  /// Whether the media modes are on (off, every recommendation shows under manga).
  final bool mediaEnabled;

  @override
  ConsumerState<FromFriendsRow> createState() => _FromFriendsRowState();
}

class _FromFriendsRowState extends ConsumerState<FromFriendsRow> {
  String? _opening;
  final _marks = <String, RecommendationStatus>{};
  final _adding = <String>{};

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

  Future<void> _open(AccountRecommendation recommendation) async {
    if (_opening != null) return;
    setState(() => _opening = recommendation.id);
    try {
      await ref.read(recommendationBridgeProvider).open(context, recommendation.item, kind: recommendation.kind);
      await ref.read(accountControllerProvider.notifier).markSeen(recommendation);
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  Future<void> _add(AccountRecommendation recommendation) async {
    if (!_adding.add(recommendation.id)) return;
    setState(() {});
    final added = await ref.read(recommendationBridgeProvider).add(recommendation.item, kind: recommendation.kind);
    _adding.remove(recommendation.id);
    if (added) _marks[recommendation.id] = RecommendationStatus.inLibrary;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final account = ref.watch(accountControllerProvider);
    final controller = ref.read(accountControllerProvider.notifier);
    final recommendations = controller.unseenInbox(widget.mode, mediaEnabled: widget.mediaEnabled);
    if (recommendations.isEmpty) return const SizedBox.shrink();
    unawaited(_refreshMarks(recommendations));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Icon(CupertinoIcons.person_2_fill, color: CupertinoColors.systemPink, size: 20),
              const SizedBox(width: 6),
              Semantics(
                header: true,
                child: Text(
                  context.l10n.accountFromFriends,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: palette.onSurface),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${recommendations.length}',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: palette.secondaryText),
              ),
              const Spacer(),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(28, 28),
                onPressed: () => Navigator.of(context).push(
                  YorinPageRoute<void>(title: context.l10n.accountFriends, builder: (_) => const AccountFriendsScreen()),
                ),
                child: Text(context.l10n.accountSeeAll, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              ),
              Semantics(
                label: context.l10n.accountDismissFromFriends,
                button: true,
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    unawaited(controller.markAllSeen(recommendations));
                  },
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.08), shape: BoxShape.circle),
                    child: Icon(CupertinoIcons.xmark, size: 12, color: palette.secondaryText),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 117,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            itemCount: recommendations.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final r = recommendations[index];
              // iOS `.contextMenu { Button("Mark as seen", systemImage: "checkmark") }`: a long press lifts the card
              // with the menu; only choosing the item marks it seen.
              return YorinContextMenu(
                key: ValueKey(r.id),
                cornerRadius: 16,
                onTap: () => unawaited(_open(r)),
                entries: () => [
                  YorinMenuAction(
                    label: context.l10n.accountMarkAsSeen,
                    icon: CupertinoIcons.checkmark,
                    symbol: 'checkmark',
                    onTap: () => unawaited(controller.markSeen(r)),
                  ),
                ],
                child: _card(r, account.nameOf(r.sender)),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _card(AccountRecommendation r, String sender) {
    final palette = context.palette;
    final mark = _marks[r.id];
    return Container(
      width: 280,
      height: 113,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: palette.card(dark: context.isDark),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Stack(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 62,
                child: Stack(
                  children: [
                    CoverImage(url: r.item.cover),
                    if (_opening == r.id) const Positioned.fill(child: Center(child: CupertinoActivityIndicator())),
                    if (mark != null)
                      Positioned(
                        left: 4,
                        bottom: 4,
                        child: RecommendationMark(
                          status: mark,
                          adding: _adding.contains(r.id),
                          title: r.item.title,
                          onAdd: () => unawaited(_add(r)),
                          onOpen: () => unawaited(_open(r)),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        AccountAvatar(url: null, name: sender, size: 18),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            context.l10n.accountRecommends(sender),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: palette.secondaryText),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      r.item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: palette.onSurface),
                    ),
                    if (r.note.isNotEmpty)
                      Text(
                        '“${r.note}”',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, color: palette.secondaryText),
                      ),
                  ],
                ),
              ),
            ],
          ),
          Positioned(
            top: 0,
            right: 0,
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: palette.primary, shape: BoxShape.circle),
            ),
          ),
        ],
      ),
    );
  }
}
