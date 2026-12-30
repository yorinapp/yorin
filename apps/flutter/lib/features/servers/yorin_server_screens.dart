/// Yorin Server on screen (iOS `YorinServerConnectView.swift`, `YorinServerPage.swift`): connect (found on the network,
/// scan the QR code, or type the address and access key), a connected server's page (state, the Mihon and CloudStream
/// engines, the repositories on it, Remove) and its extensions and add-ons.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/large_title_page.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/states.dart';
import '../../l10n/l10n.dart';
import '../../sources/runtime/yorin_server/yorin_server_client.dart';
import 'server_records.dart';
import 'server_sources.dart';
import 'server_widgets.dart';
import 'suwayomi_hub.dart';
import 'suwayomi_screens.dart';
import 'yorin_server_hub.dart';
import 'yorin_server_text.dart';
import 'cloudstream_repo_page.dart';
import '../stremio/data/stremio_hub.dart' show stremioHubProvider;
import '../stremio/ui/addons_ui.dart' show StremioAddonLogo, StremioAddonPage;
import '../stremio/ui/stremio_nav.dart' show pushStremioPage;
import '../details/title_action_bar.dart' show MinScaleText;
import '../sources/source_widgets.dart' show SourcesCard, SourcesDivider, SourcesSectionLabel, serverRackIcon;
import '../../design/widgets/yorin_alert.dart';
import '../../design/widgets/yorin_page_route.dart';

void openYorinServer(BuildContext context, int serverId) =>
    Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => YorinServerPage(serverId: serverId)));

Future<void> openYorinServerConnect(BuildContext context) =>
    Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => const YorinServerConnectScreen()));

class _FoundDetail {
  const _FoundDetail({required this.url, required this.line});
  final String url;
  final String line;
}

/// Sources › Connect a Yorin server: found on the network, scan the QR code, or type the address and access key.
class YorinServerConnectScreen extends ConsumerStatefulWidget {
  const YorinServerConnectScreen({super.key, this.initialLink = ''});

  /// A pasted or opened `yorin://server?url=…&token=…` link; connects straight away.
  final String initialLink;

  @override
  ConsumerState<YorinServerConnectScreen> createState() => _YorinServerConnectScreenState();
}

class _YorinServerConnectScreenState extends ConsumerState<YorinServerConnectScreen> {
  late final _address = TextEditingController(text: widget.initialLink);
  final _key = TextEditingController();
  final _keyFocus = FocusNode();
  StreamSubscription<List<FoundYorinServer>>? _search;
  var _found = <FoundYorinServer>[];
  var _searching = false;
  final _details = <String, _FoundDetail>{};
  var _working = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _searching = true;
    _search = ref.read(yorinDiscoveryProvider).search().listen(
      (list) {
        if (!mounted) return;
        setState(() => _found = [...list]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())));
        _resolveFound();
      },
      onDone: () {
        if (mounted) setState(() => _searching = false);
      },
      onError: (Object _) {
        if (mounted) setState(() => _searching = false);
      },
    );
    if (widget.initialLink.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _connect());
  }

  @override
  void dispose() {
    _search?.cancel();
    _address.dispose();
    _key.dispose();
    _keyFocus.dispose();
    super.dispose();
  }

  /// Finds each server's address and asks it what it runs: "192.168.1.20 · Mihon, CloudStream".
  Future<void> _resolveFound() async {
    final discovery = ref.read(yorinDiscoveryProvider);
    final hub = ref.read(yorinServerHubProvider.notifier);
    for (final item in [..._found]) {
      if (_details.containsKey(item.id)) continue;
      _details[item.id] = _FoundDetail(url: '', line: context.l10n.serversLooking);
      final url = await discovery.address(item);
      if (!mounted) return;
      if (url == null) {
        setState(() => _details[item.id] = _FoundDetail(url: '', line: context.l10n.serversCouldntFindAddress));
        continue;
      }
      final host = Uri.tryParse(url)?.host ?? url;
      final labels = (await hub.info(url))?.engineLabels ?? const <String>[];
      if (!mounted) return;
      setState(() => _details[item.id] = _FoundDetail(url: url, line: [host, if (labels.isNotEmpty) labels.join(', ')].join(' · ')));
    }
  }

  void _use(FoundYorinServer item) {
    setState(() => _message = null);
    final url = _details[item.id]?.url;
    if (url != null && url.isNotEmpty) {
      setState(() => _address.text = url);
      _keyFocus.requestFocus();
    } else {
      setState(() => _message = context.l10n.serversCouldntFindNamed(item.name));
    }
  }

  Future<void> _scan() async {
    final scanner = ref.read(qrScannerProvider);
    final text = scanner == null ? null : await scanner.scan();
    if (!mounted) return;
    if (scanner == null) {
      await showCupertinoDialog<void>(
        context: context,
        builder: (dialog) => YorinAlertDialog(
          title: Text(context.l10n.serversCameraUnavailable),
          content: Text(context.l10n.serversPasteIntoAddress),
          actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(context.l10n.commonOk))],
        ),
      );
      return;
    }
    if (text == null || text.isEmpty) return;
    setState(() => _address.text = text);
    await _connect();
  }

  Future<void> _connect() async {
    if (_working) return;
    setState(() => _message = null);
    final result = YorinServerHub.pairing(address: _address.text, key: _key.text);
    final error = result.error;
    final pairing = result.pairing;
    if (error != null || pairing == null) {
      setState(() => _message = error?.message);
      if (error == const YorinServerConnectError.state(ServerState.needsToken)) _keyFocus.requestFocus();
      return;
    }
    setState(() => _working = true);
    try {
      final record = await ref
          .read(yorinServerHubProvider.notifier)
          .connect(baseUrl: pairing.baseUrl, token: pairing.token, remoteId: pairing.remoteId);
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        YorinPageRoute<void>(builder: (_) => YorinServerPage(serverId: record.serverId)),
      );
    } on Object catch (e) {
      HapticFeedback.heavyImpact();
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Widget _iconRow(IconData icon, String title, String subtitle, VoidCallback onTap) {
    final palette = context.palette;
    final accent = palette.readableAccent(palette.background);
    return PressableRow(
      minHeight: 60,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 19, color: accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: IosType.body.semibold.copyWith(color: palette.onSurface)),
                Text(subtitle, style: IosType.caption.copyWith(color: palette.secondaryText)),
              ],
            ),
          ),
          Icon(CupertinoIcons.chevron_right, size: 14, color: palette.onSurface.withValues(alpha: 0.3)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final secondary = palette.secondaryText;
    Widget card(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SourcesCard(child: child));
    // iOS: a large title; SourcesSectionLabel caps over `.sourcesCard()` groups.
    return LargeTitlePage(
      title: context.l10n.serversConnectYorin,
      slivers: [
        SliverList(
          delegate: SliverChildListDelegate([
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Text(
                context.l10n.serversYorinIntro,
                style: IosType.subheadline.copyWith(color: secondary),
              ),
            ),
            SourcesSectionLabel(
              context.l10n.serversFoundOnNetwork,
              trailing: _searching
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      const CupertinoActivityIndicator(radius: 7),
                      const SizedBox(width: 6),
                      Text(context.l10n.serversSearching, style: IosType.caption.copyWith(color: secondary)),
                    ])
                  : null,
            ),
            // iOS: the card only when something was found.
            if (_found.isNotEmpty)
              card(Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < _found.length; i++) ...[
                    if (i > 0) const SourcesDivider(),
                    _iconRow(serverRackIcon, _found[i].name, _details[_found[i].id]?.line ?? context.l10n.serversLooking, () => _use(_found[i])),
                  ],
                ],
              )),
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: card(_iconRow(CupertinoIcons.qrcode_viewfinder, context.l10n.serversScanQr, context.l10n.serversScanQrSubtitle, _scan)),
            ),
            SourcesSectionLabel(context.l10n.serversOrEnterAddress),
            card(Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.l10n.serversAddress, style: IosType.footnote.copyWith(color: secondary)),
                  const SizedBox(height: 6),
                  ServerField(
                    controller: _address,
                    placeholder: 'http://192.168.1.20:4610',
                    url: true,
                    textInputAction: TextInputAction.next,
                    onSubmitted: (_) => _keyFocus.requestFocus(),
                  ),
                  const SizedBox(height: 14),
                  Text(context.l10n.serversAccessKey, style: IosType.footnote.copyWith(color: secondary)),
                  const SizedBox(height: 6),
                  ServerField(
                    controller: _key,
                    placeholder: context.l10n.serversAccessKeyPlaceholder,
                    obscure: true,
                    focusNode: _keyFocus,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) => _connect(),
                  ),
                ],
              ),
            )),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: ServerButton(label: context.l10n.serversConnect, busy: _working, height: 50, onPressed: _connect),
            ),
            if (_message != null) Padding(padding: const EdgeInsets.only(top: 12), child: ServerWarning(_message!)),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 14, 22, 30),
              child: Text(
                context.l10n.serversTurnOnHelp,
                style: IosType.footnote.copyWith(color: secondary),
              ),
            ),
          ]),
        ),
      ],
    );
  }
}

/// A connected Yorin server's page: its state, the Mihon and CloudStream engines, the repositories on it, Remove.
class YorinServerPage extends ConsumerStatefulWidget {
  const YorinServerPage({super.key, required this.serverId});
  final int serverId;

  @override
  ConsumerState<YorinServerPage> createState() => _YorinServerPageState();
}

class _YorinServerPageState extends ConsumerState<YorinServerPage> {
  var _repos = <YorinServerRepo>[];
  var _mihonRepos = <MihonRepoInfo>[];
  int? _mihonInstalled;
  var _mihonUpdates = 0;
  var _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  YorinServerHub get _hub => ref.read(yorinServerHubProvider.notifier);

  Future<void> _refresh() async {
    if (_checking) return;
    setState(() => _checking = true);
    await _hub.refresh(widget.serverId);
    if (mounted) setState(() => _checking = false);
    final now = _hub.server(widget.serverId);
    if (now == null || now.parsedState != ServerState.connected || !mounted) return;
    try {
      final repos = await _hub.repos(now);
      if (mounted) setState(() => _repos = repos);
    } on Object {
      // keep the last list
    }
    await _loadMihonRepos(now);
    final id = now.suwayomiServerId;
    final suwayomi = ref.read(suwayomiHubProvider.notifier);
    final managed = id == null ? null : suwayomi.server(id);
    if (managed != null) {
      try {
        final list = await suwayomi.client(managed).extensions();
        if (mounted) {
          setState(() {
            _mihonInstalled = list.where((e) => e.isInstalled).length;
            _mihonUpdates = list.where((e) => e.isInstalled && e.hasUpdate).length;
          });
        }
      } on Object {
        // counts stay unknown
      }
    }
  }

  Future<void> _loadMihonRepos(YorinServerRecord record) async {
    final links = await _hub.mihonRepos(record);
    final infos = await Future.wait([for (final link in links) _hub.describeMihonRepo(link)]);
    if (mounted) setState(() => _mihonRepos = infos);
  }

  Future<void> _addRepo() async {
    final record = _hub.server(widget.serverId);
    if (record == null) return;
    final link = TextEditingController();
    final text = await showCupertinoDialog<String>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(context.l10n.serversAddARepository),
        content: Column(
          children: [
            Text(context.l10n.serversPasteRepoLink),
            const SizedBox(height: 10),
            CupertinoTextField(controller: link, placeholder: context.l10n.serversRepositoryLink, autofocus: true, autocorrect: false, keyboardType: TextInputType.url),
          ],
        ),
        // SwiftUI puts the `.cancel` button first (left, bold) in a two-button alert.
        actions: [
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(dialog), child: Text(context.l10n.commonCancel)),
          CupertinoDialogAction(onPressed: () => Navigator.pop(dialog, link.text), child: Text(context.l10n.accountAdd)),
        ],
      ),
    );
    link.dispose();
    if (text == null || text.trim().isEmpty) return;
    final found = await _hub.classifyRepository(text);
    if (found == null) {
      await _alert(currentL10n().serversNotRepoLink);
      return;
    }
    try {
      await _hub.add(RepoOffer(serverId: widget.serverId, serverName: record.name, kind: found.kind, url: found.url));
      final repos = await _hub.repos(record).catchError((Object _) => _repos);
      if (mounted) setState(() => _repos = repos);
      await _loadMihonRepos(record);
    } on Object catch (e) {
      await _alert('$e');
    }
  }

  Future<void> _alert(String message) async {
    if (!mounted) return;
    await showCupertinoDialog<void>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(context.l10n.serversRepository),
        content: Text(message),
        actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(context.l10n.commonOk))],
      ),
    );
  }

  void _push(Widget page) => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    ref.watch(yorinServerHubProvider);
    final server = _hub.server(widget.serverId);
    final palette = context.palette;
    final accent = palette.readableAccent(palette.background);
    if (server == null) return ServerPage(title: context.l10n.serversYorinServer, slivers: const []);
    final state = server.parsedState;
    final suwayomiCount = server.suwayomiServerId == null ? 0 : ref.watch(suwayomiSourcesOfProvider(server.suwayomiServerId!)).length;
    final addonCount = server.addons.length;
    final installed = _repos.expand((r) => r.extensions).where((e) => e.isInstalled).length;
    // iOS: no title in the inline bar; the name is the header's large title.
    return ServerPage.list(
      title: '',
      onRefresh: _refresh,
      children: [
        // Header: SF `server.rack` 26 pt semibold on a 60-point accent tile, the name `.largeTitle.bold` scaled down
        // to 0.7 rather than cut.
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Row(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: ShapeDecoration(
                  color: accent.withValues(alpha: 0.16),
                  shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: Icon(serverRackIcon, size: 28, color: accent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MinScaleText(server.name, style: IosType.largeTitle.bold.copyWith(color: palette.onSurface), minScale: 0.7),
                    const SizedBox(height: 2),
                    Text(context.l10n.serversYorinServerAt(server.location), style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                  ],
                ),
              ),
            ],
          ),
        ),
        // Status
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Semantics(
            identifier: 'yorinServer.status',
            child: SourcesCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, color: state == ServerState.connected ? const Color(0xFF34C759) : warningColor)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: state == ServerState.connected
                            ? Text.rich(TextSpan(children: [
                                TextSpan(text: context.l10n.serversConnected, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                                TextSpan(text: context.l10n.serversUpToDateVersion(server.version ?? '?'), style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                              ]))
                            : Text(context.l10n.serversPaused, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                      ),
                      if (_checking)
                        const CupertinoActivityIndicator(radius: 8)
                      else if (state != ServerState.connected)
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(44, 24),
                          onPressed: _refresh,
                          child: Text(context.l10n.serversRetry, style: IosType.subheadline.semibold.copyWith(color: accent)),
                        ),
                    ],
                  ),
                  if (state != ServerState.connected) ...[
                    const SizedBox(height: 6),
                    Text(YorinServerText.state(state), style: IosType.footnote.copyWith(color: palette.secondaryText)),
                    const SizedBox(height: 6),
                    Text(context.l10n.serversStayInYorin, style: IosType.footnote.copyWith(color: palette.secondaryText)),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (server.engineText[YorinServerRules.suwayomi] != null || server.suwayomiServerId != null)
          ..._section(context.l10n.serversMihonSection, [
            if (server.suwayomiServerId case final id?) ...[
              ServerRow(
                title: context.l10n.serversSources,
                subtitle: context.l10n.serversSourcesInManga(suwayomiCount),
                onTap: () => _push(YorinServerSourcesScreen(suwayomiId: id)),
              ),
              ServerRow(
                title: context.l10n.serversExtensions,
                subtitle: _mihonInstalled == null ? context.l10n.serversManageOnServer : context.l10n.serversInstalledCount(_mihonInstalled!),
                badge: _mihonUpdates > 0 ? context.l10n.serversUpdatesCount(_mihonUpdates) : null,
                onTap: () => _push(SuwayomiExtensionsScreen(serverId: id)),
              ),
            ] else
              ServerRow(
                title: 'Suwayomi',
                subtitle: server.engineText[YorinServerRules.suwayomi] ??
                    (server.engines.contains(YorinServerRules.suwayomi) ? context.l10n.serversEngineRunning : context.l10n.serversNotRunning),
                chevron: false,
              ),
          ]),
        if (server.engineText[YorinServerRules.cloudstream] != null || server.addons.isNotEmpty)
          ..._section(context.l10n.serversCloudStreamSection, [
            ServerRow(
              title: context.l10n.serversAddons,
              subtitle: context.l10n.serversAddonsIn(addonCount),
              onTap: () => _push(YorinServerAddonsScreen(serverId: widget.serverId)),
            ),
            ServerRow(
              title: context.l10n.serversExtensions,
              subtitle: context.l10n.serversInstalledCount(_repos.isEmpty ? addonCount : installed),
              onTap: () => _push(YorinServerExtensionsScreen(serverId: widget.serverId)),
            ),
          ]),
        if (server.engines.isNotEmpty || server.addons.isNotEmpty) ...[
          ..._section(context.l10n.serversReposSection, [
            for (final repo in _mihonRepos)
              _repoRow(repo.name, 'MIHON', const Color(0xFF5856D6), repo.count, () {
                final id = server.suwayomiServerId;
                if (id != null) _push(SuwayomiExtensionsScreen(serverId: id));
              }),
            for (final repo in _repos)
              _repoRow(repo.name, 'CLOUDSTREAM', warningColor, repo.extensionCount, () => _push(CloudStreamRepoPage(serverId: widget.serverId, url: repo.url))),
            ServerRow(
              leading: Icon(CupertinoIcons.add, size: 18, color: accent),
              title: context.l10n.serversAddRepository,
              chevron: false,
              minHeight: 48,
              onTap: state == ServerState.connected ? _addRepo : null,
            ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 0),
            child: Text(
              context.l10n.serversPasteAnywhere,
              style: IosType.footnote.copyWith(color: palette.secondaryText),
            ),
          ),
        ],
        ServerRemoveRow(
          target: ServerRemovalTarget(kind: ServerRemovalKind.yorinServer, id: widget.serverId, name: server.name),
          // iOS `removeRow`: a shorter line than the confirmation's message.
          note: context.l10n.serversTitlesStay,
          onRemoved: () => Navigator.of(context).maybePop(),
        ),
      ],
    );
  }

  /// iOS `SourcesSectionLabel` over a `.sourcesCard()`, 16 points in, rows split by a hairline 14 points in.
  List<Widget> _section(String label, List<Widget> rows) => [
        SourcesSectionLabel(label),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SourcesCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) const SourcesDivider(indent: 14),
                  rows[i],
                ],
              ],
            ),
          ),
        ),
      ];

  Widget _repoRow(String name, String badge, Color tint, int? count, VoidCallback onTap) {
    final palette = context.palette;
    return PressableRow(
      minHeight: 56,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: IosType.body.semibold.copyWith(color: palette.onSurface)),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: tint.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(6)),
                      child: Text(badge, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: tint)),
                    ),
                    if (count != null) ...[
                      const SizedBox(width: 6),
                      Text(context.l10n.serversExtensionsCount(count), style: IosType.caption.copyWith(color: palette.secondaryText)),
                    ],
                  ],
                ),
              ],
            ),
          ),
          Icon(CupertinoIcons.chevron_right, size: 14, color: palette.onSurface.withValues(alpha: 0.3)),
        ],
      ),
    );
  }
}

/// The Mihon sources a Yorin server runs; each opens like any source.
class YorinServerSourcesScreen extends ConsumerWidget {
  const YorinServerSourcesScreen({super.key, required this.suwayomiId});
  final int suwayomiId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(suwayomiSourcesOfProvider(suwayomiId));
    return ServerPage.list(
      title: context.l10n.serversSources,
      children: [
        GroupedSection(
          separatorIndent: Spacing.l + 32 + Spacing.m,
          children: [for (final source in sources) SuwayomiSourceRow(source: source)],
        ),
        ServerNote(context.l10n.serversSuwayomiTitlesNote),
      ],
    );
  }
}

/// The CloudStream extensions the server's repositories offer: install, update and remove run on the server.
class YorinServerExtensionsScreen extends ConsumerStatefulWidget {
  const YorinServerExtensionsScreen({super.key, required this.serverId});
  final int serverId;

  @override
  ConsumerState<YorinServerExtensionsScreen> createState() => _YorinServerExtensionsScreenState();
}

class _YorinServerExtensionsScreenState extends ConsumerState<YorinServerExtensionsScreen> {
  var _repos = <YorinServerRepo>[];
  var _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  YorinServerHub get _hub => ref.read(yorinServerHubProvider.notifier);

  Future<void> _load() async {
    final record = _hub.server(widget.serverId);
    if (record == null) return;
    try {
      final repos = await _hub.repos(record);
      if (mounted) {
        setState(() {
          _repos = repos;
          _error = null;
        });
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(yorinServerHubProvider);
    // The hub's list follows installs and removals as they finish.
    final repos = _hub.repoCache[widget.serverId] ?? _repos;
    return ServerPage.list(
        title: context.l10n.serversCloudStreamExtensionsTitle,
        onRefresh: _load,
        children: [
          if (_error != null) ServerWarning(_error!),
          for (final repo in repos)
            GroupedSection(
              header: repo.name,
              separatorIndent: Spacing.l + 52,
              children: [for (final ext in repo.extensions) CloudStreamExtensionRow(serverId: widget.serverId, repoUrl: repo.url, ext: ext)],
            ),
          if (_loading && repos.isEmpty) const LoadingView(),
          if (!_loading && repos.isEmpty && _error == null) ServerNote(context.l10n.serversNoRepos),
        ],
      );
  }
}

/// The add-ons a Yorin server added, read-only: they come from the server, so removing the server removes them.
/// Native `YorinServerAddonsView`: the installed add-ons whose keys the server owns, in the add-on list's order, each
/// with its logo, name and what it serves ("Paused" in orange while the server is paused), opening the add-on page.
class YorinServerAddonsScreen extends ConsumerWidget {
  const YorinServerAddonsScreen({super.key, required this.serverId});
  final int serverId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(yorinServerHubProvider);
    final server = ref.read(yorinServerHubProvider.notifier).server(serverId);
    final keys = {...?server?.addons.values};
    final addons = [for (final a in ref.watch(stremioHubProvider).addons) if (keys.contains(a.key)) a];
    final paused = server?.isPaused == true;
    final palette = context.palette;
    return ServerPage.list(
      title: context.l10n.serversAddons,
      children: [
        GroupedSection(children: [
          for (final addon in addons)
            ServerRow(
              leading: StremioAddonLogo(url: ref.read(yorinServerHubProvider.notifier).iconUrlForAddon(addon.key) ?? addon.manifest.logo),
              title: addon.name,
              subtitle: paused ? context.l10n.serversPaused : addon.servesLine,
              problem: paused,
              minHeight: 52,
              onTap: () => pushStremioPage(context, StremioAddonPage(addonKey: addon.key)),
            ),
          if (addons.isEmpty)
            Padding(
              padding: const EdgeInsets.all(Spacing.l),
              child: Text(
                context.l10n.serversNoAddons,
                style: IosType.subheadline.copyWith(color: palette.secondaryText),
              ),
            ),
        ]),
        ServerNote(context.l10n.serversAddonsNote(server?.name ?? context.l10n.serversTheServer)),
      ],
    );
  }
}

