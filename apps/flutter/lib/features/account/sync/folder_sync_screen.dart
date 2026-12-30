import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/haptics.dart';
import '../../../data/account/folder/folder_sync.dart';
import '../../../data/settings/settings_providers.dart' show boolSettingProvider;
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../l10n/l10n.dart';
import '../../browse/swipe_actions.dart';
import '../../settings/widgets/settings_controls.dart';
import '../../settings/widgets/settings_group.dart';
import '../../settings/widgets/settings_page.dart';
import '../account_controller.dart';
import '../account_providers.dart';
import '../account_state.dart';
import '../widgets/account_widgets.dart';
import 'folder_sync_controller.dart';
import 'sync_schedule.dart';

/// Settings › Sync (iOS `SyncSettingsView`). The Sync page of Settings shows these groups with [FolderSyncGroups].
class FolderSyncScreen extends ConsumerWidget {
  const FolderSyncScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      SettingsPage(title: context.l10n.accountSyncTitle, children: const [FolderSyncGroups()]);
}

/// The Sync page's groups as one widget, to place inside a settings page's list (iOS `SyncSettingsView`): the hero
/// card, the folder and frequency, other devices, status, this device's name, Continuity, what syncs and Stop syncing.
class FolderSyncGroups extends ConsumerWidget {
  const FolderSyncGroups({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(folderSyncControllerProvider);
    final controller = ref.read(folderSyncControllerProvider.notifier);
    final palette = context.palette;
    Future<void> syncNow() async {
      await controller.syncNow();
      Haptics.play(
        ref.read(folderSyncControllerProvider).lastError == null ? HapticEvent.success : HapticEvent.failure,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          background: const Color(0x00000000),
          children: [
            _SyncHero(
              sync: sync,
              chooseFolder: () => unawaited(controller.chooseFolder()),
              syncNow: () => unawaited(syncNow()),
            ),
          ],
        ),
        if (sync.isConfigured) ...[
          SettingsGroup(
            footer:
                context.l10n.accountSyncPickupFooter,
            children: [
              SettingsRow(
                title: context.l10n.accountSyncFolder,
                subtitle: sync.folderName,
                icon: CupertinoIcons.folder_fill,
                color: CupertinoColors.systemBlue,
                detail: context.l10n.accountChange,
                // A Button around the label (`.foregroundStyle(.primary)`) and "Change" (`.secondary`): the tint.
                titleColor: buttonRowTint(context),
                subtitleColor: buttonRowSecondaryTint(context),
                detailColor: buttonRowSecondaryTint(context),
                chevron: false,
                onTap: () => unawaited(controller.chooseFolder()),
              ),
              SettingsPickerRow<SyncFrequency>(
                title: context.l10n.accountSyncTitle,
                subtitle: sync.frequency.explanation,
                icon: CupertinoIcons.arrow_2_circlepath,
                color: CupertinoColors.systemGreen,
                value: sync.frequency,
                options: [for (final f in SyncFrequency.values) (f, f.title)],
                onChanged: (f) => unawaited(controller.setFrequency(f)),
              ),
              if (sync.frequency == SyncFrequency.daily)
                _LabeledRow(title: context.l10n.accountNextAutomaticSync, value: _nextSyncText(sync)),
            ],
          ),
          _devices(context, sync, controller),
          if (sync.pending.isNotEmpty || sync.problems.isNotEmpty || sync.lastError != null)
            SettingsGroup(
              children: [
                if (sync.pending.isNotEmpty)
                  _StatusLine(
                    icon: CupertinoIcons.cloud_download,
                    color: palette.secondaryText,
                    text: context.l10n.accountPendingFiles(sync.pending.length),
                  ),
                for (final problem in sync.problems)
                  _StatusLine(
                    icon: CupertinoIcons.exclamationmark_triangle,
                    color: CupertinoColors.systemOrange,
                    text: problem,
                  ),
                if (sync.lastError case final error?)
                  _StatusLine(icon: CupertinoIcons.xmark_octagon, color: CupertinoColors.systemRed, text: error),
              ],
            ),
        ],
        SettingsGroup(
          header: context.l10n.accountThisDevice,
          footer: context.l10n.accountThisDeviceFooter,
          children: const [_DeviceNameRow()],
        ),
        SettingsGroup(
          header: context.l10n.accountContinuity,
          footer: context.l10n.accountContinuityFooter,
          children: [
            SettingsSwitchRow(
              title: context.l10n.accountSpotlight,
              subtitle: context.l10n.accountSpotlightSubtitle,
              icon: CupertinoIcons.search,
              color: CupertinoColors.systemGrey,
              value: ref.watch(boolSettingProvider(AccountKeys.spotlight)),
              onChanged: (on) => ref.read(boolSettingProvider(AccountKeys.spotlight).notifier).set(on),
            ),
            SettingsSwitchRow(
              title: context.l10n.accountHandoff,
              subtitle: context.l10n.accountHandoffSubtitle,
              icon: CupertinoIcons.device_laptop,
              color: CupertinoColors.systemBlue,
              value: ref.watch(boolSettingProvider(AccountKeys.handoff)),
              onChanged: (on) => ref.read(boolSettingProvider(AccountKeys.handoff).notifier).set(on),
            ),
          ],
        ),
        SettingsGroup(header: context.l10n.accountWhatSyncs, hasLeading: false, children: const [SyncedThings()]),
        if (sync.isConfigured)
          SettingsGroup(
            footer: context.l10n.accountStopSyncingFooter,
            children: [
              SettingsButtonRow(
                title: context.l10n.accountStopSyncing,
                destructive: true,
                onTap: () => unawaited(_confirmStop(context, controller)),
              ),
            ],
          ),
      ],
    );
  }

  /// "13 Nov 2026 at 18:04", or when the app next opens if a sync is already due.
  static String _nextSyncText(FolderSyncState sync) {
    final next = sync.nextAutomaticSync;
    if (next == null || !next.isAfter(DateTime.now())) return currentL10n().accountNextTimeAppOpens;
    return accountDateTime(next);
  }

  Widget _devices(BuildContext context, FolderSyncState sync, FolderSyncController controller) {
    final palette = context.palette;
    return SettingsGroup(
      header: context.l10n.accountOtherDevices,
      hasLeading: sync.peers.isNotEmpty,
      footer: sync.peers.isEmpty ? null : context.l10n.accountOtherDevicesFooter,
      children: [
        if (sync.peers.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 11),
            child: Text(
              sync.lastSync == null ? context.l10n.accountSyncOnceToSee : context.l10n.accountNoOtherDevices,
              style: IosType.body.copyWith(color: palette.secondaryText),
            ),
          ),
        for (final peer in sync.peers) _PeerRow(peer: peer, onForget: () => unawaited(controller.forget(peer))),
      ],
    );
  }

  static Future<void> _confirmStop(BuildContext context, FolderSyncController controller) async {
    final confirmed = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text(context.l10n.accountStopSyncingThisDevice),
        actions: [
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.accountStopSyncing),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(context.l10n.commonCancel),
        ),
      ),
    );
    if (confirmed == true) await controller.setFolder(null);
  }
}

/// iOS `SyncHero`: how the last sync went and the main action, on a card.
class _SyncHero extends StatelessWidget implements SettingsSeparatorInset {
  const _SyncHero({required this.sync, required this.chooseFolder, required this.syncNow});

  final FolderSyncState sync;
  final VoidCallback chooseFolder;
  final VoidCallback syncNow;

  @override
  double get separatorInset => 0;

  static String title(FolderSyncState sync) {
    final l10n = currentL10n();
    if (!sync.isConfigured) return l10n.accountSyncIsOff;
    if (sync.isSyncing) return l10n.accountSyncing;
    final last = sync.lastSync;
    return last == null ? l10n.accountNotSyncedYet : l10n.accountSyncedAgo(accountNamedAgo(last));
  }

  static String subtitle(FolderSyncState sync) {
    final folder = sync.folderName;
    final l10n = currentL10n();
    if (folder == null) return l10n.accountSyncPickFolder;
    final devices = sync.peers.length;
    final total = sync.lastChanges;
    return [
      l10n.accountInFolder(folder),
      if (devices > 0) l10n.accountWithOtherDevices(devices),
      if (sync.lastSync != null) total == 0 ? l10n.accountUpToDate : l10n.accountChangesCount(total),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final card = context.palette.card(dark: context.isDark);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(Radii.card)),
      child: Column(
        children: [
          CloudSymbol(
            mark: sync.isConfigured ? CloudMark.sync : CloudMark.slash,
            size: 34,
            color: palette.primary,
            cutout: card,
            pulsing: sync.isSyncing,
          ),
          const SizedBox(height: 12),
          Semantics(
            header: true,
            child: Text(
              title(sync),
              style: IosType.headline.copyWith(color: palette.onSurface),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle(sync),
            textAlign: TextAlign.center,
            style: IosType.subheadline.copyWith(color: palette.secondaryText),
          ),
          const SizedBox(height: 12),
          ProminentButton(
            title: sync.isConfigured ? context.l10n.accountSyncNow : context.l10n.accountChooseSyncFolder,
            busy: sync.isSyncing,
            onPressed: sync.isSyncing ? null : (sync.isConfigured ? syncNow : chooseFolder),
          ),
        ],
      ),
    );
  }
}

/// SwiftUI's `LabeledContent` in subheadline: the title, and the value in secondary text on the right.
class _LabeledRow extends StatelessWidget {
  const _LabeledRow({required this.title, required this.value});

  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: IosType.subheadline.copyWith(color: palette.onSurface)),
          ),
          Text(value, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
        ],
      ),
    );
  }
}

/// A footnote `Label` in the status section.
class _StatusLine extends StatelessWidget implements SettingsSeparatorInset {
  const _StatusLine({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  double get separatorInset => 13.3 + 29 + 15;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(13.3, 11, SettingsMetrics.inset, 11),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 29, child: Icon(icon, size: 15, color: color)),
        const SizedBox(width: 15),
        Expanded(
          child: Text(text, style: IosType.footnote.copyWith(color: color)),
        ),
      ],
    ),
  );
}

/// Another device in the folder (iOS `PeerRow`), with a trailing swipe to forget it.
/// The SF Symbol of another device's row (iOS `SyncSettingsView`).
String peerSymbol(String model) => model.toLowerCase().contains('ipad') ? 'ipad' : 'iphone';

class _PeerRow extends StatelessWidget {
  const _PeerRow({required this.peer, required this.onForget});

  final FolderSyncPeer peer;
  final VoidCallback onForget;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final device = peer.device;
    final row = SettingsRow(
      title: device.name.isEmpty ? context.l10n.accountDevice : device.name,
      subtitle: context.l10n.accountPeerSubtitle(device.brand, peer.libraryCount),
      // iOS: `ipad` when the peer's model names one, else `iphone`.
      icon: CupertinoIcons.device_phone_portrait,
      symbol: peerSymbol(device.model),
      color: device.brand == 'Tachiyomi' ? CupertinoColors.systemIndigo : CupertinoColors.systemPink,
      chevron: false,
      trailing: Text(
        accountNamedAgo(DateTime.fromMillisecondsSinceEpoch(peer.writtenAt)),
        style: IosType.caption.copyWith(color: palette.secondaryText),
      ),
    );
    return SwipeActionsRow(
      actions: [
        // `Button("Forget", role: .destructive)`: text only.
        SwipeAction(label: context.l10n.accountForget, color: CupertinoColors.systemRed, onTap: onForget),
      ],
      child: ColoredBox(color: settingsCardColor(context), child: row),
    );
  }
}

/// "Device name" with an editable trailing field (iOS `TextField(UIDevice.current.model, text: $sync.deviceName)`).
class _DeviceNameRow extends ConsumerStatefulWidget implements SettingsRowLeading {
  const _DeviceNameRow();

  @override
  bool get hasIcon => true;

  @override
  ConsumerState<_DeviceNameRow> createState() => _DeviceNameRowState();
}

class _DeviceNameRowState extends ConsumerState<_DeviceNameRow> {
  late final TextEditingController _name = TextEditingController(
    text: ref.read(accountControllerProvider.notifier).storedDeviceName,
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final pad = isPadIdiom(context);
    return SettingsRow(
      title: context.l10n.accountDeviceName,
      icon: CupertinoIcons.device_phone_portrait,
      color: CupertinoColors.systemGrey,
      chevron: false,
      trailing: SizedBox(
        width: 170,
        child: CupertinoTextField(
          controller: _name,
          // iOS `UIDevice.current.model`: the generic "iPhone" or "iPad", never the device's own name.
          placeholder: pad
              ? 'iPad'
              : (defaultTargetPlatform == TargetPlatform.iOS ? 'iPhone' : ref.watch(accountDeviceInfoProvider).name),
          textAlign: TextAlign.end,
          textInputAction: TextInputAction.done,
          decoration: null,
          padding: EdgeInsets.zero,
          style: IosType.body.copyWith(color: palette.secondaryText),
          placeholderStyle: IosType.body.copyWith(color: CupertinoColors.placeholderText.resolveFrom(context)),
          onChanged: (text) => unawaited(ref.read(accountControllerProvider.notifier).setDeviceName(text)),
        ),
      ),
    );
  }
}

/// What travels between devices, and what does not (iOS `SyncedThings`).
class SyncedThings extends StatelessWidget {
  const SyncedThings({super.key});

  static List<(IconData, String)> synced(L10n l10n) => [
        (CupertinoIcons.book_fill, l10n.accountSyncedLibrary),
        (CupertinoIcons.checkmark_circle_fill, l10n.accountSyncedRead),
        (CupertinoIcons.clock_fill, l10n.accountSyncedHistory),
        (CupertinoIcons.arrow_2_circlepath, l10n.accountSyncedTrackers),
        (CupertinoIcons.slider_horizontal_3, l10n.accountSyncedReaderSettings),
        (CupertinoIcons.pencil, l10n.accountSyncedEdits),
        (CupertinoIcons.photo_fill, l10n.accountSyncedCovers),
        (CupertinoIcons.gear_alt_fill, l10n.accountSyncedSettings),
      ];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget line(IconData icon, String text, Color color, Color iconColor) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 24, child: Icon(icon, size: 16, color: iconColor)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: IosType.subheadline.copyWith(color: color)),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(SettingsMetrics.inset, 15, SettingsMetrics.inset, 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (icon, text) in synced(context.l10n)) line(icon, text, palette.onSurface, palette.primary),
          line(
            CupertinoIcons.minus_circle,
            context.l10n.accountSyncedStays,
            palette.secondaryText,
            palette.secondaryText,
          ),
        ],
      ),
    );
  }
}
