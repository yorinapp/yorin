// The restore merges outside the database, against the shared fixtures: manga repos
// (contracts/fixtures/backup/manga_repos_cases.json), CloudStream repositories (cloudstream_cases.json), the
// setup-key URL normalisation (contracts/fixtures/sync/setup-keys.json) and the Binge queue union.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/backup/backup.dart';
import 'package:yorin/data/backup/backup_merge.dart';

import 'fixture_support.dart';

Map<String, dynamic> _json(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

void main() {
  group('manga_repos_cases.json', () {
    final cases =
        _json('${fixtureDir.path}/manga_repos_cases.json')['cases'] as List;
    for (final c in cases.cast<Map<String, dynamic>>()) {
      test(c['name'], () {
        final local = [
          for (final r in (c['local'] as List).cast<Map<String, dynamic>>())
            (url: r['url'] as String, kind: r['kind'] as String),
        ];
        final backup = [
          for (final r in (c['backup'] as List).cast<Map<String, dynamic>>())
            BackupMangaSourceRepo(
              url: r['url'] as String,
              name: r['name'] as String? ?? '',
              kind: r['kind'] as String,
            ),
        ];
        final merged = mangaReposMerge(
          backup,
          local: local,
          runs: (c['runs'] as List).cast<String>().toSet(),
        );
        final added = merged.added;
        expect(
          [for (final r in merged.kept) (url: r.url, name: r.name, kind: r.kind)],
          [
            for (final r in (c['kept'] as List).cast<Map<String, dynamic>>())
              (url: r['url'] as String, name: r['name'] as String, kind: r['kind'] as String),
          ],
        );
        expect(
          [for (final r in added) (url: r.url, kind: r.kind)],
          [
            for (final r in (c['added'] as List).cast<Map<String, dynamic>>())
              (url: r['url'] as String, kind: r['kind'] as String),
          ],
        );
        expect(
          [...local, for (final r in added) (url: r.url, kind: r.kind)],
          [
            for (final r in (c['result'] as List).cast<Map<String, dynamic>>())
              (url: r['url'] as String, kind: r['kind'] as String),
          ],
        );
      });
    }
  });

  group('cloudstream_cases.json', () {
    final cases =
        _json('${fixtureDir.path}/cloudstream_cases.json')['cases'] as List;
    for (final c in cases.cast<Map<String, dynamic>>()) {
      test(c['name'], () {
        final local = [
          for (final r in (c['local'] as List).cast<Map<String, dynamic>>())
            CloudStreamRepoState(
              url: r['url'] as String,
              name: r['name'] as String? ?? '',
              extensions: [
                for (final n in (r['installed'] as List? ?? []).cast<String>())
                  CloudStreamExtensionState(internalName: n, installed: true),
                for (final n in (r['listed'] as List? ?? []).cast<String>())
                  CloudStreamExtensionState(internalName: n),
              ],
            ),
        ];
        final backup = [
          for (final r in (c['backup'] as List).cast<Map<String, dynamic>>())
            BackupCloudStreamRepo(
              url: r['url'] as String,
              name: r['name'] as String? ?? '',
              extensions: [
                for (final e
                    in (r['extensions'] as List).cast<Map<String, dynamic>>())
                  BackupCloudStreamExtension(
                    internalName: e['internalName'] as String,
                    name: e['name'] as String? ?? '',
                  ),
              ],
            ),
        ];
        final merged = mergeCloudStreamRepos(local: local, backup: backup);
        expect(
          [
            for (final r in merged)
              {'url': r.url, 'name': r.name, 'installed': r.installed},
          ],
          [
            for (final r in (c['result'] as List).cast<Map<String, dynamic>>())
              {
                'url': r['url'],
                'name': r['name'],
                'installed': (r['installed'] as List).cast<String>(),
              },
          ],
        );
      });
    }
  });

  test('cloudStreamReposToBackup keeps installed extensions only', () {
    final out = cloudStreamReposToBackup([
      const CloudStreamRepoState(
        url: 'https://example.org/repo.json',
        name: 'Repo',
        extensions: [
          CloudStreamExtensionState(
            internalName: 'A',
            name: 'a',
            installed: true,
          ),
          CloudStreamExtensionState(internalName: 'B', name: 'b'),
        ],
      ),
    ]);
    expect(out, [
      BackupCloudStreamRepo(
        url: 'https://example.org/repo.json',
        name: 'Repo',
        extensions: [BackupCloudStreamExtension(internalName: 'A', name: 'a')],
      ),
    ]);
  });

  group('setup-keys.json normalize', () {
    final cases =
        _json('../../contracts/fixtures/sync/setup-keys.json')['normalize']
            as List;
    for (final c in cases.cast<Map<String, dynamic>>()) {
      test(c['name'], () {
        expect(normalizeSetupUrl(c['input'] as String), c['expect']);
      });
    }
  });

  group('Binge queue', () {
    BackupQueueEntry e(String url, [int count = 0]) =>
        BackupQueueEntry(source: 1, url: url, dailyCount: count);

    test('keeps the device order and appends the backup others', () {
      final merged = mergeBingeQueue(
        local: [e('/b'), e('/a', 3)],
        backup: [e('/c', 2), e('/a', 5), e('/b', 4), e('')],
      );
      expect(merged, [e('/b', 4), e('/a', 3), e('/c', 2)]);
    });

    test('same url on another source is another series', () {
      final merged = mergeBingeQueue(
        local: [e('/a')],
        backup: [BackupQueueEntry(source: 2, url: '/a')],
      );
      expect(merged.length, 2);
    });

    test('an empty backup changes nothing', () {
      expect(mergeBingeQueue(local: [e('/a', 1)], backup: []), [e('/a', 1)]);
    });
  });
}
