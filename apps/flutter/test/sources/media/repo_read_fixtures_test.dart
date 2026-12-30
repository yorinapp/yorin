import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/media/shim_repos.dart';

/// `contracts/fixtures/sources/repo-read-cases.json`. The Shosetsu rows run in the Kotlin host.
void main() {
  final spec = jsonDecode(File('../../contracts/fixtures/sources/repo-read-cases.json').readAsStringSync()) as Map;
  List<Map<String, Object?>> rows(String key) => (spec[key] as List).cast<Map<String, Object?>>();

  test('Paperback code files and trackers', () {
    for (final row in rows('paperback')) {
      final repo = ShimRepos.paperback((row['body']! as Map).cast(), Uri.parse(row['url']! as String));
      expect(
        [for (final e in repo.entries) {'id': e.scriptId, 'code': '${e.scriptUrl}', 'supported': e.unsupportedReason == null}],
        row['expect'],
        reason: row['name']! as String,
      );
    }
  });

  test('a mixed rating is not NSFW', () {
    for (final row in rows('ratings')) {
      final read = row['format'] == 'mana' ? ShimRepos.mana : ShimRepos.suwatte;
      final repo = read((row['body']! as Map).cast(), Uri.parse(row['url']! as String));
      expect([for (final e in repo.entries) e.nsfw], row['expect'], reason: row['name']! as String);
    }
  });

  test('Seanime marketplace rows', () {
    for (final row in rows('seanimeLists')) {
      final listed = (row['body']! as List).cast<Map>().where(ShimRepos.seanimeHasAddress);
      expect([for (final item in listed) item['id']], row['expect']);
    }
    for (final row in rows('seanimeManifests')) {
      final own = ShimRepos.seanimeOwnManifest((row['item']! as Map).cast(), Uri.parse(row['address']! as String));
      expect(own?.toString(), row['expect'], reason: row['name']! as String);
    }
  });

  test('escapes already in an address stay', () {
    for (final row in rows('urls')) {
      expect('${Uri.parse(row['in']! as String)}', row['out']);
    }
  });
}
