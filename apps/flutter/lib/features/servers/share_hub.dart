/// Shared folders (`docs/MEDIA_SERVERS.md`, Part 2): WebDAV and SMB shares from a NAS or a PC. Each share is one
/// synthetic media source ([ShareUrl.sourceId]); a video file is a movie-like title with one episode whose url is the
/// file's path in the share. Port of `ShareHub.swift`.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/media/media_http.dart';
import '../../domain/media/media_models.dart';
import '../../l10n/l10n.dart';
import 'server_records.dart';
import 'server_store.dart';
import 'share_models.dart';
import 'smb_backend.dart';
import 'webdav_client.dart';

class ShareHubError implements Exception {
  ShareHubError.removed() : message = currentL10n().serversShareRemoved;
  ShareHubError.passwordMissing(String name) : message = currentL10n().serversSharePasswordMissing(name);

  final String message;

  @override
  String toString() => message;
}

final shareHubProvider = NotifierProvider<ShareHub, ServerList<ShareRecord>>(ShareHub.new);

class ShareHub extends Notifier<ServerList<ShareRecord>> {
  @override
  ServerList<ShareRecord> build() {
    final records = loadRecords(ref.read(serverPrefsProvider), ServerKeys.shares, ShareRecord.fromJson);
    final secrets = ref.read(serverSecretsProvider);
    Future(() async {
      await secrets.preload([for (final r in records) ServerKeys.sharePassword(r.sourceId)]);
      if (ref.mounted) state = state.touched();
    });
    return ServerList(records);
  }

  List<ShareRecord> get shares => state.records;

  ShareRecord? share(int sourceId) {
    for (final s in state.records) {
      if (s.sourceId == sourceId) return s;
    }
    return null;
  }

  bool isShare(int sourceId) => share(sourceId) != null;

  /// False when a share with an account lost its password (add it again).
  bool hasPassword(ShareRecord share) =>
      share.userName.isEmpty || ref.read(serverSecretsProvider).has(ServerKeys.sharePassword(share.sourceId));

  /// What a share can do, whatever its protocol; throws when it was removed or its password is gone.
  ShareBrowser browser(int sourceId) {
    final share = this.share(sourceId);
    if (share == null) throw ShareHubError.removed();
    final password = ref.read(serverSecretsProvider).get(ServerKeys.sharePassword(sourceId));
    if (password == null && share.userName.isNotEmpty) throw ShareHubError.passwordMissing(share.name);
    return ShareBrowser(
      record: share,
      password: password ?? '',
      http: ref.read(serverHttpProvider),
      smb: ref.read(smbBackendProvider),
    );
  }

  Future<void> _save() =>
      saveRecords(ref.read(serverPrefsProvider), ServerKeys.shares, [for (final r in state.records) r.toJson()]);

  /// Checks the share (lists its top folder with these details) and adds it, or updates its password.
  Future<ShareRecord> add({
    required ShareKind kind,
    required String address,
    required String username,
    required String password,
  }) async {
    final user = username.trim();
    final String url;
    switch (kind) {
      case ShareKind.webdav:
        final base = ShareUrl.normalizeWebDav(address);
        if (base == null) throw ShareError.invalidAddress;
        url = base;
      case ShareKind.smb:
        final smb = ShareUrl.normalizeSmb(address);
        if (smb == null) throw ShareError.invalidAddress;
        url = smb.url;
    }
    final sourceId = ShareUrl.sourceId(kind, url, user);
    final record = ShareRecord(
      sourceId: sourceId,
      kind: kind,
      name: ShareUrl.shareName(url),
      url: url,
      userName: user,
      addedAt: recordNow(),
    );
    await ShareBrowser(
      record: record,
      password: password,
      http: ref.read(serverHttpProvider),
      smb: ref.read(smbBackendProvider),
    ).list('/');
    await ref.read(serverSecretsProvider).set(ServerKeys.sharePassword(sourceId), user.isEmpty && password.isEmpty ? null : password);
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

  /// Forgets the share and its password. Titles in the library stay.
  Future<void> remove(ShareRecord share) async {
    await ref.read(serverSecretsProvider).set(ServerKeys.sharePassword(share.sourceId), null);
    state = state.with_([
      for (final s in state.records)
        if (s.sourceId != share.sourceId) s,
    ]);
    await _save();
  }
}

/// One share's listings and streams. A value: safe to hand to the player's loader.
class ShareBrowser {
  ShareBrowser({required this.record, required String password, required MediaHttp http, required SmbBackend smb})
      : _webdav = record.kind == ShareKind.webdav
            ? WebDavClient(http: http, base: record.url, user: record.userName, password: password)
            : null,
        _smb = record.kind == ShareKind.smb ? _account(record, password) : null,
        _smbBackend = smb;

  final ShareRecord record;
  final WebDavClient? _webdav;
  final SmbAccount? _smb;
  final SmbBackend _smbBackend;

  static SmbAccount _account(ShareRecord record, String password) {
    final address = ShareUrl.normalizeSmb(record.url);
    if (address == null) throw ShareError.invalidAddress;
    return SmbAccount(address: address, user: record.userName, password: password);
  }

  /// A folder's folders and video files, folders first.
  Future<List<ShareEntry>> list(String path) {
    final webdav = _webdav;
    if (webdav != null) return webdav.list(path);
    return _smbBackend.list(_smb!, path);
  }

  /// The file's stream, with the subtitles next to it (best effort: one listing of its folder).
  Future<List<MediaStream>> streams(String path) async {
    final name = ShareListing.lastSegment(path);
    ShareEntry? sibling;
    try {
      final entries = await list(ShareListing.parentPath(path));
      sibling = entries.where((e) => !e.folder && e.path == path).firstOrNull;
    } on Object {
      sibling = null;
    }
    final entry = sibling ?? ShareEntry(name: name, path: path, folder: false);
    final webdav = _webdav;
    if (webdav != null) return [webdav.stream(entry)];
    final smb = _smb!;
    final url = await _smbBackend.streamUrl(smb, path);
    final subtitles = <(ShareSubtitle, String)>[];
    for (final sub in entry.subtitles) {
      subtitles.add((sub, await _smbBackend.streamUrl(smb, sub.path)));
    }
    return [ShareStreams.stream(url: url, name: name, headers: const {}, subtitles: subtitles)];
  }
}
