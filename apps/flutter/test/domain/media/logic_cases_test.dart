// Table-driven cases from `contracts/fixtures/logic-cases.json` (iOS `LogicCaseTests.swift`). The `continueOn`
// and `readingPlan` tables belong to other packages.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';

import 'fixtures.dart';

void main() {
  final cases = fixtureJson('logic-cases.json');
  List<Map<String, dynamic>> items(String key) => jObjects(cases[key]);

  test('the fixture is readable', () {
    for (final key in ['sniff', 'skipClassify', 'skipLabels', 'skipSegments', 'autoSkip', 'pill', 'watched',
        'persist', 'resume', 'nextEpisode', 'quality', 'ranker']) {
      expect(cases[key], isNotNull, reason: key);
    }
  });

  test('sniffs containers', () {
    for (final item in items('sniff')) {
      final url = jString(item['url']) ?? '';
      expect(StreamContainer.sniff(url).rawValue, jString(item['container']), reason: url);
    }
  });

  test('classifies skip types', () {
    for (final pair in jArray(cases['skipClassify'])) {
      final raw = jString((pair as List)[0]) ?? '';
      expect(SkipLogic.classify(raw)?.rawValue, jString(pair[1]), reason: raw);
    }
    for (final item in items('skipLabels')) {
      final type = SkipType.fromRaw(jString(item['type']))!;
      expect(SkipLogic.label(type), jString(item['label']));
      expect(SkipLogic.isEnding(type), jBool(item['isEnding']));
    }
  });

  final segments = [
    for (final item in items('skipSegments'))
      if (SkipType.fromRaw(jString(item['type'])) case final type?)
        SkipSegment(type: type, startMs: jInt(item['startMs']) ?? 0, endMs: jInt(item['endMs']) ?? 0),
  ];

  SkipSegment? skipCall(
    Map<String, dynamic> item,
    SkipSegment? Function({
      required int positionMs,
      required List<SkipSegment> segments,
      required SkipToggles toggles,
      required Set<int> firedStarts,
      required bool resumePending,
    }) call,
  ) => call(
    positionMs: jInt(item['posMs']) ?? 0,
    segments: segments,
    toggles: SkipToggles(op: jBool(item['op']), ed: jBool(item['ed']), recap: jBool(item['recap'])),
    firedStarts: jArray(item['fired']).map(jInt).whereType<int>().toSet(),
    resumePending: jBool(item['resumePending']),
  );

  test('auto skip', () {
    expect(items('autoSkip'), isNotEmpty);
    for (final item in items('autoSkip')) {
      expect(skipCall(item, SkipLogic.autoSkipAt)?.startMs, jInt(item['expectStart']), reason: '$item');
    }
  });

  test('skip pill', () {
    expect(items('pill'), isNotEmpty);
    for (final item in items('pill')) {
      expect(skipCall(item, SkipLogic.pillSegment)?.startMs, jInt(item['expectStart']), reason: '$item');
    }
  });

  test('watched rule', () {
    for (final item in items('watched')) {
      final watched = WatchProgressPolicy.isWatched(
        positionMs: jInt(item['posMs']) ?? 0,
        durationMs: jInt(item['durMs']) ?? 0,
        endingStartMs: jInt(item['edStartMs']),
        threshold: jDouble(item['threshold']) ?? WatchProgressPolicy.defaultWatchedThreshold,
      );
      expect(watched, jBool(item['expect']), reason: '$item');
    }
  });

  test('jump guard', () {
    for (final item in items('persist')) {
      final persist = WatchProgressPolicy.shouldPersist(
        positionMs: jInt(item['posMs']) ?? 0,
        lastGoodMs: jInt(item['lastGoodMs']) ?? 0,
        elapsedMs: jInt(item['elapsedMs']) ?? 0,
        durationMs: jInt(item['durMs']) ?? 0,
        userSeeked: jBool(item['userSeek']),
      );
      expect(persist, jBool(item['expect']), reason: '$item');
    }
  });

  test('resume position', () {
    for (final item in items('resume')) {
      final resume = WatchProgressPolicy.resumePosition(
        savedMs: jInt(item['savedMs']) ?? 0,
        durationMs: jInt(item['durMs']) ?? 0,
        endingStartMs: jInt(item['edStartMs']),
      );
      expect(resume, jInt(item['expect']), reason: '$item');
    }
  });

  test('next episode', () {
    for (final group in items('nextEpisode')) {
      final episodes = [
        for (final item in jObjects(group['episodes']))
          EpisodeCandidate(
            id: jString(item['id']) ?? '',
            number: jDouble(item['number']) ?? 0,
            playable: jBool(item['playable']),
            filler: jBool(item['filler']),
            season: jInt(item['season']) ?? -1,
          ),
      ];
      for (final item in jObjects(group['cases'])) {
        final next = NextEpisodeRule.next(
          jString(item['current']) ?? '',
          episodes,
          skipFiller: jBool(item['skipFiller']),
        );
        expect(next?.id, jString(item['expect']), reason: '$item');
      }
    }
  });

  test('quality labels', () {
    for (final triple in jArray(cases['quality'])) {
      final label = jString((triple as List)[0]);
      expect(StreamRanker.qualityHeight(label), jInt(triple[1]), reason: '$label');
      expect(StreamRanker.isAuto(label), jBool(triple[2]), reason: '$label');
    }
  });

  test('ranks streams', () {
    final spec = jObject(cases['ranker'])!;
    List<MediaStream> parse(String key) => [
      for (final item in jObjects(spec[key]))
        MediaStream(
          url: jString(item['url']) ?? '',
          quality: jString(item['quality']),
          label: jString(item['label']),
          kind: StreamKind.parse(jString(item['kind'])),
          audioLang: jString(item['audioLang']),
          debrid: jString(item['debrid']),
          cached: item['cached'] is bool ? item['cached'] as bool : null,
          sizeBytes: jInt(item['sizeBytes']),
        ),
    ];
    final lists = {'streams': parse('streams'), 'kinds': parse('kindStreams'), 'debrid': parse('debridStreams')};
    final rankerCases = jObjects(spec['cases']);
    expect(rankerCases, isNotEmpty);
    for (final item in rankerCases) {
      final prefs = jObject(item['prefs'])!;
      final streams = lists[jString(item['streams']) ?? 'streams']!;
      final kind = jString(prefs['kind']);
      final ranked = StreamRanker.rank(
        streams,
        StreamPreferences(
          kind: kind == null ? null : StreamKind.parse(kind),
          audioLang: jString(prefs['audioLang']),
          rememberedLabel: jString(prefs['rememberedLabel']),
          quality: jInt(prefs['quality']),
          supportsMkv: jBool(prefs['supportsMKV']),
          sizePreference: jString(prefs['sizePreference']) == 'smaller' ? SizePreference.smaller : SizePreference.larger,
        ),
      );
      final name = jString(item['name']) ?? '';
      expect(ranked.map((r) => r.stream.label).whereType<String>().toList(),
          jArray(item['order']).whereType<String>().toList(), reason: name);
      expect(ranked.where((r) => !r.supported).map((r) => r.stream.label).whereType<String>().toList(),
          jArray(item['unsupported']).whereType<String>().toList(), reason: name);
      expect(ranked.where((r) => !r.autoplay).map((r) => r.stream.label).whereType<String>().toList(),
          jArray(item['noAutoplay'] ?? item['unsupported']).whereType<String>().toList(), reason: name);
    }
  });
}
