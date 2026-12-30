/// A CloudStream repository in Browse (iOS `CloudStreamRepoPage.swift`): its extensions, installed and available, with
/// Install, Update and Remove on each row, a banner after an action, and Remove repository. Runs on whichever Yorin
/// server hosts the repository; the menu opens that server's page, where the repositories are managed.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/yorin_alert.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';
import '../../sources/runtime/yorin_server/cloudstream_repo_logic.dart';
import '../../sources/runtime/yorin_server/yorin_server_client.dart';
import '../../sources/runtime/yorin_server/yorin_server_other_titles.dart';
import '../browse/source_sections.dart' show languageName;
import '../sources/source_widgets.dart' show SourceBadge, SourceIconView;
import '../cloudstream_companion/companion_hub.dart' show cloudStreamCompanionProvider;
import '../cloudstream_companion/companion_ui.dart' show CloudStreamUpdateGate;
import 'server_records.dart';
import 'server_widgets.dart';
import 'yorin_server_hub.dart';
import 'yorin_server_screens.dart' show YorinServerPage;
import '../downloads/downloads_widgets.dart' show confirmDestructive;
import '../stremio/ui/stremio_addon_browse.dart' show StremioAddonBrowseScreen;
import '../stremio/ui/stremio_nav.dart' show pushStremioPage;

/// Opens a Yorin server's page.
Future<void> openYorinServerPage(BuildContext context, int serverId) =>
    Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => YorinServerPage(serverId: serverId)));

/// Opens a CloudStream repository's page.
Future<void> openCloudStreamRepo(BuildContext context, {required int serverId, required String url}) =>
    Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => CloudStreamRepoPage(serverId: serverId, url: url)));

/// A repository about to be removed, for the confirmation.
class CloudStreamRepoTarget {
  const CloudStreamRepoTarget({required this.serverId, required this.url, required this.name});
  final int serverId;
  final String url;
  final String name;
}

/// Asks before removing a CloudStream repository from its server (iOS `cloudStreamRepoRemoval`). Returns whether it
/// was removed; a failure shows "Couldn't remove the repository".
Future<bool> confirmCloudStreamRepoRemoval(BuildContext context, WidgetRef ref, CloudStreamRepoTarget target) async {
  final confirmed = await confirmDestructive(
    context,
    title: context.l10n.serversRemoveTitle(target.name),
    action: context.l10n.serversRemoveRepository,
    message: target.serverId == YorinServerRecord.companionId ? context.l10n.browseCsRemoveMessage : context.l10n.serversRemoveRepoMessage,
  );
  if (!confirmed) return false;
  try {
    await ref.read(yorinServerHubProvider.notifier).removeRepo(serverId: target.serverId, url: target.url);
    return true;
  } on Object catch (error) {
    if (context.mounted) {
      await showCupertinoDialog<void>(
        context: context,
        builder: (dialog) => YorinAlertDialog(
          title: Text(context.l10n.serversCouldntRemoveRepo),
          content: Text('$error'),
          actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(context.l10n.commonOk))],
        ),
      );
    }
    return false;
  }
}

/// One extension of a CloudStream repository: icon, name, language, types and version, with Install, Update or Remove
/// inline. An install can take a minute on a phone, so the row shows a spinner and "Installing…" until the engine
/// answers; a refusal stays on the row with Try again.
class CloudStreamExtensionRow extends ConsumerWidget {
  const CloudStreamExtensionRow({super.key, required this.serverId, required this.repoUrl, required this.ext});
  final int serverId;
  final String repoUrl;
  final YorinServerExtension ext;

  /// "English · Anime, Movie · Installed · v4", or what is running.
  static String detail(YorinServerExtension ext, CloudStreamProgress state) {
    final working = state.workingText;
    if (working != null) return working;
    final language = ext.language;
    final version = CloudStreamRepoLogic.versionLine(ext);
    return [
      if (language != null && language.isNotEmpty) languageName(language),
      if (ext.tvTypes.isNotEmpty) ext.tvTypes.take(2).join(', '),
      if (version.isNotEmpty) version,
    ].join(' · ');
  }

  void _start(WidgetRef ref, CloudStreamAction action) {
    final hub = ref.read(yorinServerHubProvider.notifier);
    hub.dismissFailure(serverId, ext.internalName);
    hub.start(action, serverId: serverId, repoUrl: repoUrl, extension: ext);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(yorinServerHubProvider);
    final state = ref.read(yorinServerHubProvider.notifier).progress(serverId, ext.internalName);
    final palette = context.palette;
    final accent = palette.readableAccent(palette.background);
    final failed = state is CloudStreamFailed ? state.message : null;
    final isCompanion = serverId == YorinServerRecord.companionId;
    final problem = failed ?? (ext.error != null && isCompanion ? context.l10n.browseCsFailedLine(ext.error!) : ext.error);
    return Semantics(
      identifier: 'cloudstream.ext.${ext.internalName}',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 4 + Spacing.s),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SourceIconView(name: ext.name, url: ext.iconUrl, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(ext.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.semibold.copyWith(color: palette.onSurface)),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          if (ext.isInstalled && state.workingText == null) ...[
                            const Icon(CupertinoIcons.checkmark_circle_fill, size: 12, color: Color(0xFF34C759)),
                            const SizedBox(width: 4),
                          ],
                          Expanded(
                            child: Text(
                              detail(ext, state),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: IosType.caption.copyWith(color: palette.secondaryText),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                if (state.workingText != null)
                  const CupertinoActivityIndicator()
                else
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // The extension's own settings, in the CloudStream add-on (native: a gear on the row).
                      if (isCompanion && ext.isInstalled && ext.hasSettings)
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(36, 36),
                          onPressed: () => ref.read(cloudStreamCompanionProvider.notifier).openSettings(ext.internalName),
                          child: Semantics(
                            label: context.l10n.browseCsSettings,
                            child: Icon(CupertinoIcons.gear, size: 20, color: palette.secondaryText),
                          ),
                        ),
                      for (final (i, action) in CloudStreamRepoLogic.actions(ext).indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        switch (action) {
                          CloudStreamAction.install =>
                            ServerPill(label: context.l10n.serversInstall, prominent: true, onPressed: () => _start(ref, CloudStreamAction.install)),
                          CloudStreamAction.update =>
                            ServerPill(label: context.l10n.serversUpdate, prominent: true, onPressed: () => _start(ref, CloudStreamAction.update)),
                          CloudStreamAction.remove =>
                            ServerPill(label: context.l10n.commonRemove, destructive: true, onPressed: () => _start(ref, CloudStreamAction.remove)),
                        },
                      ],
                    ],
                  ),
              ],
            ),
            if (problem != null)
              Padding(
                padding: const EdgeInsets.only(left: 52, top: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 13, color: warningColor),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(problem, style: IosType.footnote.copyWith(color: warningColor))),
                    if (failed != null)
                      CupertinoButton(
                        padding: const EdgeInsets.only(left: 4),
                        minimumSize: const Size(44, 22),
                        onPressed: () => _start(ref, CloudStreamRepoLogic.actions(ext).first),
                        child: Text(context.l10n.serversTryAgain, style: IosType.footnote.semibold.copyWith(color: accent)),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class CloudStreamRepoPage extends ConsumerStatefulWidget {
  const CloudStreamRepoPage({super.key, required this.serverId, required this.url});
  final int serverId;
  final String url;

  @override
  ConsumerState<CloudStreamRepoPage> createState() => _CloudStreamRepoPageState();
}

class _CloudStreamRepoPageState extends ConsumerState<CloudStreamRepoPage> {
  String? _failure;
  var _loadedOnce = false;
  Timer? _noticeTimer;
  int? _noticeShown;

  YorinServerHub get _hub => ref.read(yorinServerHubProvider.notifier);

  YorinServerRecord? get _record => _hub.serverHostingRepo(widget.url) ?? _hub.server(widget.serverId);

  YorinServerRepo? _repo(YorinServerRecord? record) {
    if (record == null) return null;
    final wanted = CloudStreamRepoLogic.key(widget.url);
    return (_hub.repoCache[record.serverId] ?? const <YorinServerRepo>[])
        .where((r) => CloudStreamRepoLogic.key(r.url) == wanted)
        .firstOrNull;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final record = _record;
    if (record == null) {
      if (mounted) setState(() => _loadedOnce = true);
      return;
    }
    await _hub.refresh(record.serverId);
    final now = _hub.server(record.serverId);
    if (now != null && now.parsedState == ServerState.connected) {
      try {
        await _hub.repos(now);
        _failure = null;
      } on Object catch (error) {
        _failure = '$error';
      }
    }
    if (mounted) setState(() => _loadedOnce = true);
  }

  Future<void> _menu(YorinServerRecord? record, YorinServerRepo? repo) => showYorinMenu(context, [
        if (record != null && !record.isCompanion)
          YorinMenuAction(
            label: context.l10n.serversYorinServerPage,
            icon: CupertinoIcons.device_desktop,
            symbol: 'server.rack',
            onTap: () => openYorinServerPage(context, record.serverId),
          ),
        YorinMenuAction(label: context.l10n.serversRefresh, icon: CupertinoIcons.arrow_clockwise, symbol: 'arrow.clockwise', onTap: () => _load()),
        if (record != null && record.isCompanion && repo != null && repo.extensions.any(CloudStreamRepoLogic.hasUpdate))
          YorinMenuAction(
            label: context.l10n.browseCsUpdateAll,
            icon: CupertinoIcons.arrow_down_circle,
            symbol: 'arrow.down.circle',
            onTap: () async {
              try {
                await ref.read(cloudStreamCompanionProvider.notifier).updateAll(repo.url);
              } on Object {
                // The extensions that failed show their error in the list; the rest were updated.
              }
              if (mounted) await _load();
            },
          ),
        if (record != null)
          YorinMenuAction(
            label: context.l10n.serversRemoveRepository,
            icon: CupertinoIcons.trash,
            symbol: 'trash',
            destructive: true,
            onTap: () async {
              final target = CloudStreamRepoTarget(
                serverId: record.serverId,
                url: repo?.url ?? widget.url,
                name: repo?.name ?? context.l10n.serversThisRepository,
              );
              if (await confirmCloudStreamRepoRemoval(context, ref, target) && mounted) Navigator.of(context).maybePop();
            },
          ),
      ]);

  @override
  Widget build(BuildContext context) {
    final page = _buildPage(context);
    // The CloudStream add-on is older than Yorin needs: one Update sheet, and closing it leaves the page.
    if (_record?.isCompanion != true) return page;
    return CloudStreamUpdateGate(onLeave: () => unawaited(Navigator.of(context).maybePop()), child: page);
  }

  Widget _buildPage(BuildContext context) {
    ref.watch(yorinServerHubProvider);
    final palette = context.palette;
    final record = _record;
    final repo = _repo(record);
    final connected = record?.parsedState == ServerState.connected;
    final checking = record != null && _hub.checking.contains(record.serverId);
    final ordered = repo == null ? const <YorinServerExtension>[] : CloudStreamRepoLogic.ordered(repo.extensions);
    final installed = [for (final e in ordered) if (e.isInstalled) e];
    final available = [for (final e in ordered) if (!e.isInstalled) e];
    final notice = _hub.notice;
    if (notice != null && notice.id != _noticeShown) {
      _noticeShown = notice.id;
      _noticeTimer?.cancel();
      _noticeTimer = Timer(const Duration(seconds: 7), () {
        if (_hub.notice?.id == notice.id) _hub.clearNotice();
      });
    }
    return Semantics(
      identifier: 'cloudstream.repo',
      child: Stack(
        children: [
          ServerPage.list(
            title: repo?.name ?? context.l10n.serversCloudStreamRepo,
            onRefresh: _load,
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              onPressed: () => _menu(record, repo),
              child: Semantics(label: context.l10n.serversMore, child: Icon(CupertinoIcons.ellipsis_circle, color: palette.primary)),
            ),
            children: [
              if (record != null && !connected) _stateSection(record, checking),
              if (_failure != null) ServerWarning(_failure!),
              if (record != null && repo != null) ...[
                if (YorinServerOtherTitles.isAvailable(installed)) _otherTitles(installed, record),
                if (installed.isNotEmpty)
                  GroupedSection(
                    header: context.l10n.serversInstalled,
                    separatorIndent: Spacing.l + 52,
                    children: [
                      for (final ext in installed) CloudStreamExtensionRow(serverId: record.serverId, repoUrl: repo.url, ext: ext),
                    ],
                  ),
                _header(repo),
                GroupedSection(
                  separatorIndent: Spacing.l + 52,
                  footer: record.isCompanion
                      ? context.l10n.browseCsRepoRunsIn
                      : record.isOnThisIPhone
                          ? context.l10n.serversRunOnIphone
                          : context.l10n.serversRunOn(record.name),
                  children: [
                    for (final ext in available) CloudStreamExtensionRow(serverId: record.serverId, repoUrl: repo.url, ext: ext),
                  ],
                ),
              ] else if (_loadedOnce && connected)
                ServerNote(context.l10n.serversRepoGone),
              if (record != null && record.isCompanion && repo != null) ServerNote(context.l10n.browseCsRepoHint),
              if (repo == null && (!_loadedOnce || checking))
                const Padding(padding: EdgeInsets.all(Spacing.xl), child: Center(child: CupertinoActivityIndicator())),
              const SizedBox(height: 80),
            ],
          ),
          if (notice != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 8 + MediaQuery.paddingOf(context).bottom,
              child: _NoticeBanner(
                notice: notice,
                onOpen: notice.addonKey != null && notice.action == CloudStreamAction.install
                    ? () {
                        final key = notice.addonKey!;
                        _hub.clearNotice();
                        // iOS `.stremioAddonBrowse(key:)`: the add-on's titles.
                        pushStremioPage(context, StremioAddonBrowseScreen(addonKey: key));
                      }
                    : null,
              ),
            ),
        ],
      ),
    );
  }

  /// "Use for other titles": a main switch for every installed extension and one for each. Hidden when the engine
  /// doesn't report the setting (not running, or an older engine).
  Widget _otherTitles(List<YorinServerExtension> installed, YorinServerRecord record) {
    final palette = context.palette;
    final switchable = YorinServerOtherTitles.switchable(installed);
    Widget toggle(String label, bool value, ValueChanged<bool> onChanged, {Widget? leading, String? identifier}) => Semantics(
          identifier: identifier,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 6),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                children: [
                  if (leading != null) ...[leading, const SizedBox(width: 12)],
                  Expanded(child: Text(label, style: IosType.body.copyWith(color: palette.onSurface))),
                  CupertinoSwitch(value: value, activeTrackColor: palette.primary, onChanged: onChanged),
                ],
              ),
            ),
          ),
        );
    return GroupedSection(
      separatorIndent: Spacing.l,
      footer: context.l10n.serversOtherTitlesFooter,
      children: [
        toggle(
          context.l10n.serversOtherTitles,
          YorinServerOtherTitles.allOn(switchable),
          (on) => _setOtherTitles(record, YorinServerOtherTitles.toChange(switchable, to: on), on),
          identifier: 'cloudstream.other-titles',
          leading: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(color: palette.primary, borderRadius: BorderRadius.circular(7)),
            child: Icon(CupertinoIcons.film, size: 17, color: palette.onPrimary),
          ),
        ),
        for (final ext in switchable)
          toggle(ext.name, ext.useForOtherTitles == true, (on) => _setOtherTitles(record, [ext], on)),
      ],
    );
  }

  Future<void> _setOtherTitles(YorinServerRecord record, List<YorinServerExtension> list, bool on) async {
    if (list.isEmpty) return;
    try {
      await _hub.setUseForOtherTitles(record, [for (final e in list) e.internalName], on: on);
      if (mounted) setState(() => _failure = null);
    } on Object catch (error) {
      if (mounted) setState(() => _failure = '$error');
      await _load();
    }
  }

  /// The available section's header: CLOUDSTREAM, "12 extensions · 3 installed".
  Widget _header(YorinServerRepo repo) {
    final count = repo.extensions.where((e) => e.isInstalled).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.l * 2, 0, Spacing.l, 6),
      child: Row(
        children: [
          const SourceBadge('CLOUDSTREAM'),
          const SizedBox(width: 6),
          Text(context.l10n.serversRepoCounts(repo.extensionCount, count), style: IosType.caption.copyWith(color: context.palette.secondaryText)),
        ],
      ),
    );
  }

  Widget _stateSection(YorinServerRecord record, bool checking) {
    final palette = context.palette;
    final text = record.isCompanion
        ? context.l10n.browseCsRepoAway
        : CloudStreamRepoLogic.stateLine(isOnThisIPhone: record.isOnThisIPhone, isConnected: false, isChecking: checking) ?? '';
    return GroupedSection(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 12),
        child: Row(
          children: [
            if (checking)
              const CupertinoActivityIndicator()
            else
              const Icon(CupertinoIcons.pause_circle_fill, color: warningColor, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: IosType.subheadline.copyWith(color: palette.onSurface))),
            if (!checking)
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 30),
                onPressed: _load,
                child: Text(context.l10n.serversTryAgain, style: IosType.subheadline.semibold.copyWith(color: palette.readableAccent(palette.background))),
              ),
          ],
        ),
      ),
    ]);
  }
}

/// "AllMovieLand installed. Find it in Browse." with Open, over the list's bottom.
class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({required this.notice, this.onOpen});
  final CloudStreamNotice notice;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final removed = notice.action == CloudStreamAction.remove;
    return Semantics(
      identifier: 'cloudstream.notice',
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: palette.card(dark: context.isDark).withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 16, offset: Offset(0, 4))],
        ),
        child: Row(
          children: [
            Icon(
              removed ? CupertinoIcons.trash_circle_fill : CupertinoIcons.checkmark_circle_fill,
              color: removed ? palette.secondaryText : const Color(0xFF34C759),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(notice.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: palette.onSurface)),
            ),
            if (onOpen != null)
              CupertinoButton(
                padding: const EdgeInsets.only(left: 4),
                minimumSize: const Size(44, 30),
                onPressed: onOpen,
                child: Text(context.l10n.serversOpen, style: IosType.subheadline.semibold.copyWith(color: palette.readableAccent(palette.background))),
              ),
          ],
        ),
      ),
    );
  }
}
