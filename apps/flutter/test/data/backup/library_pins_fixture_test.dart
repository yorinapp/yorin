// contracts/fixtures/backup/library_pins_small.tachibk (made by iOS): decoded and compared with
// library_pins_expected.json, re-encoded byte for byte, and its pin and section fields written by us.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/backup/backup.dart';
import 'package:yorin/data/backup/backup_codec.dart';
import 'package:yorin/data/backup/wire.dart';

import 'fixture_support.dart';

void main() {
  const name = 'library_pins_small';
  final expected = expectedJson('library_pins_expected.json', name);
  final raw = rawFixture(name);
  final backup = Backup.decode(raw);

  test('re-encodes byte for byte and round-trips through the codec', () {
    expect(backup.encode(), raw);
    expect(Backup.decode(backup.encode()), backup);
    const codec = BackupCodec(appId: ShioriExtras.androidAppId);
    expect(codec.decode(codec.encode(backup)), backup);
    expect(codec.decode(fixtureFile('$name.tachibk')), backup);
  });

  test('the protobuf, its manga-only view and its top-level fields match', () {
    expect(sha256Hex(raw), expected['protobufSha256']);
    expect(sha256Hex(rawMangaOnly(raw)), expected['mangaOnlySha256']);
    expect(sha256Hex(backup.encodeMangaOnly()), expected['mangaOnlySha256']);
    expect(topLevelFields(raw), expected['topLevelFields']);
  });

  test('every pin and section is read', () {
    expect(
      [for (final m in backup.manga) {'title': m.title, 'url': m.url, 'pinnedAt': m.pinnedAt}],
      expected['manga'],
    );
    expect(
      [for (final a in backup.anime) {'title': a.title, 'url': a.url, 'kind': a.kind, 'pinnedAt': a.pinnedAt}],
      expected['media'],
    );
    expect(
      [for (final n in backup.novels) {'title': n.title, 'url': n.url, 'pinnedAt': n.pinnedAt}],
      expected['novels'],
    );
    expect(
      [for (final c in backup.animeCategories) {'name': c.name, 'order': c.order, 'section': c.section}],
      expected['mediaCategories'],
    );
    expect(
      [for (final c in backup.categories) {'name': c.name, 'section': c.section}],
      expected['mangaCategories'],
    );
    expect(
      [for (final c in backup.novelCategories) {'name': c.name, 'section': c.section}],
      expected['novelCategories'],
    );
  });

  test('an unpinned entry writes no pin field, a pinned one writes the field', () {
    final plain = BackupManga(source: 1, url: '/m/2', title: 'Second Manga');
    final pinned = BackupManga(source: 1, url: '/m/2', title: 'Second Manga', pinnedAt: 5);
    expect(pinned.encode().length, greaterThan(plain.encode().length));
    expect(_fields(pinned.encode()), contains(7700));
    expect(_fields(plain.encode()), isNot(contains(7700)));
    expect(_fields(BackupAnime(source: 1, url: '/a', pinnedAt: 5).encode()), contains(7704));
    expect(_fields(BackupAnime(source: 1, url: '/a').encode()), isNot(contains(7704)));
    expect(_fields(BackupNovel(source: 1, url: '/n', pinnedAt: 5).encode()), contains(7700));
    expect(_fields(BackupNovel(source: 1, url: '/n').encode()), isNot(contains(7700)));
  });

  test('only media categories write a section, and only anime or movies', () {
    final cat = BackupCategory(name: 'A', section: 'movies');
    expect(_fields(cat.encode(includeId: true, includeSection: true)), contains(7700));
    expect(_fields(cat.encode(includeId: true)), isNot(contains(7700)));
    expect(
      _fields(BackupCategory(name: 'A', section: 'books').encode(includeId: true, includeSection: true)),
      isNot(contains(7700)),
    );
  });
}

List<int> _fields(Uint8List bytes) {
  final out = <int>[];
  final r = ProtoReader(bytes);
  while (r.next()) {
    out.add(r.field);
    r.skip();
  }
  return out;
}
