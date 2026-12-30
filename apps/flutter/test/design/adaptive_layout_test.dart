import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/adaptive_layout.dart';

void main() {
  test('side margins keep content to the readable width', () {
    expect(AdaptiveLayout.sideMargin(1000), 90);
    expect(AdaptiveLayout.sideMargin(700), 0);
  });

  test('the tablet redesign widths', () {
    expect(AdaptiveLayout.sidebarExpandedWidth, 1100);
    expect(AdaptiveLayout.titleHeaderHeight, 394);
    expect(AdaptiveLayout.titleGridColumns, 3);
  });
}
