// Shared helpers for the golden backup fixtures (contracts/fixtures/backup): reading them, and the
// summaries iOS (`MediaFixtureExportTests.summary`) and desktop (`tests/novels.rs`) compare with
// the committed `*_expected.json`.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:yorin/data/backup/backup.dart';
import 'package:yorin/data/backup/backup_codec.dart';
import 'package:yorin/data/backup/wire.dart';

/// `contracts/fixtures/backup`, from `apps/flutter` (where `flutter test` runs).
final fixtureDir = Directory('../../contracts/fixtures/backup');

Uint8List fixtureFile(String name) =>
    File('${fixtureDir.path}/$name').readAsBytesSync();

/// The uncompressed protobuf of `<name>.tachibk`.
Uint8List rawFixture(String name) =>
    Uint8List.fromList(BackupCodec.decompress(fixtureFile('$name.tachibk')));

/// `<file>[key]` from an expected JSON file.
Map<String, dynamic> expectedJson(String file, String key) =>
    (jsonDecode(File('${fixtureDir.path}/$file').readAsStringSync())
            as Map)[key]
        as Map<String, dynamic>;

String sha256Hex(List<int> data) => sha256.convert(data).toString();

/// The top-level field numbers present, sorted.
List<int> topLevelFields(List<int> protobuf) {
  final fields = <int>{};
  final r = ProtoReader(protobuf);
  while (r.next()) {
    fields.add(r.field);
    r.skip();
  }
  return fields.toList()..sort();
}

/// Fields 1, 2 and 101 copied from the raw bytes and written on their own: what stock Mihon
/// sees (iOS `StockMihonShape.reencoded`), independent of the models.
Uint8List rawMangaOnly(List<int> protobuf) {
  final parts = {1: <Uint8List>[], 2: <Uint8List>[], 101: <Uint8List>[]};
  final r = ProtoReader(protobuf);
  while (r.next()) {
    final list = parts[r.field];
    if (list == null) {
      r.skip();
    } else {
      list.add(r.readBytes());
    }
  }
  final w = ProtoWriter();
  for (final MapEntry(:key, :value) in parts.entries) {
    for (final bytes in value) {
      w.writeBytes(key, bytes);
    }
  }
  return w.toBytes();
}

/// iOS's per-fixture summary for `media_compat_expected.json`.
Map<String, Object?> mediaSummary(
  Backup backup,
  List<int> protobuf, {
  required bool detailed,
}) {
  final episodes = [for (final a in backup.anime) ...a.episodes];
  final kinds = <String, int>{};
  for (final a in backup.anime) {
    kinds.update('${a.kind}', (n) => n + 1, ifAbsent: () => 1);
  }
  final tracks = <String, int>{};
  for (final t in [for (final a in backup.anime) ...a.tracking]) {
    tracks.update('${t.syncId}', (n) => n + 1, ifAbsent: () => 1);
  }
  int sum(Iterable<int> values) => values.fold(0, (a, b) => a + b);
  return {
    'protobufSha256': sha256Hex(protobuf),
    'mangaOnlySha256': sha256Hex(rawMangaOnly(protobuf)),
    'mangaCount': backup.manga.length,
    'chapterCount': sum(backup.manga.map((m) => m.chapters.length)),
    'mangaTitles': backup.manga.take(3).map((m) => m.title).toList(),
    'animeCount': backup.anime.length,
    'episodeCount': episodes.length,
    'seenEpisodes': episodes.where((e) => e.seen).length,
    'positionMsTotal': sum(episodes.map((e) => e.lastSecondSeen)),
    'durationMsTotal': sum(episodes.map((e) => e.totalSeconds)),
    'historyCount': sum(backup.anime.map((a) => a.history.length)),
    'animeCategories': [
      for (final c in backup.animeCategories)
        {'name': c.name, 'order': c.order, 'flags': c.flags},
    ],
    'animeSources': [
      for (final s in backup.animeSources)
        {'id': '${s.sourceId}', 'name': s.name},
    ],
    'kinds': kinds,
    'tracksBySyncId': tracks,
    'topLevelFields': topLevelFields(protobuf),
    if (backup.extras case final extras?) 'extras': _extrasSummary(extras),
    if (detailed) 'anime': backup.anime.map(_animeSummary).toList(),
  };
}

Map<String, Object?> _extrasSummary(ShioriExtras extras) => {
  'formatVersion': extras.formatVersion,
  'appId': extras.appId,
  'stremioAddons': [
    for (final a in extras.stremioAddons)
      {
        'transportUrl': a.transportUrl,
        'position': a.position,
        'enabled': a.enabled,
        'addedAt': a.addedAt,
      },
  ],
  'mediaSourceRepos': [
    for (final r in extras.mediaSourceRepos)
      {
        'url': r.url,
        'name': r.name,
        'kind': r.kind,
        'signingKey': r.signingKey,
      },
  ],
  'settings': extras.settings.map(_settingSummary).toList(),
};

Map<String, Object?> _settingSummary(BackupSetting setting) {
  final (type, value) = switch (setting.value) {
    BoolSetting(:final value) => ('bool', value as Object),
    IntSetting(:final value) => ('sint64', value),
    DoubleSetting(:final value) => ('double', value),
    StringSetting(:final value) => ('string', value),
    StringListSetting(:final value) => ('strings', value),
  };
  return {'key': setting.key, 'type': type, 'value': value};
}

Map<String, Object?> _animeSummary(BackupAnime a) => {
  'source': '${a.source}',
  'url': a.url,
  'title': a.title,
  'kind': a.kind,
  'favorite': a.favorite,
  'id': a.id?.toString(),
  'parentId': a.parentId?.toString(),
  'seasonNumber': a.seasonNumber,
  'year': a.year,
  'categories': a.categories,
  'externalIds': [
    for (final x in a.externalIds) {'provider': x.provider, 'value': x.value},
  ],
  'stremioRef': a.stremioRef == null
      ? null
      : {'type': a.stremioRef!.type, 'id': a.stremioRef!.id},
  'history': [
    for (final h in a.history)
      {'url': h.url, 'lastRead': h.lastRead, 'readDuration': h.readDuration},
  ],
  'tracking': [
    for (final t in a.tracking)
      {
        'syncId': t.syncId,
        'mediaId': t.mediaId,
        'lastEpisodeSeen': t.lastEpisodeSeen,
        'score': t.score,
        'status': t.status,
        'totalEpisodes': t.totalEpisodes,
      },
  ],
  'episodes': [
    for (final e in a.episodes)
      {
        'url': e.url,
        'name': e.name,
        'seen': e.seen,
        'bookmark': e.bookmark,
        'filler': e.fillermark,
        'positionMs': e.lastSecondSeen,
        'durationMs': e.totalSeconds,
        'episodeNumber': e.episodeNumber,
        'seasonNumber': e.seasonNumber,
      },
  ],
};

/// Desktop's novels summary for `novels_expected.json`.
Map<String, Object?> novelsSummary(Backup backup) {
  final extras = backup.extras!;
  return {
    'mangaOnlySha256': sha256Hex(backup.encodeMangaOnly()),
    'mangaCount': backup.manga.length,
    'mangaTitles': backup.manga.map((m) => m.title).toList(),
    'novels': backup.novels.map(_novelSummary).toList(),
    'novelCategories': [
      for (final c in backup.novelCategories)
        {'name': c.name, 'order': c.order, 'id': c.id, 'flags': c.flags},
    ],
    'novelSources': [
      for (final s in backup.novelSources)
        {'id': '${s.sourceId}', 'name': s.name},
    ],
    'extras': {
      'appId': extras.appId,
      'formatVersion': extras.formatVersion,
      'novelRepos': [
        for (final r in extras.novelRepos) {'url': r.url, 'name': r.name},
      ],
      'mediaSourceRepos': extras.mediaSourceRepos.length,
    },
  };
}

Map<String, Object?> _novelSummary(BackupNovel n) => {
  'source': '${n.source}',
  'url': n.url,
  'title': n.title,
  'author': n.author,
  'artist': n.artist,
  'description': n.description,
  'genres': n.genres,
  'status': n.status,
  'coverUrl': n.coverUrl,
  'kind': n.kind,
  'dateAdded': n.dateAdded,
  'favorite': n.favorite,
  'categories': n.categories,
  'viewerFlags': n.viewerFlags,
  'chapters': [
    for (final c in n.chapters)
      {
        'url': c.url,
        'name': c.name,
        'number': c.number,
        'volume': c.volume,
        'read': c.read,
        'bookmark': c.bookmark,
        'locator': c.locator,
        'progress': c.progress,
        'dateFetch': c.dateFetch,
        'dateUpload': c.dateUpload,
        'lastRead': c.lastRead,
      },
  ],
  'history': [
    for (final h in n.history)
      {'url': h.url, 'lastRead': h.lastRead, 'readDuration': h.readDuration},
  ],
  'tracks': [
    for (final t in n.tracks)
      {
        'syncId': t.syncId,
        'libraryId': t.libraryId,
        'remoteId': t.remoteId,
        'trackingUrl': t.trackingUrl,
        'title': t.title,
        'lastChapterRead': t.lastChapterRead,
        'totalChapters': t.totalChapters,
        'score': t.score,
        'status': t.status,
        'startedReadingDate': t.startedReadingDate,
        'finishedReadingDate': t.finishedReadingDate,
        'private': t.isPrivate,
      },
  ],
  'externalIds': [
    for (final x in n.externalIds) {'provider': x.provider, 'value': x.value},
  ],
};
