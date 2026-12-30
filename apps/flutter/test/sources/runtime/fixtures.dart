import 'dart:convert';
import 'dart:io';

/// The repo root's `contracts/fixtures` (tests run from apps/flutter).
const contractsDir = '../../contracts/fixtures';

/// The iOS MediaRuntime test fixtures.
const mediaFixturesDir = '../ios/Packages/MangaKit/Tests/MediaRuntimeTests/Fixtures';

Object? readFixture(String path) => jsonDecode(File('$contractsDir/$path').readAsStringSync());

Map<String, Object?> readFixtureObject(String path) => readFixture(path)! as Map<String, Object?>;
