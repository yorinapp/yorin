/// Where the saved servers are listed and added: the rows of Settings › Sources' SERVERS groups (through
/// `sourcesServerItemsProvider`) and the sections of the "Your servers & folders" page.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../sources/sources_catalog.dart' show SourcesTab;
import '../../sources/runtime/suwayomi/suwayomi_rules.dart' show SuwayomiRules;
import '../sources/source_health.dart' show HealthTone, SourceHealthLine, sourceHealthProvider, sourcesHealthLine;
import '../sources/source_widgets.dart' show AccentButtonRow;
import '../sources/sources_settings_screen.dart' show SourcesServerItem;
import '../../l10n/l10n.dart';
import 'add_server_sheet.dart';
import 'jellyfin_hub.dart';
import 'jellyfin_screens.dart';
import 'library_servers.dart';
import 'server_widgets.dart';
import 'share_hub.dart';
import 'share_screens.dart';
import 'suwayomi_hub.dart';
import 'suwayomi_screens.dart';
import 'yorin_server_hub.dart';
import 'yorin_server_screens.dart';
import '../../design/widgets/yorin_page_route.dart';

/// Extensions & Add-ons › Servers: a tinted Add server row, then the Jellyfin and Emby servers (long-press to remove).
class JellyfinServersSection extends ConsumerWidget {
  const JellyfinServersSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servers = ref.watch(jellyfinHubProvider);
    final hub = ref.read(jellyfinHubProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GroupedSection(
          children: [AccentButtonRow(icon: CupertinoIcons.add, label: context.l10n.serversAddServer, onTap: () => showAddServerSheet(context))],
        ),
        GroupedSection(
          header: context.l10n.serversYourServers,
          separatorIndent: Spacing.l + 36 + Spacing.m,
          children: [
            if (servers.records.isEmpty) _EmptyLine(context.l10n.serversJellyfinEmpty),
            for (final server in servers.records)
              ServerRow(
                leading: LibraryServerIcon(kind: LibraryServerKind.ofJellyfin(server.kind)),
                title: server.name,
                subtitle: hub.isSignedIn(server) ? server.subtitle : context.l10n.serversSignedOutAddAgain,
                problem: !hub.isSignedIn(server),
                onTap: () => openJellyfinServer(context, server.sourceId),
                onLongPress: () => showServerRowMenu(
                  context,
                  ref,
                  ServerRemovalTarget(kind: ServerRemovalKind.jellyfin, id: server.sourceId, name: server.name),
                ),
              ),
          ],
        ),
        ServerNote(context.l10n.serversJellyfinNote),
      ],
    );
  }
}

/// The shared folders under the servers (long-press to remove).
class SharesSection extends ConsumerWidget {
  const SharesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shares = ref.watch(shareHubProvider).records;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GroupedSection(
          header: context.l10n.serversSharedFolders,
          separatorIndent: Spacing.l + 36 + Spacing.m,
          children: [
            if (shares.isEmpty) _EmptyLine(context.l10n.serversSharesEmpty),
            for (final share in shares) ShareRow(share: share),
          ],
        ),
        ServerNote(context.l10n.serversSharesNote),
      ],
    );
  }
}

/// Sources › Your servers & folders: the Suwayomi servers (long-press to remove, with a confirmation).
class SuwayomiServersSection extends ConsumerWidget {
  const SuwayomiServersSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servers = ref.watch(suwayomiHubProvider).records;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (servers.isEmpty) const SuwayomiExplainer(),
        GroupedSection(
          header: context.l10n.serversSuwayomiHeader,
          separatorIndent: Spacing.l + 36 + Spacing.m,
          children: [
            for (final server in servers.where((s) => s.managedBy == null)) SuwayomiServerRow(server: server),
            AccentButtonRow(
              icon: CupertinoIcons.add,
              label: context.l10n.serversConnectSuwayomi,
              onTap: () => showAddServerSheet(context, prefill: const AddServerPrefill(kind: AddServerKind.suwayomi)),
            ),
          ],
        ),
        ServerNote(context.l10n.serversSuwayomiNote),
      ],
    );
  }
}

/// The connected Yorin servers, with Connect a Yorin server.
class YorinServersSection extends ConsumerWidget {
  const YorinServersSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servers = ref.watch(yorinServerHubProvider).records;
    return GroupedSection(
      header: servers.isEmpty ? null : context.l10n.serversYorinServers,
      separatorIndent: Spacing.l + 36 + Spacing.m,
      children: [
        for (final server in servers)
          ServerRow(
            leading: ServerIconTile(icon: CupertinoIcons.tray_full, color: context.palette.primary, size: 36),
            title: server.name,
            subtitle: [
              server.location,
              if (server.isPaused) context.l10n.serversPaused else if (server.engines.isNotEmpty) server.engines.map(_engineLabel).join(', '),
            ].join(' · '),
            problem: server.isPaused,
            onTap: () => openYorinServer(context, server.serverId),
            onLongPress: () => showServerRowMenu(
              context,
              ref,
              ServerRemovalTarget(kind: ServerRemovalKind.yorinServer, id: server.serverId, name: server.name),
            ),
          ),
        AccentButtonRow(
          icon: CupertinoIcons.rectangle_stack,
          label: context.l10n.serversConnectYorin,
          onTap: () => openYorinServerConnect(context),
        ),
      ],
    );
  }

  static String _engineLabel(String id) => switch (id) {
        'cloudstream' => 'CloudStream',
        'suwayomi' || 'mihon' => 'Mihon',
        _ => id,
      };
}

class _EmptyLine extends StatelessWidget {
  const _EmptyLine(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(Spacing.l),
        child: Text(text, style: IosType.subheadline.copyWith(color: context.palette.secondaryText)),
      );
}

/// The saved servers as Settings › Sources lists them in each type's card under SERVERS (iOS
/// `SourcesPageModel.serverItems`): Jellyfin and Emby servers and shared folders in Anime and Movies & TV, Suwayomi
/// servers (also those a Yorin server runs) in Manga.
List<SourcesServerItem> sourcesServerItems(Ref ref) {
  final jellyfin = ref.watch(jellyfinHubProvider).records;
  final shares = ref.watch(shareHubProvider).records;
  final suwayomi = ref.watch(suwayomiHubProvider).records;
  final yorin = ref.watch(yorinServerHubProvider).records;
  final health = ref.watch(sourceHealthProvider);
  const media = {SourcesTab.anime, SourcesTab.moviesTV};
  void Function(BuildContext, WidgetRef) remover(ServerRemovalKind kind, int id, String name) =>
      (context, ref) => showServerRowMenu(context, ref, ServerRemovalTarget(kind: kind, id: id, name: name));
  return [
    for (final server in jellyfin)
      SourcesServerItem(
        id: 'jellyfin:${server.sourceId}',
        tabs: media,
        name: server.name,
        tag: 'JELLYFIN',
        detail: server.subtitle,
        // iOS `health(ids: [server.sourceID], facts: .init(signedOut:))`.
        health: sourcesHealthLine(health, [server.sourceId], signedOut: !ref.read(jellyfinHubProvider.notifier).isSignedIn(server)),
        open: (context) => openJellyfinServer(context, server.sourceId),
        remove: remover(ServerRemovalKind.jellyfin, server.sourceId, server.name),
      ),
    for (final share in shares)
      SourcesServerItem(
        id: 'share:${share.sourceId}',
        tabs: media,
        name: share.name,
        tag: 'FOLDER',
        detail: share.subtitle,
        open: (context) => openShare(context, share.sourceId),
        remove: remover(ServerRemovalKind.share, share.sourceId, share.name),
      ),
    for (final server in suwayomi)
      () {
        final owner = yorin.where((y) => y.serverId == server.managedBy).firstOrNull;
        final paused = owner?.isPaused == true;
        final count = server.sources.length;
        return SourcesServerItem(
          id: 'suwayomi:${server.serverId}',
          tabs: const {SourcesTab.manga},
          name: server.name,
          tag: 'SUWAYOMI',
          // iOS `serverDetail`: the last part of "Manga · Suwayomi · 240 sources".
          detail: currentL10n().serversSourcesCount(count),
          // iOS: "Paused" while its Yorin server is paused, else the health of its sources.
          health: paused
              ? SourceHealthLine(currentL10n().serversPaused, HealthTone.warn)
              : sourcesHealthLine(health, [for (final s in server.sources) SuwayomiRules.sourceId(server.serverId, s.id)]),
          open: (context) => openSuwayomiServer(context, server.serverId),
          // iOS `ServerRemovalTarget(item)`: every Suwayomi row; one a Yorin server runs disconnects that server.
          remove: remover(ServerRemovalKind.suwayomi, server.serverId, server.name),
        );
      }(),
    // iOS `yorinList`: Yorin servers without Mihon (no Suwayomi row above) get their own row, since their page holds
    // the CloudStream repositories and extensions. Not in Books.
    for (final record in yorin)
      if (record.suwayomiServerId == null)
        SourcesServerItem(
          id: 'yorinServer:${record.serverId}',
          tabs: const {SourcesTab.manga, SourcesTab.anime, SourcesTab.moviesTV},
          name: record.name,
          tag: 'YORIN SERVER',
          detail: switch (record.cloudStreamExtensions) {
            final n? => currentL10n().serversCloudStreamExtensions(n),
            null => currentL10n().serversReposAndExtensions,
          },
          open: (context) => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => YorinServerPage(serverId: record.serverId))),
        ),
  ];
}


/// Sources › Your servers & folders: every kind of server in one page.
class ServersScreen extends StatelessWidget {
  const ServersScreen({super.key});

  @override
  Widget build(BuildContext context) => ServerPage.list(
        title: context.l10n.serversYourServersFolders,
        children: const [
          JellyfinServersSection(),
          SharesSection(),
          SuwayomiServersSection(),
          YorinServersSection(),
        ],
      );
}
