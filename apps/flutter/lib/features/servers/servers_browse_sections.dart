/// Browse › Sources (Anime, Movies & TV): the Jellyfin and Emby servers and the shared folders, each section only when
/// there is one (iOS `MediaServersBrowseSection` and `MediaSharesBrowseSection`). Adding a server is the floating Add
/// and Settings › Sources; those pages keep the Add server row, the explainers and the notes.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/tokens.dart';
import '../sources/source_widgets.dart' show SourcesSection;
import '../../l10n/l10n.dart';
import 'jellyfin_hub.dart';
import 'jellyfin_screens.dart';
import 'library_servers.dart';
import 'server_widgets.dart';
import 'share_hub.dart';
import 'share_screens.dart';

/// "Your servers": a row per Jellyfin or Emby server opening its page (long-press to remove); nothing without one.
class MediaServersBrowseSection extends ConsumerWidget {
  const MediaServersBrowseSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servers = ref.watch(jellyfinHubProvider).records;
    if (servers.isEmpty) return const SizedBox.shrink();
    final hub = ref.read(jellyfinHubProvider.notifier);
    return SourcesSection(
      header: context.l10n.serversYourServers,
      separatorIndent: Spacing.l + 32 + Spacing.m,
      children: [
        for (final server in servers)
          ServerRow(
            leading: LibraryServerIcon(kind: LibraryServerKind.ofJellyfin(server.kind), size: 32),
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
    );
  }
}

/// "Shared folders": a row per WebDAV or SMB share opening its top folder; nothing without one.
class MediaSharesBrowseSection extends ConsumerWidget {
  const MediaSharesBrowseSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shares = ref.watch(shareHubProvider).records;
    if (shares.isEmpty) return const SizedBox.shrink();
    return SourcesSection(
      header: context.l10n.serversSharedFolders,
      separatorIndent: Spacing.l + 32 + Spacing.m,
      children: [for (final share in shares) ShareRow(share: share, iconSize: 32)],
    );
  }
}
