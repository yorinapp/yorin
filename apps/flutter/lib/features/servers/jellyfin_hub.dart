/// Personal media servers (`docs/MEDIA_SERVERS.md`): the server list, sign-in and sign-out, and a client per server.
/// Each signed-in account is one synthetic media source ([JellyfinServer.sourceId]). Port of `JellyfinHub.swift`.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import 'jellyfin_client.dart';
import '../../player/player_args.dart' show PlayerProgressReporter;
import 'jellyfin_models.dart';
import 'jellyfin_resolver.dart' show JellyfinResolved;
import 'server_records.dart';
import 'server_store.dart';

/// "This server was removed" and "sign in again", for a server the hub no longer has a token for.
class JellyfinHubError implements Exception {
  JellyfinHubError.removed() : message = currentL10n().serversServerRemoved;
  JellyfinHubError.signedOut(String name) : message = currentL10n().serversSignInAgain(name);

  final String message;

  @override
  String toString() => message;
}

final jellyfinHubProvider = NotifierProvider<JellyfinHub, ServerList<JellyfinServerRecord>>(JellyfinHub.new);

class JellyfinHub extends Notifier<ServerList<JellyfinServerRecord>> {
  @override
  ServerList<JellyfinServerRecord> build() {
    final records = loadRecords(ref.read(serverPrefsProvider), ServerKeys.jellyfin, JellyfinServerRecord.fromJson);
    final secrets = ref.read(serverSecretsProvider);
    Future(() async {
      await secrets.preload([for (final r in records) ServerKeys.jellyfinToken(r.sourceId)]);
      if (ref.mounted) state = state.touched();
    });
    return ServerList(records);
  }

  List<JellyfinServerRecord> get servers => state.records;

  JellyfinServerRecord? server(int sourceId) {
    for (final s in state.records) {
      if (s.sourceId == sourceId) return s;
    }
    return null;
  }

  bool isServer(int sourceId) => server(sourceId) != null;

  bool isSignedIn(JellyfinServerRecord server) => ref.read(serverSecretsProvider).has(ServerKeys.jellyfinToken(server.sourceId));

  JellyfinClient _base(String base, JellyfinServerKind kind) => JellyfinClient(
        http: ref.read(serverHttpProvider),
        base: base,
        kind: kind,
        info: ref.read(jellyfinClientInfoProvider),
      );

  /// The signed-in client for a server; throws when the token is gone (sign in again).
  JellyfinClient client(int sourceId) {
    final server = this.server(sourceId);
    if (server == null) throw JellyfinHubError.removed();
    final token = ref.read(serverSecretsProvider).get(ServerKeys.jellyfinToken(sourceId));
    if (token == null) throw JellyfinHubError.signedOut(server.name);
    return _base(server.url, server.kind).signedIn(token: token, userId: server.userId);
  }

  Future<void> _save() =>
      saveRecords(ref.read(serverPrefsProvider), ServerKeys.jellyfin, [for (final r in state.records) r.toJson()]);

  /// Signs in (the password is used for this request only) and adds the server, or refreshes its token.
  Future<JellyfinServerRecord> add({required String address, required String username, required String password}) async {
    final base = JellyfinServer.normalizeUrl(address);
    if (base == null) throw JellyfinError.invalidAddress;
    final info = await _base(base, JellyfinServerKind.jellyfin).systemInfo();
    final auth = await _base(base, info.kind).authenticate(username: username.trim(), password: password);
    final serverId = auth.serverId ?? info.id;
    final sourceId = JellyfinServer.sourceId(serverId, auth.userId);
    await ref.read(serverSecretsProvider).set(ServerKeys.jellyfinToken(sourceId), auth.token);
    final record = JellyfinServerRecord(
      sourceId: sourceId,
      kind: info.kind,
      serverId: serverId,
      name: info.name,
      url: base,
      userId: auth.userId,
      userName: auth.userName,
      addedAt: recordNow(),
    );
    final list = [...state.records];
    final index = list.indexWhere((s) => s.sourceId == sourceId);
    if (index >= 0) {
      list[index] = record;
    } else {
      list.add(record);
    }
    state = state.with_(list);
    await _save();
    return record;
  }

  /// Signs out (best effort) and forgets the server. Titles in the library stay.
  Future<void> remove(JellyfinServerRecord server) async {
    try {
      await client(server.sourceId).logout();
    } on Object {
      // best effort
    }
    await ref.read(serverSecretsProvider).set(ServerKeys.jellyfinToken(server.sourceId), null);
    state = state.with_([
      for (final s in state.records)
        if (s.sourceId != server.sourceId) s,
    ]);
    await _save();
  }

  /// Watched marks set by hand go to the server too (best effort).
  void markPlayed(int sourceId, List<String> itemIds, {required bool played}) {
    final JellyfinClient client;
    try {
      client = this.client(sourceId);
    } on Object {
      return;
    }
    unawaited(() async {
      for (final item in itemIds) {
        try {
          await client.setPlayed(item, played: played);
        } on Object {
          // best effort
        }
      }
    }());
  }
}

/// Reports one player session to the server: Playing on the first progress write, Progress on writes and pause,
/// Stopped when an episode is left or the player closes, PlayedItems when the watched line is crossed. Best effort:
/// failures are dropped. Incognito sessions never get a reporter.
class JellyfinReporter {
  JellyfinReporter({required this.client, required this.items});

  final JellyfinClient client;

  /// Episode key (the app's episode row id) to item id.
  final Map<int, String> items;
  final _sessions = <String, JellyfinPlaybackInfo>{};
  final _started = <String>{};
  final _lastPosition = <int, int>{};

  void remember(String item, JellyfinPlaybackInfo info) => _sessions[item] = info;

  JellyfinReport? _report(int episode, int positionMs) {
    final item = items[episode];
    if (item == null) return null;
    final info = _sessions[item];
    return JellyfinReport(
      itemId: item,
      mediaSourceId: info?.streams.firstOrNull?.mediaSourceId ?? item,
      playSessionId: info?.playSessionId,
      positionMs: positionMs,
    );
  }

  Future<void> progress(int episode, {required int positionMs, required bool paused}) async {
    final report = _report(episode, positionMs);
    if (report == null) return;
    _lastPosition[episode] = positionMs;
    try {
      if (_started.add(report.itemId)) await client.reportPlaying(report);
      await client.reportProgress(report, paused: paused);
    } on Object {
      // best effort
    }
  }

  /// [positionMs] null: the last position reported.
  Future<void> stopped(int episode, {int? positionMs}) async {
    final report = _report(episode, positionMs ?? _lastPosition[episode] ?? 0);
    if (report == null || !_started.contains(report.itemId)) return;
    _started.remove(report.itemId);
    try {
      await client.reportStopped(report);
    } on Object {
      // best effort
    }
  }

  Future<void> played(int episode) async {
    final item = items[episode];
    if (item == null) return;
    try {
      await client.setPlayed(item, played: true);
    } on Object {
      // best effort
    }
  }
}

/// One Jellyfin item's playback as the player's [PlayerProgressReporter]: the item's play session id and media source
/// id ride on every report.
class JellyfinPlayerReporter implements PlayerProgressReporter {
  JellyfinPlayerReporter({required JellyfinClient client, required String itemId, required JellyfinResolved resolved, required String mediaSourceId})
    : _reporter = JellyfinReporter(client: client, items: {_episode: itemId}) {
    _reporter.remember(
      itemId,
      JellyfinPlaybackInfo(
        playSessionId: resolved.playSessionId,
        streams: [JellyfinStream(mediaSourceId: mediaSourceId, url: '', container: '')],
      ),
    );
  }

  static const _episode = 0;
  final JellyfinReporter _reporter;

  @override
  void progress(int positionMs, {required bool paused}) =>
      unawaited(_reporter.progress(_episode, positionMs: positionMs, paused: paused));

  @override
  void stopped(int positionMs) => unawaited(_reporter.stopped(_episode, positionMs: positionMs));

  @override
  void watched() => unawaited(_reporter.played(_episode));
}
