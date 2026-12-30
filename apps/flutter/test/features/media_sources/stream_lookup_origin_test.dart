// The origin provider is listed first (iOS `StreamLookup.pinned`).
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/media_sources/stream_lookup.dart';

void main() {
  test('pinned moves the origin to the front and keeps the rest in order', () {
    expect(StreamLookup.pinned(['a', 'b', 'c', 'd'], 'c', (s) => s), ['c', 'a', 'b', 'd']);
    expect(StreamLookup.pinned(['a', 'b'], 'a', (s) => s), ['a', 'b']);
    expect(StreamLookup.pinned(['a', 'b'], 'z', (s) => s), ['a', 'b']);
    expect(StreamLookup.pinned(['a', 'b'], null, (s) => s), ['a', 'b']);
  });
}
