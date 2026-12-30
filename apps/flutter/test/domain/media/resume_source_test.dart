// Which source Continue plays from, from `contracts/fixtures/playback/resume-source.json`.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/resume_source.dart';

import 'fixtures.dart';

void main() {
  final fixture = fixtureJson('playback/resume-source.json');

  test('metadata providers match the fixture', () {
    expect(ResumeSource.metadataProviders, jArray(fixture['metadataProviders']).cast<String>().toSet());
  });

  test('isMetadataOnly', () {
    final cases = jObjects(fixture['isMetadataOnly']);
    expect(cases, isNotEmpty);
    for (final c in cases) {
      expect(ResumeSource.isMetadataOnly(jString(c['name'])), jBool(c['metadataOnly']), reason: '${c['name']}');
    }
  });

  test('decide', () {
    final cases = jObjects(fixture['decide']);
    expect(cases, isNotEmpty);
    for (final c in cases) {
      final r = ResumeSource.decide(origin: jString(c['origin']), played: jString(c['played']), picked: jString(c['picked']));
      final reason = '${c['name']}';
      switch (c['action']) {
        case 'playFrom':
          expect(r, isA<ResumePlayFrom>(), reason: reason);
          expect((r as ResumePlayFrom).source, c['source'], reason: reason);
        case 'ask':
          expect(r, isA<ResumeAsk>(), reason: reason);
        default:
          expect(r, isA<ResumePlayBest>(), reason: reason);
      }
    }
  });
}
