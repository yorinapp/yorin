/// Suwayomi on its own screens (iOS `SuwayomiUI.swift`): a server's page (its sources, its extensions, its web page),
/// the extensions it can install, and the rows other pages list servers with.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../design/haptics.dart';

import '../../app/routes.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/search_field.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../design/widgets/states.dart';
import '../../l10n/l10n.dart';
import '../../sources/runtime/suwayomi/suwayomi_client.dart';
import '../browse/browse_prefs.dart';
import '../browse/source_sections.dart' show languageName;
import '../sources/source_widgets.dart';
import 'server_records.dart';
import 'server_sources.dart';
import 'server_widgets.dart';
import 'suwayomi_hub.dart';
import 'yorin_server_hub.dart';
import 'yorin_server_screens.dart';
import '../../design/widgets/yorin_page_route.dart';

/// A Suwayomi record opens its Yorin server's page when a connection added it, else the Suwayomi server page.
class SuwayomiOrYorinServerScreen extends ConsumerWidget {
  const SuwayomiOrYorinServerScreen({super.key, required this.serverId});
  final int serverId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(yorinServerHubProvider);
    final connection = ref.read(yorinServerHubProvider.notifier).connectionForSuwayomi(serverId);
    if (connection != null) return YorinServerPage(serverId: connection.serverId);
    return SuwayomiServerScreen(serverId: serverId);
  }
}

/// A server row: icon, name, "Suwayomi · host · user · 12 sources" (or the missing-password line in orange).
class SuwayomiServerRow extends ConsumerWidget {
  const SuwayomiServerRow({super.key, required this.server, this.iconSize = 36, this.onTap});
  final SuwayomiServerRecord server;
  final double iconSize;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(suwayomiHubProvider);
    final ready = ref.read(suwayomiHubProvider.notifier).hasPassword(server);
    return ServerRow(
      leading: SuwayomiIcon(size: iconSize),
      title: server.name,
      subtitle: ready ? '${server.subtitle} · ${context.l10n.serversSourcesCount(server.sources.length)}' : context.l10n.serversPasswordMissing,
      problem: !ready,
      onTap: onTap ?? () => openSuwayomiServer(context, server.serverId),
      onLongPress: () => showServerRowMenu(
        context,
        ref,
        ServerRemovalTarget(kind: ServerRemovalKind.suwayomi, id: server.serverId, name: server.name),
      ),
    );
  }
}

void openSuwayomiServer(BuildContext context, int serverId) =>
    Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => SuwayomiOrYorinServerScreen(serverId: serverId)));

/// One source of a Suwayomi server: icon, name, "English · Suwayomi"; it opens the normal source page.
class SuwayomiSourceRow extends StatelessWidget {
  const SuwayomiSourceRow({super.key, required this.source, this.suffix});
  final SuwayomiSource source;

  /// Appended to the language line ("· Suwayomi").
  final String? suffix;

  @override
  Widget build(BuildContext context) => ServerRow(
        leading: SourceIconView(name: source.name, url: source.iconUrl, size: 32),
        title: source.name,
        subtitle: [languageName(source.lang), ?suffix].join(' · '),
        minHeight: 52,
        onTap: () => context.push(Routes.source(source.id)),
      );
}

/// A Suwayomi server's page: its sources (each opens the normal source page), its extensions and its web UI.
class SuwayomiServerScreen extends ConsumerStatefulWidget {
  const SuwayomiServerScreen({super.key, required this.serverId});
  final int serverId;

  @override
  ConsumerState<SuwayomiServerScreen> createState() => _SuwayomiServerScreenState();
}

class _SuwayomiServerScreenState extends ConsumerState<SuwayomiServerScreen> {
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    try {
      await ref.read(suwayomiHubProvider.notifier).refreshSources(widget.serverId);
      if (mounted) setState(() => _error = null);
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(suwayomiHubProvider);
    final server = ref.read(suwayomiHubProvider.notifier).server(widget.serverId);
    final sources = ref.watch(suwayomiSourcesOfProvider(widget.serverId));
    final palette = context.palette;
    return ServerPage.list(
      title: server?.name ?? 'Suwayomi',
      onRefresh: _refresh,
      children: [
        if (_error != null) ServerWarning(_error!),
        GroupedSection(
          children: [
            ServerRow(
              // SF `puzzlepiece.extension` (native SuwayomiServerView).
              leading: SfSymbol('puzzlepiece.extension', size: 22, color: palette.primary, fallback: CupertinoIcons.square_stack_3d_up),
              title: context.l10n.serversExtensions,
              minHeight: 48,
              onTap: () => Navigator.of(context).push(
                YorinPageRoute<void>(builder: (_) => SuwayomiExtensionsScreen(serverId: widget.serverId)),
              ),
            ),
            if (server != null)
              ServerRow(
                // SF `safari` (native SuwayomiServerView).
                leading: SfSymbol('safari', size: 22, color: palette.primary, fallback: CupertinoIcons.compass),
                title: context.l10n.serversOpenWebPage,
                minHeight: 48,
                onTap: () => launchUrl(Uri.parse(server.url), mode: LaunchMode.externalApplication),
              ),
          ],
        ),
        GroupedSection(
          header: context.l10n.serversSources,
          separatorIndent: Spacing.l + 32 + Spacing.m,
          children: [
            if (server != null && server.sources.isEmpty)
              Padding(
                padding: const EdgeInsets.all(Spacing.l),
                child: Text(
                  context.l10n.serversNoSources,
                  style: IosType.subheadline.copyWith(color: palette.secondaryText),
                ),
              ),
            for (final source in sources) SuwayomiSourceRow(source: source),
          ],
        ),
        ServerNote(context.l10n.serversSuwayomiTitlesNote),
        if (server != null)
          ServerRemoveRow(
            target: ServerRemovalTarget(kind: ServerRemovalKind.suwayomi, id: widget.serverId, name: server.name),
            onRemoved: () => Navigator.of(context).maybePop(),
          ),
      ],
    );
  }
}

/// The server's extensions: install, update and uninstall run on the server; the source list follows.
class SuwayomiExtensionsScreen extends ConsumerStatefulWidget {
  const SuwayomiExtensionsScreen({super.key, required this.serverId});
  final int serverId;

  @override
  ConsumerState<SuwayomiExtensionsScreen> createState() => _SuwayomiExtensionsScreenState();
}

class _SuwayomiExtensionsScreenState extends ConsumerState<SuwayomiExtensionsScreen> {
  final _query = TextEditingController();
  var _extensions = <SuwayomiExtension>[];
  var _loading = false;
  final _working = <String>{};
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(refresh: false));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  SuwayomiClient? get _client {
    final hub = ref.read(suwayomiHubProvider.notifier);
    final server = hub.server(widget.serverId);
    return server == null ? null : hub.client(server);
  }

  Future<void> _load({required bool refresh}) async {
    final client = _client;
    if (client == null) return;
    setState(() => _loading = true);
    try {
      final list = await client.extensions(refresh: refresh);
      if (mounted) {
        setState(() {
          _extensions = list;
          _error = null;
        });
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(SuwayomiExtension ext, SuwayomiExtensionAction action) async {
    final client = _client;
    if (client == null) return;
    setState(() => _working.add(ext.pkgName));
    try {
      await client.setExtension(ext.pkgName, action);
      await ref.read(suwayomiHubProvider.notifier).refreshSources(widget.serverId);
      final list = await client.extensions();
      Haptics.play(HapticEvent.success);
      if (mounted) {
        setState(() {
          _extensions = list;
          _error = null;
        });
      }
    } on Object catch (e) {
      Haptics.play(HapticEvent.failure);
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _working.remove(ext.pkgName));
    }
  }

  List<SuwayomiExtension> get _filtered {
    final term = _query.text.trim().toLowerCase();
    final languages = ref.watch(filterLanguagesProvider);
    return [
      for (final ext in _extensions)
        if (term.isEmpty ? (ext.isInstalled || showsLanguage(languages, ext.lang)) : ext.name.toLowerCase().contains(term)) ext,
    ];
  }

  /// "English · 1.4.2 · 18+ · Obsolete".
  String _caption(SuwayomiExtension ext) => [
        languageName(ext.lang),
        ext.versionName,
        if (ext.isNsfw) '18+',
        if (ext.isObsolete) currentL10n().serversObsolete,
      ].where((s) => s.isNotEmpty).join(' · ');

  Widget _row(SuwayomiExtension ext) {
    return ServerRow(
      leading: SourceIconView(name: ext.name, url: ext.iconUrl, size: 32),
      title: ext.name,
      subtitle: _caption(ext),
      problem: ext.isObsolete,
      chevron: false,
      minHeight: 52,
      trailing: _working.contains(ext.pkgName)
          ? const CupertinoActivityIndicator()
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (ext.isInstalled && ext.hasUpdate) ...[
                  ServerPill(label: context.l10n.serversUpdate, prominent: true, onPressed: () => _run(ext, SuwayomiExtensionAction.update)),
                  const SizedBox(width: Spacing.s),
                ],
                if (ext.isInstalled)
                  ServerPill(label: context.l10n.commonRemove, destructive: true, onPressed: () => _run(ext, SuwayomiExtensionAction.uninstall))
                else
                  ServerPill(label: context.l10n.serversInstall, onPressed: () => _run(ext, SuwayomiExtensionAction.install)),
              ],
            ),
    );
  }

  Widget _section(String title, List<SuwayomiExtension> items) => items.isEmpty
      ? const SizedBox.shrink()
      : GroupedSection(header: title, separatorIndent: Spacing.l + 32 + Spacing.m, children: [for (final e in items) _row(e)]);

  @override
  Widget build(BuildContext context) {
    final items = _filtered;
    return ServerPage.list(
      title: context.l10n.serversExtensions,
      onRefresh: () => _load(refresh: true),
      children: [
        SearchFieldRow(controller: _query, placeholder: context.l10n.serversSearchExtensions, onChanged: (_) => setState(() {})),
        const SizedBox(height: Spacing.m),
        if (_error != null) ServerWarning(_error!),
        _section(context.l10n.serversUpdates, [for (final e in items) if (e.isInstalled && e.hasUpdate) e]),
        _section(context.l10n.serversInstalled, [for (final e in items) if (e.isInstalled && !e.hasUpdate) e]),
        _section(context.l10n.serversAvailable, [for (final e in items) if (!e.isInstalled) e]),
        if (_loading && _extensions.isEmpty) const LoadingView(),
        if (!_loading && _extensions.isEmpty && _error == null)
          ServerNote(context.l10n.serversNoExtensions),
      ],
    );
  }
}
