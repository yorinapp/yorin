// The app's on-device AI model catalogue against contracts/fixtures/translation/device-models.json, and the bits of
// the prompt and reply that differ from "My AI key".
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/translation/device_models.dart';

void main() {
  test('the catalogue equals the fixture', () {
    final f = jsonDecode(File('../../contracts/fixtures/translation/device-models.json').readAsStringSync()) as Map;
    expect(f['version'], 3);
    final rows = (f['models'] as List).cast<Map<String, dynamic>>();
    expect([for (final m in deviceModels) m.toJson()], rows);
  });

  test('looks models up by id', () {
    expect(deviceModel('gemma-3-1b')?.letter, 'G');
    expect(deviceModel('qwen3-1.7b')?.noThink, isTrue);
    expect(deviceModel('qwen3-4b')?.noThink, isFalse);
    expect([for (final m in deviceModels) m.bytes], orderedEquals([...deviceModels.map((m) => m.bytes)]..sort()));
    expect(deviceModel(''), isNull);
    // v3 dropped these: a stored choice of one falls back to the system engine.
    expect(deviceModel('gemma-3-270m'), isNull);
    expect(deviceModel('qwen3-0.6b'), isNull);
    expect([for (final m in deviceModels) if (m.id.endsWith('4b')) m.minMemoryGB], [6, 6]);
  });

  test('turns thinking off only where the model thinks', () {
    expect(deviceModelSystemPrompt(deviceModel('qwen3-1.7b')!, 'P'), 'P\n/no_think');
    expect(deviceModelSystemPrompt(deviceModel('gemma-3-1b')!, 'P'), 'P');
  });

  test('strips think blocks, closed or not', () {
    expect(stripThinking('<think>\n\n</think>\n\n{"t":[]}'), '{"t":[]}');
    expect(stripThinking('<think>hmm {"t":[1]}</think>{"t":[2]}'), '{"t":[2]}');
    expect(stripThinking('{"t":[3]}<think>unfinished'), '{"t":[3]}');
    expect(stripThinking('plain'), 'plain');
  });
}
