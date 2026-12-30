/// Suwayomi servers (`docs/SUWAYOMI.md`): the user's own Suwayomi-Server runs the Android (Tachiyomi) extensions, and
/// each of its installed sources becomes a normal manga source ([SuwayomiSource]), so browsing, the library, updates
/// and the reader work as for any other source. Only the user's server is contacted. Port of `SuwayomiHub.swift`.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../sources/runtime/runtime_providers.dart';
import '../../sources/runtime/suwayomi/suwayomi_client.dart';
import '../../sources/runtime/suwayomi/suwayomi_rules.dart';
import '../../sources/runtime/yorin_server/yorin_server_rules.dart';
import 'server_records.dart';
import 'server_store.dart';
import 'yorin_server_hub.dart';

/// The setup guide on the website.
const suwayomiGuideUrl = 'https://yorin.app/guides/suwayomi';

/// The one plain sentence the add screen and the Sources card show.
String get suwayomiExplainer => currentL10n().serversSuwayomiExplainer;

final suwayomiHubProvider = NotifierProvider<SuwayomiHub, ServerList<SuwayomiServerRecord>>(SuwayomiHub.new);

class SuwayomiHub extends Notifier<ServerList<SuwayomiServerRecord>> {
  @override
  ServerList<SuwayomiServerRecord> build() {
    final records = loadRecords(ref.read(serverPrefsProvider), ServerKeys.suwayomi, SuwayomiServerRecord.fromJson);
    final secrets = ref.read(serverSecretsProvider);
    Future(() async {
      await secrets.preload([for (final r in records) ServerKeys.suwayomiPassword(r.serverId)]);
      if (!ref.mounted) return;
      _updateImageAuth(state.records);
      state = state.touched();
    });
    return ServerList(records);
  }

  List<SuwayomiServerRecord> get servers => state.records;

  SuwayomiServerRecord? server(int serverId) {
    for (final s in state.records) {
      if (s.serverId == serverId) return s;
    }
    return null;
  }

  /// False when a server with an account lost its password (add it again).
  bool hasPassword(SuwayomiServerRecord server) =>
      server.userName.isEmpty || ref.read(serverSecretsProvider).has(ServerKeys.suwayomiPassword(server.serverId));

  /// The base a managed record's client really talks to (its token is in the secure store, never in the record).
  String? managedBase(SuwayomiServerRecord record) {
    final owner = record.managedBy;
    if (owner == null) return null;
    final yorin = ref.read(yorinServerHubProvider.notifier);
    final server = yorin.server(owner);
    final token = yorin.token(owner);
    if (server == null || token == null) return null;
    return ServerUrls(baseUrl: server.url, token: token).suwayomiBase;
  }

  SuwayomiClient client(SuwayomiServerRecord server) => SuwayomiClient(
        base: managedBase(server) ?? server.url,
        user: server.userName,
        password: ref.read(serverSecretsProvider).get(ServerKeys.suwayomiPassword(server.serverId)) ?? '',
        transport: ref.read(suwayomiTransportProvider),
      );

  /// Covers are loaded by URL only; tell the cover loader which servers need which header.
  void _updateImageAuth(List<SuwayomiServerRecord> records) {
    final headers = <String, String>{};
    for (final server in records) {
      final password = ref.read(serverSecretsProvider).get(ServerKeys.suwayomiPassword(server.serverId)) ?? '';
      final header = SuwayomiRules.authHeader(server.userName, password);
      if (header != null) headers[server.url] = header;
    }
    ref.read(suwayomiImageAuthProvider).set(headers);
  }

  Future<void> _save() async {
    await saveRecords(ref.read(serverPrefsProvider), ServerKeys.suwayomi, [for (final r in state.records) r.toJson()]);
    _updateImageAuth(state.records);
  }

  /// Asks the server who it is with these details, without saving anything (Test connection).
  Future<SuwayomiAbout> test({required String address, required String username, required String password}) async {
    final url = SuwayomiRules.normalizeUrl(address);
    if (url == null) throw const SuwayomiException(SuwayomiFailure.invalidAddress);
    return SuwayomiClient(
      base: url,
      user: username.trim(),
      password: password,
      transport: ref.read(suwayomiTransportProvider),
    ).about();
  }

  /// Checks the server, reads its sources and adds it (or updates its name, password and sources).
  Future<SuwayomiServerRecord> add({
    required String name,
    required String address,
    required String username,
    required String password,
  }) async {
    final url = SuwayomiRules.normalizeUrl(address);
    if (url == null) throw const SuwayomiException(SuwayomiFailure.invalidAddress);
    final user = username.trim();
    final client = SuwayomiClient(base: url, user: user, password: password, transport: ref.read(suwayomiTransportProvider));
    await client.about();
    final sources = await client.sources();
    final serverId = SuwayomiRules.serverId(url, user);
    final trimmed = name.trim();
    final record = SuwayomiServerRecord(
      serverId: serverId,
      name: trimmed.isEmpty ? (Uri.tryParse(url)?.host ?? 'Suwayomi') : trimmed,
      url: url,
      userName: user,
      addedAt: recordNow(),
      sources: sources,
    );
    await ref.read(serverSecretsProvider).set(ServerKeys.suwayomiPassword(serverId), user.isEmpty ? null : password);
    _upsert(record);
    await _save();
    return record;
  }

  void _upsert(SuwayomiServerRecord record) {
    final list = [...state.records];
    final index = list.indexWhere((s) => s.serverId == record.serverId);
    if (index >= 0) {
      list[index] = record;
    } else {
      list.add(record);
    }
    state = state.with_(list);
  }

  /// Adds or updates the Suwayomi side of a Yorin server connection: [url] is token-free (it is shown and stored),
  /// [base] is the one the requests use, and [serverId] is set by the caller so it never contains the token.
  Future<SuwayomiServerRecord> addManaged({
    required int serverId,
    required String name,
    required String url,
    required String base,
    required int managedBy,
  }) async {
    final sources = await SuwayomiClient(base: base, transport: ref.read(suwayomiTransportProvider)).sources();
    final record = SuwayomiServerRecord(
      serverId: serverId,
      name: name,
      url: url,
      userName: '',
      addedAt: recordNow(),
      sources: sources,
      managedBy: managedBy,
    );
    _upsert(record);
    await _save();
    return record;
  }

  /// Re-reads a server's installed sources (after installing or removing extensions there).
  Future<void> refreshSources(int serverId) async {
    final server = this.server(serverId);
    if (server == null) throw const SuwayomiException(SuwayomiFailure.removed);
    final sources = await client(server).sources();
    final current = this.server(serverId);
    if (current == null) return;
    final changed = current.sources.length != sources.length ||
        [for (final s in current.sources) s.toJson().toString()].join() != [for (final s in sources) s.toJson().toString()].join();
    if (changed) {
      _upsert(current.copyWith(sources: sources));
      await _save();
    }
  }

  /// Forgets the server and its password. Titles in the library stay (as a missing source until it's added again).
  Future<void> remove(SuwayomiServerRecord server) async {
    await ref.read(serverSecretsProvider).set(ServerKeys.suwayomiPassword(server.serverId), null);
    state = state.with_([
      for (final s in state.records)
        if (s.serverId != server.serverId) s,
    ]);
    await _save();
  }
}
