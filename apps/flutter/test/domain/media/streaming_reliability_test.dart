// `docs/streaming-reliability.md`: routes, manifest answers, stream facts and fields, the TorBox file pick, the
// playback error policy and failover candidates, from `contracts/fixtures` (iOS `StreamingReliabilityTests.swift`).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';
import 'package:yorin/features/media_providers/core/torbox.dart';
import 'package:yorin/features/stremio/core/stream_facts.dart';
import 'package:yorin/features/stremio/core/stremio_manifest.dart';
import 'package:yorin/features/stremio/core/stremio_models.dart';
import 'package:yorin/features/stremio/core/stremio_routes.dart';

import 'fixtures.dart';

void main() {
  test('routes keep the manifest query', () {
    final cases = jObjects(fixtureJson('stremio/routes.json')['cases']);
    expect(cases, isNotEmpty);
    for (final c in cases) {
      final manifest = jString(c['manifestUrl'])!;
      final name = jString(c['_case']);
      expect(StremioRoutes.transportBase(manifest), jString(c['base']), reason: name);
      final extras = [
        for (final pair in jArray(c['extras'])) (name: (pair as List)[0] as String, value: pair[1] as String),
      ];
      expect(
        StremioRoutes.url(
          base: manifest,
          resource: jString(c['resource'])!,
          type: jString(c['type'])!,
          id: jString(c['id'])!,
          extras: extras,
        ),
        jString(c['url']),
        reason: name,
      );
    }
  });

  test('manifest answers over every entry', () {
    for (final c in jObjects(fixtureJson('stremio/manifest-answers.json')['cases'])) {
      final manifest = StremioManifest.parseText(jsonEncode(c['manifest']))!;
      for (final q in jObjects(c['queries'])) {
        expect(
          manifest.answers(resource: jString(q['resource'])!, type: jString(q['type'])!, id: jString(q['id'])),
          jBool(q['answers']),
          reason: '${c['_case']} $q',
        );
      }
    }
  });

  test('stream facts', () {
    for (final row in jObjects(fixtureJson('stremio/stream-facts.json')['rows'])) {
      final stream = jObject(row['stream'])!;
      final hints = jObject(stream['behaviorHints']) ?? const {};
      final facts = StremioStreamFacts.parse(
        name: jString(stream['name']),
        title: jString(stream['title']),
        description: jString(stream['description']),
        filename: jString(hints['filename']),
        videoSize: jInt(hints['videoSize']),
      );
      final want = jObject(row['facts'])!;
      final name = jString(row['_case']);
      expect(facts.debrid, jString(want['debrid']), reason: name);
      expect(facts.cached, want['cached'] is bool ? want['cached'] : null, reason: name);
      expect(facts.sizeBytes, jInt(want['sizeBytes']), reason: name);
      expect(facts.resolution, jString(want['resolution']), reason: name);
      expect(facts.hdr, jString(want['hdr']), reason: name);
      expect(facts.codec, jString(want['codec']), reason: name);
      expect(facts.tenBit, jBool(want['tenBit']), reason: name);
      expect(facts.audio, jArray(want['audio']).cast<String>(), reason: name);
      expect(facts.languages, jArray(want['languages']).cast<String>(), reason: name);
    }
  });

  test('stream fields', () {
    final fixture = fixtureJson('stremio/stream-fields.json');
    final streams = StremioParser.streams(utf8.encode(jsonEncode(fixture['response'])));
    final expected = jObjects(fixture['expected']);
    expect(streams, hasLength(expected.length));
    for (var i = 0; i < streams.length; i++) {
      final (stream, want) = (streams[i], expected[i]);
      expect(stream.headers, jObject(want['requestHeaders']));
      expect(stream.responseHeaders, jObject(want['responseHeaders']));
      final subs = jObjects(want['subtitles']);
      expect(stream.subtitles.map((s) => s.url).toList(), subs.map((s) => s['url']).toList());
      expect(stream.subtitles.map((s) => s.lang).toList(), subs.map((s) => s['lang']).toList());
      expect(stream.subtitles.map((s) => s.label).toList(), subs.map((s) => s['label']).toList());
    }
  });

  (int, int)? episode(Object? value) {
    final list = jArray(value);
    return list.length == 2 ? (jInt(list[0])!, jInt(list[1])!) : null;
  }

  test('TorBox file pick', () {
    final fixture = fixtureJson('torbox/pick.json');
    final torrents = jObject(fixture['torrents'])!;
    for (final c in jObjects(fixture['cases'])) {
      final files = [
        for (final f in jObjects(torrents[jString(c['torrent'])]))
          TorBoxFile(id: jInt(f['id'])!, name: jString(f['name'])!, size: jInt(f['size'])!),
      ];
      expect(
        TorBoxFilePicker.pick(files, fileIdx: jInt(c['fileIdx']), filename: jString(c['filename']), episode: episode(c['episode'])),
        jInt(c['fileId']),
        reason: jString(c['_case']),
      );
    }
  });

  test('TorBox file pick, expected.json', () {
    final expected = fixtureJson('torbox/expected.json');
    for (final c in jObjects(expected['pickFile'])) {
      final list = TorBoxApi.torrents(fixtureBytes('torbox/${c['file']}'));
      final torrent = TorBoxApi.find(list, jString(c['hash'])!)!;
      expect(
        TorBoxFilePicker.pick(
          torrent.files,
          fileIdx: jInt(c['fileIdx']),
          filename: jString(c['filename']),
          episode: episode(c['episode']),
        ),
        jInt(c['fileId']),
        reason: jString(c['_case']),
      );
    }
  });

  test('playback error policy', () {
    final fixture = fixtureJson('playback/error-policy.json');
    FailureKind kind(Object? raw) => FailureKind.values.byName(raw! as String);
    for (final c in jObjects(fixture['classify'])) {
      expect(PlaybackPolicy.isPermanent(kind(c['kind']), jInt(c['status'])), jBool(c['permanent']), reason: '$c');
    }
    for (final c in jObjects(fixture['expiringCredentials'])) {
      final url = jString(c['url'])!;
      expect(PlaybackPolicy.hasExpiringCredentials(url), jBool(c['expiring']), reason: url);
    }
    for (final c in jObjects(fixture['decide'])) {
      final input = jObject(c['input'])!;
      final decision = PlaybackPolicy.decide(
        StreamFailure(
          kind: kind(input['kind']),
          status: jInt(input['status']),
          phase: PlaybackPhase.values.byName(jString(input['phase'])!),
          retriesUsed: jInt(input['retriesUsed']) ?? 0,
          engineSwitchAvailable: jBool(input['engineSwitchAvailable']),
          urlHasExpiringCredentials: jBool(input['urlHasExpiringCredentials']),
          linkRefreshed: jBool(input['linkRefreshed']),
        ),
      );
      final want = jObject(c['expect'])!;
      final name = jString(c['_case']);
      expect(decision.action.name, jString(want['action']), reason: name);
      expect(decision.delayMs, jInt(want['delayMs']), reason: name);
      expect(decision.recordMirrorFailure, jBool(want['recordMirrorFailure']), reason: name);
    }
    for (final c in jObjects(fixture['watchdog'])) {
      final name = jString(c['_case']);
      final cap = PlaybackPolicy.startCap(
        url: jString(c['url'])!,
        container: jString(c['container']),
        sizeBytes: jInt(c['sizeBytes']),
        height: jInt(c['height']),
        remux: jBool(c['remux']),
      );
      expect(cap, jInt(c['capMs']), reason: name);
      final failed = PlaybackPolicy.startTimedOut(
        elapsedMs: jInt(c['elapsedMs'])!,
        sinceBufferGrowthMs: jInt(c['sinceBufferGrowthMs'])!,
        capMs: cap,
      );
      expect(failed ? 'fail' : 'wait', jString(c['result']), reason: name);
    }
    for (final c in jObjects(fixture['stall'])) {
      final input = jObject(c['input'])!;
      final (action, seek) = PlaybackPolicy.stall(
        stallsHandled: jInt(input['stallsHandled'])!,
        positionMs: jInt(input['positionMs'])!,
        bufferedEndMs: jInt(input['bufferedEndMs'])!,
      );
      final want = jObject(c['expect'])!;
      expect(action.name, jString(want['action']), reason: jString(c['_case']));
      expect(seek, jInt(want['seekToMs']), reason: jString(c['_case']));
    }
  });

  test('failover candidates', () {
    final fixture = fixtureJson('playback/failover.json');
    FailoverCandidate candidate(Map<String, dynamic> o) => FailoverCandidate(
      id: jString(o['id'])!,
      provider: jString(o['provider'])!,
      kind: FailoverKind.parse(jString(o['kind'])),
      infoHash: jString(o['infoHash']),
      fileIdx: jInt(o['fileIdx']),
      uncachedDebrid: jBool(o['uncachedDebrid']),
    );
    final candidates = jObjects(fixture['candidates']).map(candidate).toList();
    for (final c in jObjects(fixture['cases'])) {
      final next = FailoverCandidates.next(
        failed: candidate(jObject(c['failed'])!),
        candidates: candidates,
        tried: jObjects(c['tried']).map(candidate).toList(),
      );
      expect(next.map((n) => n.id).toList(), jArray(c['order']).cast<String>(), reason: jString(c['_case']));
    }
  });

  test('failover candidates by kind: extensions, then add-ons, then torrents', () {
    final fixture = jObject(fixtureJson('playback/failover.json')['byKind'])!;
    FailoverCandidate candidate(Map<String, dynamic> o) => FailoverCandidate(
      id: jString(o['id'])!,
      provider: jString(o['provider'])!,
      kind: FailoverKind.parse(jString(o['kind'])),
      infoHash: jString(o['infoHash']),
      fileIdx: jInt(o['fileIdx']),
      uncachedDebrid: jBool(o['uncachedDebrid']),
    );
    final candidates = jObjects(fixture['candidates']).map(candidate).toList();
    final cases = jObjects(fixture['cases']);
    expect(cases, isNotEmpty);
    for (final c in cases) {
      final tried = [
        for (final t in jArray(c['tried']))
          t is String ? candidates.firstWhere((k) => k.id == t) : candidate(t as Map<String, dynamic>),
      ];
      final next = FailoverCandidates.next(failed: candidate(jObject(c['failed'])!), candidates: candidates, tried: tried);
      expect(next.map((n) => n.id).toList(), jArray(c['order']).cast<String>(), reason: jString(c['_case']));
    }
  });
}
