/// Send to TV's data (`TvTransferSource`) over the app's stores: the backup export, the Stremio add-ons, the media
/// source manager and the manga sources.
///
/// Tracker logins do not move yet: the clients keep their tokens to themselves, so every signed-in tracker is listed
/// under "log in again on the TV" instead (the footer says so).
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/tracking/tracker_id.dart';
import '../../data/tracking/tracking_manager.dart';
import '../../features/backup/automatic_backups.dart';
import '../../features/servers/tv_transfer.dart';
import '../../features/stremio/data/stremio_hub.dart';
import '../../sources/manga_source.dart' show sourcesProvider;
import '../../sources/media/media_providers.dart';
import '../../l10n/l10n.dart';

class AppTvTransferSource implements TvTransferSource {
  AppTvTransferSource(this.ref, {required this.deviceName});
  final Ref ref;

  @override
  final String deviceName;

  @override
  String get platform => Platform.isIOS ? 'ios' : 'flutter';

  @override
  Future<Uint8List> backup() => ref.read(automaticBackupsProvider.notifier).buildBytes();

  List<String> _signedIn() {
    final state = ref.read(trackingManagerProvider);
    return [for (final t in TrackerId.values) if (state.isLoggedIn(t)) t.title];
  }

  @override
  Future<({List<TvTransferTracker> logins, List<String> needsLogin})> trackerLogins() async =>
      (logins: const <TvTransferTracker>[], needsLogin: _signedIn());

  @override
  Future<List<TvTransferAddon>> addons() async {
    final hub = ref.read(stremioHubProvider.notifier);
    await hub.start();
    final addons = ref.read(stremioHubProvider).addons;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    final out = <TvTransferAddon>[];
    try {
      for (final addon in addons) {
        if (addon.isBuiltIn) continue;
        final url = addon.ref.manifestUrl;
        final raw = addon.manifest.raw;
        final manifest = raw.isNotEmpty ? raw : await _fetch(client, url);
        if (manifest == null) continue;
        out.add(TvTransferAddon(url: url, manifest: manifest, enabled: addon.ref.enabled));
      }
    } finally {
      client.close(force: true);
    }
    return out;
  }

  static Future<String?> _fetch(HttpClient client, String url) async {
    try {
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close().timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      return await response.transform(const SystemEncoding().decoder).join();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<({List<TvTransferMediaRepo> repos, List<TvTransferMediaSource> sources})> mediaSources() async {
    final manager = await ref.read(mediaSourceManagerProvider.future);
    final repos = await manager.repositories();
    return (
      repos: [
        for (final r in repos) TvTransferMediaRepo(url: r.url, name: r.name, kind: r.kind, signingKey: r.signingKey),
      ],
      sources: [
        for (final s in manager.installedSources())
          TvTransferMediaSource(
            sourceId: s.id,
            key: s.entry.scriptId,
            name: s.entry.name,
            repoUrl: s.entry.repository.toString(),
          ),
      ],
    );
  }

  @override
  Future<List<TvTransferMangaSource>> mangaSources() async => [
    for (final s in ref.read(sourcesProvider)) TvTransferMangaSource(id: s.id, name: s.name),
  ];

  @override
  Future<String> footer() async {
    final signedIn = _signedIn();
    var text = TvTransferSender.footerText(malLoggedIn: false);
    if (signedIn.isNotEmpty) text += ' ${currentL10n().coreTvTransferLogInAgain(signedIn.join(', '))}';
    return text;
  }
}
