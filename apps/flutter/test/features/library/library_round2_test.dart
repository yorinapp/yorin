import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/library/library_settings.dart' show stickyCategoryHeaders;
import 'package:yorin/features/library/search_drawer.dart';

void main() {
  test('category header behaviour reads the earlier stored values as iOS does', () {
    expect(stickyCategoryHeaders('stick'), isTrue);
    expect(stickyCategoryHeaders('glass'), isTrue);
    expect(stickyCategoryHeaders(null), isTrue);
    expect(stickyCategoryHeaders('scrollAway'), isFalse);
    expect(stickyCategoryHeaders('hideOnScroll'), isFalse);
  });

  test('the search drawer snaps to the nearer side when a scroll ends part way', () {
    expect(LibrarySearchDrawerState.snapTarget(10, 0, 49), 0);
    expect(LibrarySearchDrawerState.snapTarget(30, 0, 49), 49);
    expect(LibrarySearchDrawerState.snapTarget(0, 0, 49), isNull);
    expect(LibrarySearchDrawerState.snapTarget(49, 0, 49), isNull);
    expect(LibrarySearchDrawerState.snapTarget(300, 0, 49), isNull);
  });
}
