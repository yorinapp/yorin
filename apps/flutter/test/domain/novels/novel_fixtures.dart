import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// `contracts/fixtures/novels`, found from the Flutter app folder (tests run with `apps/flutter` as the cwd).
Directory novelFixtureRoot() {
  var dir = Directory.current.absolute;
  for (var i = 0; i < 6; i++) {
    final candidate = Directory('${dir.path}/contracts/fixtures/novels');
    if (candidate.existsSync()) return candidate;
    dir = dir.parent;
  }
  throw StateError('contracts/fixtures/novels not found from ${Directory.current.path}');
}

Uint8List fixtureBytes(String path) => File('${novelFixtureRoot().path}/$path').readAsBytesSync();

String fixtureText(String path) => utf8.decode(fixtureBytes(path));

dynamic fixtureJson(String path) => jsonDecode(fixtureText(path));

Uint8List utf8Bytes(String s) => Uint8List.fromList(utf8.encode(s));
