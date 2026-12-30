import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/account/setup/setup_overview.dart';
import '../../../design/theme.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../l10n/l10n.dart';
import '../../browse/swipe_actions.dart';
import '../../settings/widgets/settings_group.dart';
import '../account_controller.dart';
import '../widgets/account_widgets.dart';
import 'setup_sync_controller.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../design/widgets/page_sheet.dart';

/// Opens the screen where the user finishes a "Needs you" row: its sign-in form (servers, prefilled from
/// [SetupOverviewItem.fields]) or the add-on's private-link field. The integrator provides it, since those screens
/// belong to other features (iOS `SetupSheetContent.open`); null leaves the button out.
typedef SetupNeedsYouOpener = Future<void> Function(BuildContext context, SetupOverviewItem item);

final setupNeedsYouOpenerProvider = Provider<SetupNeedsYouOpener?>((ref) => null);

/// Settings › Account › Sources and extensions (the switch) and "Set up from your account" (the row that opens the
/// sheet), after the Sync card (`docs/design/setup-sync/setup-Account.dc.html`).
class SetupSyncSection extends ConsumerStatefulWidget {
  const SetupSyncSection({super.key});

  @override
  ConsumerState<SetupSyncSection> createState() => _SetupSyncSectionState();
}

class _SetupSyncSectionState extends ConsumerState<SetupSyncSection> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(ref.read(setupSyncControllerProvider.notifier).refresh()));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final setup = ref.watch(setupSyncControllerProvider);
    final controller = ref.read(setupSyncControllerProvider.notifier);
    return SettingsGroup(
      header: context.l10n.accountSourcesAndExtensions,
      footer: context.l10n.accountSetupFooter,
      children: [
        SettingsSwitchRow(
          title: context.l10n.accountSourcesAndExtensions,
          subtitle: context.l10n.accountSourcesSubtitle,
          icon: CupertinoIcons.square_stack_3d_up_fill,
          color: CupertinoColors.systemTeal,
          value: setup.enabled,
          onChanged: (on) async {
            await controller.setEnabled(on);
            if (on) unawaited(ref.read(accountControllerProvider.notifier).syncNow());
          },
        ),
        if (setup.enabled)
          SettingsRow(
            title: context.l10n.accountSetUpFromAccount,
            subtitle: setup.hasAny ? setup.subtitle : context.l10n.accountNothingFromAccount,
            icon: CupertinoIcons.arrow_2_circlepath,
            color: CupertinoColors.systemOrange,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (setup.needsYou > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: palette.primary.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(100),
                    ),
                    child: Text(
                      '${setup.needsYou}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: palette.readableAccent(palette.background),
                      ),
                    ),
                  ),
                const SizedBox(width: 6),
                const CupertinoListTileChevron(),
              ],
            ),
            onTap: () => showSetupSheet(context),
          ),
      ],
    );
  }
}

/// Opens "Set up from your account" as a sheet.
Future<void> showSetupSheet(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final controller = container.read(setupSyncControllerProvider.notifier);
  controller.setSheetOpen(true);
  await Navigator.of(context, rootNavigator: true).push(
    pageSheetRoute<void>((_) => const SetupSheet()),
  );
  controller.setSheetOpen(false);
  unawaited(controller.noticedUnavailable());
}

/// The sheet, after `setup-Sheet.dc.html`: Needs you (an action opens the right screen), Failed (Retry), Not on this
/// device (folded once seen), Set up (folded) and Skipped.
class SetupSheet extends ConsumerStatefulWidget {
  const SetupSheet({super.key});

  @override
  ConsumerState<SetupSheet> createState() => _SetupSheetState();
}

class _SetupSheetState extends ConsumerState<SetupSheet> {
  bool _showsUnavailable = false;
  bool _showsDone = false;
  bool _showsSkipped = false;

  SetupSyncController get _controller => ref.read(setupSyncControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    // The first time, what this device can't run is shown open; after that it is a quiet count.
    _showsUnavailable = (ref.read(setupSyncControllerProvider).overview?.newUnavailable ?? 0) > 0;
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_controller.reevaluate()));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final setup = ref.watch(setupSyncControllerProvider);
    final overview = setup.overview ?? SetupOverview();
    final opener = ref.watch(setupNeedsYouOpenerProvider);
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(context.l10n.accountSetUpFromAccount),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
        automaticallyImplyLeading: false,
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonDone, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32).plusBottomInset(context),
          children: [
            _summary(overview),
            if (overview.needsYou.isNotEmpty)
              SettingsGroup(
                header: context.l10n.accountNeedsYou,
                children: [
                  if (overview.needsYou.where((i) => i.installsHere).length > 1)
                    _installAllRow(overview.needsYou.where((i) => i.installsHere).map((i) => i.key).toSet(), setup.busy),
                  for (final item in overview.needsYou)
                    _row(
                      item,
                      tint: palette.primary,
                      skippable: true,
                      trailing: item.installsHere
                          ? (setup.busy.contains(item.key)
                              ? const CupertinoActivityIndicator()
                              : ProminentButton(
                                  title: item.action,
                                  small: true,
                                  expand: false,
                                  onPressed: () => unawaited(_controller.installNow({item.key})),
                                ))
                          : opener == null
                          ? null
                          : ProminentButton(
                              title: item.action,
                              small: true,
                              expand: false,
                              onPressed: () async {
                                await opener(context, item);
                                unawaited(_controller.reevaluate());
                              },
                            ),
                    ),
                ],
              ),
            if (overview.failed.isNotEmpty)
              SettingsGroup(
                header: context.l10n.accountFailed,
                children: [
                  for (final item in overview.failed)
                    _row(
                      item,
                      icon: CupertinoIcons.exclamationmark_circle,
                      tint: CupertinoColors.systemRed,
                      skippable: true,
                      trailing: setup.busy.contains(item.key)
                          ? const CupertinoActivityIndicator()
                          : TintedButton(title: context.l10n.commonRetry, onPressed: () => unawaited(_controller.retry(item.key))),
                    ),
                ],
              ),
            if (overview.unavailable.isNotEmpty || overview.done.isNotEmpty)
              SettingsGroup(
                footer: overview.unavailable.isEmpty
                    ? null
                    : context.l10n.accountUnavailableFooter,
                children: [
                  if (overview.unavailable.isNotEmpty) ...[
                    _group(
                      context.l10n.accountNotOnThisDevice,
                      overview.unavailableLine,
                      overview.unavailable.length,
                      _showsUnavailable,
                      () => setState(() => _showsUnavailable = !_showsUnavailable),
                    ),
                    if (_showsUnavailable)
                      for (final item in overview.unavailable)
                        // iOS `iphone.slash`.
                        _row(item, icon: CupertinoIcons.device_phone_portrait, tint: palette.secondaryText, skippable: true),
                  ],
                  if (overview.done.isNotEmpty) ...[
                    _group(context.l10n.accountSetUp, overview.doneLine, overview.done.length, _showsDone,
                        () => setState(() => _showsDone = !_showsDone)),
                    if (_showsDone)
                      for (final item in overview.done)
                        _row(item, icon: CupertinoIcons.checkmark_circle, tint: CupertinoColors.systemGreen),
                  ],
                ],
              ),
            if (overview.skipped.isNotEmpty)
              SettingsGroup(
                footer: context.l10n.accountSkippedFooter,
                children: [
                  _group(context.l10n.accountSkipped, context.l10n.accountNotSetUpHere, overview.skipped.length, _showsSkipped,
                      () => setState(() => _showsSkipped = !_showsSkipped)),
                  if (_showsSkipped)
                    for (final item in overview.skipped)
                      _row(
                        item,
                        icon: CupertinoIcons.slash_circle,
                        tint: palette.secondaryText,
                        trailing: setup.busy.contains(item.key)
                            ? const CupertinoActivityIndicator()
                            : TintedButton(title: context.l10n.accountSetUpHere, onPressed: () => unawaited(_controller.unskip(item.key))),
                      ),
                ],
              ),
            if (overview.isEmpty)
              SettingsGroup(
                hasLeading: false,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      context.l10n.accountSetupEmpty,
                      style: TextStyle(fontSize: 15, color: palette.secondaryText),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _summary(SetupOverview overview) {
    final palette = context.palette;
    final last = overview.lastChange;
    final fraction = overview.total == 0 ? 0.0 : overview.ready / overview.total;
    return SettingsGroup(
      hasLeading: false,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    context.l10n.accountReadyOf(overview.ready, overview.total),
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: palette.onSurface),
                  ),
                  if (last != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      context.l10n.accountSetUpAgo(accountNamedAgo(DateTime.fromMillisecondsSinceEpoch(last))),
                      style: TextStyle(fontSize: 13, color: palette.secondaryText),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: SizedBox(
                  height: 4,
                  child: Stack(
                    children: [
                      Container(color: palette.onSurface.withValues(alpha: 0.12)),
                      FractionallySizedBox(widthFactor: fraction.clamp(0, 1), child: Container(color: palette.primary)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _group(String title, String detail, int count, bool open, VoidCallback toggle) {
    final palette = context.palette;
    return AccountListRow(
      title: Text(title, style: accountRowTitleStyle(context)),
      subtitle: detail.isEmpty ? null : Text(detail, style: accountRowCaptionStyle(context)),
      minHeight: detail.isEmpty ? SettingsMetrics.rowHeight : SettingsMetrics.subtitleRowHeight,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$count',
            style: accountRowTitleStyle(context, color: palette.secondaryText)
                .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          const SizedBox(width: 6),
          AnimatedRotation(
            turns: open ? 0.25 : 0,
            duration: const Duration(milliseconds: 200),
            child: Icon(CupertinoIcons.chevron_right, size: 14, color: palette.primary),
          ),
        ],
      ),
      onTap: toggle,
    );
  }

  /// Native "Install all" (`setup_install_all`) over the rows waiting for an installer.
  Widget _installAllRow(Set<String> keys, Set<String> busy) => AccountListRow(
        minHeight: 50,
        title: const SizedBox.shrink(),
        trailing: keys.any(busy.contains)
            ? const CupertinoActivityIndicator()
            : ProminentButton(
                title: context.l10n.browseInstallAll,
                small: true,
                expand: false,
                onPressed: () => unawaited(_controller.installNow(keys)),
              ),
      );

  Widget _row(SetupOverviewItem item, {IconData? icon, required Color tint, bool skippable = false, Widget? trailing}) {
    // iOS `rowContent`: HStack(spacing: 12) of a 38 pt tinted square (the symbol, or the monogram in subheadline
    // heavy), the name (subheadline semibold, one line) over why (caption, two lines), then the trailing control.
    final base = CupertinoTheme.of(context).textTheme.textStyle;
    final content = AccountListRow(
      leading: ExcludeSemantics(
        child: Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: tint.withValues(alpha: 0.16),
            shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: icon == null
              ? Text(item.monogram, style: base.copyWith(fontSize: 15, fontWeight: FontWeight.w800, color: tint))
              : Icon(icon, color: tint, size: 20),
        ),
      ),
      leadingWidth: 38,
      minHeight: 60,
      title: Text(
        item.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: base.copyWith(fontSize: 15, height: 20 / 15, fontWeight: FontWeight.w600, color: context.palette.onSurface),
      ),
      subtitle: Text(item.why, maxLines: 2, overflow: TextOverflow.ellipsis, style: accountRowCaptionStyle(context)),
      trailing: trailing,
    );
    if (!skippable) return content;
    // `.swipeActions { Button("Don't set up here").tint(.gray) }` and the same in a context menu.
    return SwipeActionsRow(
      key: ValueKey('skip-${item.key}'),
      actions: [
        SwipeAction(
          label: context.l10n.accountDontSetUpHere,
          color: CupertinoColors.systemGrey,
          onTap: () => unawaited(_controller.skip(item.key)),
        ),
      ],
      child: GestureDetector(
        onLongPress: () => _skipMenu(item),
        child: ColoredBox(color: settingsCardColor(context), child: content),
      ),
    );
  }

  Future<void> _skipMenu(SetupOverviewItem item) => showYorinMenu(context, [
    YorinMenuAction(label: context.l10n.accountDontSetUpHere, onTap: () { unawaited(_controller.skip(item.key)); }),
  ]);
}
