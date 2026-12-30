/// The saved servers as manga sources: every installed source of each Suwayomi server (and of a Yorin server's Suwayomi
/// engine) is a normal [MangaSource], built from the remembered lists so library titles keep their source while the
/// server is offline. Override `serverSourcesProvider` with [serverSourcesProviderOverride] (see `servers.dart`).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sources/manga_source.dart';
import '../../sources/runtime/suwayomi/suwayomi_client.dart';
import 'suwayomi_hub.dart';
import 'yorin_server_hub.dart';

/// Every server's sources, from the remembered lists (no network). Rebuilt when a server is added, removed or its
/// source list or password changes.
final serverMangaSourcesProvider = Provider<List<MangaSource>>((ref) {
  final hub = ref.watch(suwayomiHubProvider);
  final notifier = ref.read(suwayomiHubProvider.notifier);
  // A managed server's client carries the Yorin server's access key: rebuild when that connection changes.
  ref.watch(yorinServerHubProvider);
  return [
    for (final server in hub.records)
      for (final info in server.sources)
        SuwayomiSource(
          serverId: server.serverId,
          serverName: server.name,
          info: info,
          client: notifier.client(server),
          kind: server.managedBy == null ? SourceKind.suwayomi : SourceKind.yorinServer,
        ),
  ];
});

/// The override that makes saved servers appear as sources.
final serverSourcesProviderOverride = serverSourcesProvider.overrideWith((ref) => ref.watch(serverMangaSourcesProvider));

/// The Suwayomi sources of one server, sorted by name (the server pages list them).
final suwayomiSourcesOfProvider = Provider.family<List<SuwayomiSource>, int>((ref, serverId) {
  final sources = [
    for (final s in ref.watch(serverMangaSourcesProvider))
      if (s is SuwayomiSource && s.serverId == serverId) s,
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return sources;
});
