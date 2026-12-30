// Native `SetupMirror.recordRemoved` crashed with a Swift exclusivity conflict on every sync that removed something
// (5419d3a12); the Dart mirror reads and writes one entry, so it can't, and this keeps its result.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/account/setup/setup_mirror.dart';
import 'package:yorin/data/account/setup/setup_row.dart';

void main() {
  test('recording a removal marks the row done and no longer held, and an unknown key does nothing', () {
    final mirror = SetupMirror(MemorySetupMirrorStorage());
    mirror.debugFill([SetupMirrorEntry(SetupRow(key: 'ext:yorin-js:a', updatedAt: 3000))..held = true]);
    mirror.recordRemoved('ext:yorin-js:a');
    final entry = mirror.entries['ext:yorin-js:a']!;
    expect(entry.held, isFalse);
    expect(entry.status, SetupStatus.done);
    expect(entry.appliedAt, 3000);
    mirror.recordRemoved('missing');
    expect(mirror.entries.keys, ['ext:yorin-js:a']);
  });
}
