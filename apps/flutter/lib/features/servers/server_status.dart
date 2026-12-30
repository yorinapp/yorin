/// What Library knows about each server between visits: movie and show counts (one `/Items/Counts` call per server, at
/// most every ten minutes), whether the last request failed and whether the server refused the token. Kept in memory
/// only; nothing is sent anywhere but the user's own server. Port of `LibraryServerStatusStore`.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'jellyfin_client.dart';
import 'jellyfin_hub.dart';
import 'jellyfin_models.dart';
import 'library_servers.dart';
import 'share_hub.dart';

/// Every server and share, servers first, as Library shows them.
final libraryServersProvider = Provider<List<LibraryServer>>((ref) {
  final jellyfin = ref.watch(jellyfinHubProvider).records;
  final shares = ref.watch(shareHubProvider).records;
  return [
    for (final s in jellyfin) LibraryServer(sourceId: s.sourceId, kind: LibraryServerKind.ofJellyfin(s.kind), name: s.name),
    for (final s in shares) LibraryServer(sourceId: s.sourceId, kind: LibraryServerKind.ofShare(s.kind), name: s.name),
  ];
});

class ServerStatusState {
  const ServerStatusState({this.counts = const {}, this.failed = const {}, this.refused = const {}});
  final Map<int, JellyfinCounts?> counts;
  final Set<int> failed;
  final Set<int> refused;

  ServerStatusState copyWith({Map<int, JellyfinCounts?>? counts, Set<int>? failed, Set<int>? refused}) =>
      ServerStatusState(counts: counts ?? this.counts, failed: failed ?? this.failed, refused: refused ?? this.refused);
}

final libraryServerStatusProvider =
    NotifierProvider<LibraryServerStatusStore, ServerStatusState>(LibraryServerStatusStore.new);

class LibraryServerStatusStore extends Notifier<ServerStatusState> {
  static const _interval = Duration(minutes: 10);
  final _checked = <int, DateTime>{};

  @override
  ServerStatusState build() => const ServerStatusState();

  /// A request to the server or share worked (its page or folder loaded).
  void markReachable(int sourceId) {
    if (!ref.mounted) return;
    if (!state.failed.contains(sourceId) && !state.refused.contains(sourceId)) return;
    state = state.copyWith(failed: {...state.failed}..remove(sourceId), refused: {...state.refused}..remove(sourceId));
  }

  /// A request to it failed. A refused sign-in counts as signed out, anything else as "Can't reach".
  void markFailed(int sourceId, Object error) {
    if (!ref.mounted) return;
    if (error is JellyfinHubError || error is ShareHubError) return;
    if (error is JellyfinUnauthorized) {
      state = state.copyWith(refused: {...state.refused, sourceId});
    } else {
      state = state.copyWith(failed: {...state.failed, sourceId});
    }
  }

  LibraryServerStatus status(LibraryServer server) {
    final bool signedIn;
    if (server.kind.isShare) {
      final hub = ref.read(shareHubProvider.notifier);
      final share = hub.share(server.sourceId);
      signedIn = share != null && hub.hasPassword(share);
    } else {
      final hub = ref.read(jellyfinHubProvider.notifier);
      final record = hub.server(server.sourceId);
      signedIn = record != null && hub.isSignedIn(record);
    }
    return LibraryServerStatus.resolve(
      signedIn: signedIn && !state.refused.contains(server.sourceId),
      lastRequestFailed: state.failed.contains(server.sourceId),
      counts: state.counts[server.sourceId],
    );
  }

  /// Asks each signed-in Jellyfin or Emby server for its counts, unless it was asked recently.
  Future<void> refresh() async {
    final hub = ref.read(jellyfinHubProvider.notifier);
    final now = DateTime.now();
    final due = <(int, JellyfinClient)>[];
    for (final server in hub.servers) {
      if (!hub.isSignedIn(server)) continue;
      final id = server.sourceId;
      final last = _checked[id];
      if (last != null && now.difference(last) < _interval) continue;
      try {
        due.add((id, hub.client(id)));
        _checked[id] = now;
      } on Object {
        continue;
      }
    }
    if (due.isEmpty) return;
    // Every server at once, so one that can't be reached doesn't hold up the others.
    final results = await Future.wait([
      for (final (id, client) in due)
        client.counts().then<(int, Object?, Object?)>((c) => (id, c, null), onError: (Object e) => (id, null, e)),
    ]);
    if (!ref.mounted) return;
    for (final (id, counts, error) in results) {
      if (error == null) {
        state = state.copyWith(counts: {...state.counts, id: counts as JellyfinCounts?});
        markReachable(id);
      } else {
        _checked.remove(id);
        markFailed(id, error);
      }
    }
  }
}
