import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/sources/source_format_status.dart';
import 'package:yorin/features/sources/source_formats.dart';

/// `contracts/fixtures/sources/format-links.json`: the cases `SourceFormats.detect` must answer, and the table of what
/// this app does with each format (`sourceFormats`, the `flutterIos` and `flutterAndroid` columns).
void main() {
  final spec = jsonDecode(File('../../contracts/fixtures/sources/format-links.json').readAsStringSync()) as Map<String, Object?>;

  group('detect', () {
    for (final c in (spec['cases']! as List).cast<Map<String, Object?>>()) {
      test(c['name']! as String, () {
        final got = SourceFormats.detect(c['url']! as String, fetched: c['fetched'] as String?);
        final want = c['expect']! as Map<String, Object?>;
        expect(got.format, want['format']);
        expect(got.repoUrl, want['repoUrl']);
        if (want['via'] != null) expect(got.via, want['via']);
      });
    }
  });

  test('the status table is the contract\'s, for both Flutter platforms', () {
    final formats = (spec['formats']! as Map).cast<String, Map<String, Object?>>();
    expect(sourceFormats.keys.toSet(), formats.keys.toSet());
    for (final MapEntry(:key, :value) in formats.entries) {
      final status = (value['status']! as Map).cast<String, String>();
      final info = sourceFormats[key]!;
      expect(info.flutterIos.name, status['flutterIos'], reason: key);
      expect(info.flutterAndroid.name, status['flutterAndroid'], reason: key);
      expect(info.message, value['message'], reason: key);
      expect(info.name, value['name'], reason: key);
    }
  });

  test('Sora and Hayase run on both platforms; Tsundoku too (step 4)', () {
    expect(sourceFormats['sora']!.flutterIos, SourceFormatState.works);
    expect(sourceFormats['sora']!.flutterAndroid, SourceFormatState.works);
    expect(sourceFormats['hayase']!.flutterIos, SourceFormatState.works);
    expect(sourceFormats['hayase']!.flutterAndroid, SourceFormatState.works);
    expect(sourceFormats['aidoku']!.flutterAndroid, SourceFormatState.works);
    expect(sourceFormats['tsundoku']!.flutterAndroid, SourceFormatState.works);
    expect(sourceFormats['tsundoku']!.flutterIos, SourceFormatState.works);
  });

  test('the step 3 formats run on both platforms; Kotatsu and Shosetsu run on both too (step 4)', () {
    for (final id in const ['paperback', 'mana', 'suwatte', 'seanime', 'ireader']) {
      expect(sourceFormats[id]!.flutterIos, SourceFormatState.works, reason: id);
      expect(sourceFormats[id]!.flutterAndroid, SourceFormatState.works, reason: id);
    }
    for (final id in const ['kotatsu', 'shosetsu']) {
      expect(sourceFormats[id]!.flutterIos, SourceFormatState.works, reason: id);
      expect(sourceFormats[id]!.flutterAndroid, SourceFormatState.works, reason: id);
    }
  });
}
