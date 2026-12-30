import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/account/account_models.dart';
import '../../data/account/account_session.dart';
import '../../design/theme.dart';
import '../../design/widgets/palette_extras.dart';
import '../../l10n/l10n.dart';
import '../browse/swipe_actions.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';
import 'account_controller.dart';
import 'account_platform.dart';
import 'account_state.dart';
import 'continue_on/continue_on_center.dart';
import 'continue_on/continue_on_widgets.dart';
import 'continue_on/now_playing_publisher.dart';
import 'friends/account_friends_screen.dart';
import 'qr/approve_sign_in_screen.dart';
import 'qr/show_login_code_screen.dart';
import 'setup/setup_sync_ui.dart';
import 'widgets/account_widgets.dart';
import '../../design/widgets/page_sheet.dart';
import '../../design/widgets/yorin_alert.dart';

/// Settings › Yorin account (iOS `AccountSettingsView`): the beta switch, sign-in (Google, Discord, or another
/// phone's QR approval), and when signed in the profile, friend code, sync, sources and extensions, Continue on,
/// friends, devices, approvals, export, sign-out and deletion.
class AccountSettingsScreen extends ConsumerStatefulWidget {
  const AccountSettingsScreen({super.key});

  @override
  ConsumerState<AccountSettingsScreen> createState() => _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends ConsumerState<AccountSettingsScreen> {
  AccountProvider? _signingIn;
  bool _exporting = false;
  final _name = TextEditingController();
  final _nameFocus = FocusNode();

  AccountController get _account => ref.read(accountControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    _name.text = ref.read(accountControllerProvider).displayName;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      unawaited(_account.start());
      if (!ref.read(accountControllerProvider).isSignedIn) return;
      await _account.refreshCounts();
      await _account.refreshProfile();
      if (mounted && !_nameFocus.hasFocus) _name.text = ref.read(accountControllerProvider).displayName;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountControllerProvider);
    ref.listen(accountControllerProvider.select((s) => s.profile?.displayName), (_, _) {
      if (!_nameFocus.hasFocus) _name.text = ref.read(accountControllerProvider).displayName;
    });
    return SettingsPage(
      title: context.l10n.accountYorinAccount,
      children: [
        SettingsGroup(
          footer: account.available
              ? context.l10n.accountYorinAccountFooter
              : context.l10n.accountNotInBuild,
          children: [
            SettingsSwitchRow(
              title: context.l10n.accountYorinAccountBeta,
              subtitle: context.l10n.accountYorinAccountSubtitle,
              icon: CupertinoIcons.person_crop_circle_fill,
              color: CupertinoColors.systemIndigo,
              value: account.enabled,
              onChanged: account.available ? (on) => unawaited(_account.setEnabled(on)) : null,
            ),
          ],
        ),
        if (account.enabled && account.available) ...(account.isSignedIn ? _signedIn(account) : _signedOut(account)),
      ],
    );
  }

  // Signed out.

  List<Widget> _signedOut(AccountState account) {
    final palette = context.palette;
    return [
      SettingsGroup(
        header: context.l10n.accountSignIn,
        footer: context.l10n.accountSignInFooter,
        children: [
          // iOS: a Button per provider, HStack(spacing: 12) of the mark and "Continue with …" in body semibold,
          // `.foregroundStyle(.primary)`: the button's tint, grey while a sign-in runs (`.disabled(signingIn != nil)`).
          // The row sizes to the 28 pt mark plus the list insets, about 57.6 pt.
          for (final provider in AccountProvider.values)
            AccountListRow(
              identifier: 'account.signIn.${provider.name}',
              leading: ProviderMark(google: provider == AccountProvider.google),
              leadingWidth: 28,
              minHeight: SettingsMetrics.iconRowHeight - 1,
              title: Text(
                context.l10n.accountContinueWith(provider.title),
                style: accountRowTitleStyle(
                  context,
                  weight: FontWeight.w600,
                  color: _signingIn == null
                      ? buttonRowTint(context)
                      : CupertinoColors.tertiaryLabel.resolveFrom(context),
                ),
              ),
              trailing: _signingIn == provider ? const CupertinoActivityIndicator() : null,
              onTap: _signingIn == null ? () => _signIn(provider) : null,
            ),
          AccountListRow(
            leading: SizedBox(
              width: 28,
              child: Center(child: Icon(CupertinoIcons.qrcode, color: palette.primary, size: 22)),
            ),
            leadingWidth: 28,
            minHeight: SettingsMetrics.subtitleRowHeight,
            title: Text(
              context.l10n.accountSignInAnotherPhone,
              style: accountRowTitleStyle(context, color: buttonRowTint(context)),
            ),
            subtitle: Text(
              context.l10n.accountScanWithSignedInPhone,
              style: accountRowCaptionStyle(context, color: buttonRowSecondaryTint(context)),
            ),
            onTap: () => _present(const ShowLoginCodeScreen()),
          ),
        ],
      ),
      if (account.lastError case final message?)
        SettingsGroup(
          hasLeading: false,
          children: [
            AccountListRow(
              title: Text(message, style: accountRowTitleStyle(context, color: palette.secondaryText)),
            ),
          ],
        ),
    ];
  }

  Future<void> _signIn(AccountProvider provider) async {
    setState(() => _signingIn = provider);
    try {
      await _account.signIn(provider, ref.read(webAuthenticatorProvider));
      _name.text = ref.read(accountControllerProvider).displayName;
    } on WebAuthCancelled {
      return;
    } catch (error) {
      if (mounted) await showAccountError(context, accountErrorText(error));
    } finally {
      if (mounted) setState(() => _signingIn = null);
    }
  }

  /// iOS `.sheet`: a page sheet, swiped down to close.
  Future<void> _present(Widget page) =>
      Navigator.of(context, rootNavigator: true).push(pageSheetRoute<void>((_) => page));

  // Signed in.

  List<Widget> _signedIn(AccountState account) {
    final palette = context.palette;
    return [
      AccountCard(
        child: Column(
          children: [
            AccountAvatar(url: account.avatarUrl, name: account.displayName, size: 72),
            const SizedBox(height: 14),
            CupertinoTextField(
              controller: _name,
              focusNode: _nameFocus,
              placeholder: context.l10n.accountDisplayName,
              textAlign: TextAlign.center,
              decoration: null,
              textInputAction: TextInputAction.done,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: palette.onSurface),
              onSubmitted: (value) => unawaited(_account.rename(value)),
            ),
            if (account.session?.email case final email?) ...[
              const SizedBox(height: 4),
              Text(email, style: TextStyle(fontSize: 13, color: palette.secondaryText)),
            ],
            if (account.profile?.friendCode case final code? when code.isNotEmpty) ...[
              const SizedBox(height: 14),
              FriendCodeChip(code: code),
            ],
          ],
        ),
      ),
      if (account.isHeld) const WaitlistCard() else SyncCard(onSyncNow: () => unawaited(_account.syncNow())),
      if (!account.isHeld) const SetupSyncSection(),
      if (!account.isHeld) ...[
        const ContinueOnSettingsSection(),
        SettingsGroup(
          children: [
            SettingsRow(
              title: context.l10n.accountFriends,
              subtitle: context.l10n.accountFriendsSubtitle,
              icon: CupertinoIcons.person_2_fill,
              color: CupertinoColors.systemPink,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (account.incomingRequests + account.unseenRecommendations > 0)
                    FriendsBadge(count: account.incomingRequests + account.unseenRecommendations),
                  const SettingsChevron(),
                ],
              ),
              onTap: () => pushSettingsPage(context, context.l10n.accountFriends, const AccountFriendsScreen()),
            ),
            SettingsSwitchRow(
              title: context.l10n.accountShareActivity,
              subtitle: context.l10n.accountShareActivitySubtitle,
              icon: CupertinoIcons.dot_radiowaves_left_right,
              color: CupertinoColors.systemOrange,
              value: account.profile?.shareActivity ?? false,
              onChanged: account.profile == null ? null : (on) => unawaited(_account.setShareActivity(on)),
            ),
          ],
        ),
      ],
      SettingsGroup(
        header: context.l10n.accountDevices,
        footer: context.l10n.accountDevicesFooter,
        children: [
          for (final device in account.devices)
            _DeviceRow(
              device: device,
              isThis: device.id == account.deviceId,
              onRemove: () => unawaited(_account.removeDevice(device)),
            ),
          SettingsRow(
            title: context.l10n.accountApproveASignIn,
            subtitle: context.l10n.accountApproveSubtitle,
            icon: CupertinoIcons.qrcode_viewfinder,
            color: CupertinoColors.systemGreen,
            // A Button around the label with `.foregroundStyle(.primary)`: the title and subtitle take the tint.
            titleColor: buttonRowTint(context),
            subtitleColor: buttonRowSecondaryTint(context),
            chevron: false,
            onTap: () => _present(const ApproveSignInScreen()),
          ),
        ],
      ),
      SettingsGroup(
        footer: context.l10n.accountSignOutFooter,
        children: [
          SettingsRow(
            title: context.l10n.accountExportMyData,
            subtitle: context.l10n.accountExportSubtitle,
            icon: CupertinoIcons.square_arrow_up,
            color: CupertinoColors.systemBlue,
            titleColor: buttonRowTint(context),
            subtitleColor: buttonRowSecondaryTint(context),
            chevron: false,
            trailing: _exporting ? const CupertinoActivityIndicator() : null,
            onTap: _exporting ? null : _exportData,
          ),
          _TextRow(title: context.l10n.accountSignOut, color: palette.primary, onTap: _confirmSignOut),
          _TextRow(title: context.l10n.accountDeleteAccount, color: CupertinoColors.systemRed, onTap: _confirmDelete),
        ],
      ),
    ];
  }

  Future<void> _exportData() async {
    setState(() => _exporting = true);
    try {
      final file = await _account.exportData();
      if (!mounted) return;
      final shared = await ref.read(fileSharerProvider)(context, file);
      if (!shared && mounted) {
        await showAccountError(context, context.l10n.accountSavedTo(file.path), title: context.l10n.accountDataReady);
      }
    } catch (error) {
      if (mounted) await showAccountError(context, accountErrorText(error));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text(context.l10n.accountSignOutTitle),
        message: Text(context.l10n.accountSignOutMessage),
        actions: [
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.accountSignOut),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context, false),
          child: Text(context.l10n.commonCancel),
        ),
      ),
    );
    if (confirmed == true) await _account.signOut();
  }

  Future<void> _confirmDelete() async {
    final text = TextEditingController();
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => YorinAlertDialog(
          title: Text(context.l10n.accountDeleteTitle),
          content: Column(
            children: [
              Text(context.l10n.accountDeleteMessage),
              const SizedBox(height: 10),
              CupertinoTextField(
                controller: text,
                placeholder: 'DELETE',
                autocorrect: false,
                textCapitalization: TextCapitalization.characters,
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
          actions: [
            CupertinoDialogAction(onPressed: () => Navigator.pop(context, false), child: Text(context.l10n.commonCancel)),
            CupertinoDialogAction(
              isDestructiveAction: true,
              onPressed: text.text == 'DELETE' ? () => Navigator.pop(context, true) : null,
              child: Text(context.l10n.accountDeleteAccount),
            ),
          ],
        ),
      ),
    );
    text.dispose();
    if (confirmed != true) return;
    try {
      await _account.deleteAccount();
    } catch (error) {
      if (mounted) await showAccountError(context, accountErrorText(error));
    }
  }
}

/// A text button row (`Button("Sign out")` in a Form): the accent, or red.
class _TextRow extends StatelessWidget {
  const _TextRow({required this.title, required this.color, required this.onTap});
  final String title;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AccountListRow(
    title: Text(title, style: accountRowTitleStyle(context, color: color)),
    onTap: onTap,
  );
}

/// The closed beta: the account waits for approval. An invite code gets it in at once.
class WaitlistCard extends ConsumerStatefulWidget {
  const WaitlistCard({super.key});

  @override
  ConsumerState<WaitlistCard> createState() => _WaitlistCardState();
}

class _WaitlistCardState extends ConsumerState<WaitlistCard> {
  final _code = TextEditingController();
  bool _redeeming = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _code.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _redeem() async {
    if (_redeeming || _code.text.trim().isEmpty) return;
    setState(() {
      _redeeming = true;
      _message = null;
    });
    try {
      final result = await ref.read(accountControllerProvider.notifier).redeemInvite(_code.text);
      _message = result.message;
      if (result == InviteResult.approved) _code.clear();
    } catch (error) {
      _message = accountErrorText(error);
    }
    if (mounted) setState(() => _redeeming = false);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final account = ref.watch(accountControllerProvider);
    final blocked = account.beta == BetaStatus.blocked;
    return AccountCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // HStack(spacing: 12), centred: the symbol sits against the middle of the two lines.
          Row(
            children: [
              // iOS: `icloud.slash` when blocked, `hourglass` otherwise, pulsing while a sync runs.
              if (blocked)
                CloudSymbol(
                  mark: CloudMark.slash,
                  filled: false,
                  size: 26,
                  color: palette.secondaryText,
                  pulsing: account.isSyncing,
                )
              else
                SymbolPulse(
                  active: account.isSyncing,
                  child: Icon(CupertinoIcons.hourglass, size: 26, color: palette.primary),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      blocked ? context.l10n.accountSyncUnavailable : context.l10n.accountOnWaitlist,
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: palette.onSurface),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      blocked
                          ? context.l10n.accountStillWorks
                          : context.l10n.accountClosedBeta,
                      style: TextStyle(fontSize: 15, color: palette.secondaryText),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (!blocked) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: CupertinoTextField(
                      controller: _code,
                      placeholder: context.l10n.accountInviteCode,
                      autocorrect: false,
                      textCapitalization: TextCapitalization.characters,
                      textInputAction: TextInputAction.join,
                      onSubmitted: (_) => _redeem(),
                      // `.padding(.horizontal, 12).frame(minHeight: 44)` on `Color(.tertiarySystemFill)`.
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      decoration: BoxDecoration(
                        color: CupertinoColors.tertiarySystemFill.resolveFrom(context),
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ProminentButton(
                  title: context.l10n.accountJoin,
                  expand: false,
                  busy: _redeeming,
                  onPressed: _code.text.trim().isEmpty ? null : _redeem,
                ),
              ],
            ),
            if (_message case final message?) ...[
              const SizedBox(height: 8),
              Text(message, style: TextStyle(fontSize: 13, color: palette.secondaryText)),
            ],
            CupertinoButton(
              padding: const EdgeInsets.only(top: 8),
              minimumSize: const Size(0, 28),
              onPressed: account.isSyncing
                  ? null
                  : () => unawaited(ref.read(accountControllerProvider.notifier).syncNow()),
              child: Text(context.l10n.accountCheckAgain, style: const TextStyle(fontSize: 13)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Sync status, counts and Sync now.
class SyncCard extends ConsumerWidget {
  const SyncCard({super.key, required this.onSyncNow});
  final VoidCallback onSyncNow;

  static String title(AccountState account) {
    final l10n = currentL10n();
    if (account.isSyncing) return l10n.accountSyncing;
    final last = account.lastSync;
    return last == null ? l10n.accountNotSyncedYet : l10n.accountSyncedAgo(accountNamedAgo(last));
  }

  static String subtitle(AccountState account) {
    if (account.lastError case final error?) return error;
    final summary = account.lastSummary;
    final l10n = currentL10n();
    if (summary == null) return l10n.accountLibraryProgressCategories;
    final changes = summary.applied.total;
    final added = summary.applied.added;
    return [
      changes == 0 ? l10n.accountUpToDateCap : l10n.accountChangesFromOthers(changes),
      if (added > 0) l10n.accountNewTitles(added),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final account = ref.watch(accountControllerProvider);
    Widget stat(int value, String label) => Expanded(
      child: Column(
        children: [
          Text(
            // `value.formatted()`: "1,234".
            groupedCount(value),
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: palette.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(label, style: TextStyle(fontSize: 11, color: palette.secondaryText)),
        ],
      ),
    );
    Widget divider() => Container(width: 0.5, height: 28, color: palette.separator);
    final counts = account.counts;
    return AccountCard(
      child: Column(
        children: [
          Row(
            children: [
              // iOS `checkmark.icloud.fill`, or `exclamationmark.icloud.fill` in orange; pulsing while syncing.
              CloudSymbol(
                mark: account.lastError == null ? CloudMark.check : CloudMark.exclamation,
                size: 28,
                color: account.lastError == null ? palette.primary : CupertinoColors.systemOrange,
                pulsing: account.isSyncing,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title(account),
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: palette.onSurface),
                    ),
                    Text(subtitle(account), style: TextStyle(fontSize: 15, color: palette.secondaryText)),
                  ],
                ),
              ),
            ],
          ),
          if (counts != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                stat(counts.library, context.l10n.accountStatInLibrary),
                divider(),
                stat(counts.progress, context.l10n.accountStatReadWatched),
                divider(),
                stat(counts.categories, context.l10n.accountStatCategories),
              ],
            ),
          ],
          const SizedBox(height: 12),
          ProminentButton(title: context.l10n.accountSyncNow, busy: account.isSyncing, onPressed: onSyncNow),
        ],
      ),
    );
  }
}

class _DeviceRow extends ConsumerWidget implements SettingsSeparatorInset {
  const _DeviceRow({required this.device, required this.isThis, required this.onRemove});

  @override
  double get separatorInset => SettingsMetrics.inset + SettingsMetrics.iconSize + 12;

  final AccountDevice device;
  final bool isThis;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final platform = AccountPlatform.fromName(device.platform);
    ref.watch(continueOnCenterProvider);
    final status = isThis
        ? (ref.watch(nowPlayingPublisherProvider) ? context.l10n.accountSharing : context.l10n.accountNotSharing)
        : ref.read(continueOnCenterProvider.notifier).playingNow(device.id);
    final detail = [
      platform?.title ?? device.platform,
      if (device.appVersion.isNotEmpty) 'v${device.appVersion}',
      if (device.lastSeen case final seen? when !isThis) accountNamedAgo(seen),
    ].join(' · ');
    // iOS `DeviceRow`: HStack(spacing: 12) of a grey SettingsIcon, the name (body) over the detail and the Continue on
    // status (caption), and "This device" in caption medium.
    final row = AccountListRow(
      leading: AccountDeviceIcon(platform: platform),
      leadingWidth: SettingsMetrics.iconSize,
      minHeight: SettingsMetrics.subtitleRowHeight,
      title: Text(
        device.name.isEmpty ? (platform?.title ?? context.l10n.accountDevice) : device.name,
        style: accountRowTitleStyle(context),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(detail, style: accountRowCaptionStyle(context)),
          if (status != null)
            Text(status, style: accountRowCaptionStyle(context, color: palette.readableAccent(palette.background))),
        ],
      ),
      trailing: isThis ? Text(context.l10n.accountThisDevice, style: accountRowCaptionStyle(context, weight: FontWeight.w500)) : null,
    );
    if (isThis) return row;
    // `.swipeActions { Button("Remove", role: .destructive) }`: the swipe reveals Remove, a full swipe runs it.
    return SwipeActionsRow(
      key: ValueKey(device.id),
      actions: [SwipeAction(label: context.l10n.commonRemove, color: CupertinoColors.systemRed, onTap: onRemove)],
      child: ColoredBox(color: settingsCardColor(context), child: row),
    );
  }
}

/// The top of the main Settings list, as the Apple Account row in iOS Settings (`AccountSettingsRow`): the
/// account's picture, name and when it last synced when signed in; otherwise an invitation to turn it on. A
/// drop-in for `AccountRow` in `features/settings`.
class AccountSettingsRow extends ConsumerWidget {
  const AccountSettingsRow({super.key, required this.onTap});

  /// Opens Settings › Yorin account (the integrator pushes [AccountSettingsScreen]).
  final VoidCallback onTap;

  static String subtitle(AccountState account, {DateTime? now}) {
    final l10n = currentL10n();
    if (!account.available) return l10n.accountNotSignedIn;
    if (!account.enabled) return l10n.accountSyncYourLibraryBeta;
    if (!account.isSignedIn) return l10n.accountSignInToSync;
    if (account.isSyncing) return l10n.accountRowSyncing;
    if (account.beta == BetaStatus.waitlist) return l10n.accountRowWaitlist;
    if (account.lastError != null || account.beta == BetaStatus.blocked) return l10n.accountRowPaused;
    final last = account.lastSync;
    if (last != null) return l10n.accountRowSynced(accountAgo(last, now: now));
    return l10n.accountRowNotSynced;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final account = ref.watch(accountControllerProvider);
    final base = CupertinoTheme.of(context).textTheme.textStyle;
    // iOS: a 58 pt avatar (the 52 pt person.crop.circle.fill while signed out), title3 semibold and subheadline,
    // 4 pt extra vertical padding; a NavigationLink chevron only when the account backend exists.
    return SettingsRowBody(
      minHeight: 96,
      padding: const EdgeInsets.fromLTRB(16, 4 + 15, 16, 4 + 15),
      identifier: 'settings.account.row',
      onTap: account.available
          ? onTap
          : () => showAccountError(context, '', title: context.l10n.accountUnavailableInBuild),
      child: Row(
        children: [
          if (account.isSignedIn)
            AccountAvatar(url: account.avatarUrl, name: account.displayName, size: 58)
          else
            ExcludeSemantics(
              child: SizedBox(
                width: 58,
                height: 58,
                child: Center(
                  child: Container(
                    width: 54,
                    height: 54,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF7D7AFF), CupertinoColors.systemIndigo],
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: const _PersonGlyph(),
                  ),
                ),
              ),
            ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  account.isSignedIn ? account.displayName : context.l10n.accountYorinAccount,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: base.copyWith(
                    fontSize: 20,
                    height: 25 / 20,
                    fontWeight: FontWeight.w600,
                    color: palette.onSurface,
                    letterSpacing: -0.45,
                  ),
                ),
                const SizedBox(height: 2),
                _Ticking(
                  builder: (now) => Text(
                    subtitle(account, now: now),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: base.copyWith(
                      fontSize: 15,
                      height: 20 / 15,
                      letterSpacing: -0.23,
                      color: CupertinoColors.secondaryLabel.resolveFrom(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (account.available) const SettingsChevron(),
        ],
      ),
    );
  }
}

/// SF `person.crop.circle.fill`'s figure: a head and shoulders cut by the circle.
class _PersonGlyph extends StatelessWidget {
  const _PersonGlyph();

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _PersonPainter());
}

class _PersonPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFFFFFFFF);
    final w = size.width;
    canvas.drawCircle(Offset(w / 2, w * 0.37), w * 0.18, paint);
    canvas.drawOval(Rect.fromCenter(center: Offset(w / 2, w * 0.98), width: w * 0.78, height: w * 0.56), paint);
  }

  @override
  bool shouldRepaint(_PersonPainter oldDelegate) => false;
}

/// Settings › Friends, under the account row while signed in: a badge for unseen recommendations and incoming
/// friend requests (iOS `AccountFriendsSettingsRow`).
class AccountFriendsSettingsRow extends ConsumerWidget {
  const AccountFriendsSettingsRow({super.key});

  static String detail(AccountState account) {
    final parts = [
      if (account.unseenRecommendations case final n when n > 0)
        currentL10n().accountNewRecommendations(n),
      if (account.incomingRequests case final n when n > 0) currentL10n().accountFriendRequests(n),
    ];
    return parts.isEmpty ? currentL10n().accountRecommendationsAndActivity : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountControllerProvider);
    // `if app.account.isAvailable, app.account.isSignedIn`.
    if (!account.available || !account.isSignedIn) return const SizedBox.shrink();
    // The badge, then the NavigationLink's own chevron (the settings chevron every row draws).
    return SettingsRow(
      title: context.l10n.accountFriends,
      subtitle: detail(account),
      icon: CupertinoIcons.person_2_fill,
      symbol: 'person.2.fill',
      color: CupertinoColors.systemPink,
      identifier: 'settings.friends.row',
      // A trailing widget turns off the row's own chevron, so the badge carries it (as Download manager does).
      trailing: account.badgeCount > 0
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CountBadge(count: account.badgeCount),
                const SettingsChevron(),
              ],
            )
          : null,
      onTap: () => pushSettingsPage(context, context.l10n.accountFriends, const AccountFriendsScreen()),
    );
  }
}

/// Rebuilds every 30 s, so "synced 2 min ago" stays current while Settings is open.
class _Ticking extends StatefulWidget {
  const _Ticking({required this.builder});
  final Widget Function(DateTime now) builder;

  @override
  State<_Ticking> createState() => _TickingState();
}

class _TickingState extends State<_Ticking> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(DateTime.now());
}
