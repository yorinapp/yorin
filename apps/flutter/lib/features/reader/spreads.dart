/// Double-page spreads (iOS `SpreadLayout`): neighbouring pages of one chapter are paired, a wide page (a spread of
/// its own) stands alone, and with "shift double pages" each chapter's first page stands alone too.
library;

/// One page as the pairing sees it.
class SpreadUnit {
  const SpreadUnit({required this.index, this.chapter, this.wide = false});

  /// Position in the page list.
  final int index;

  /// The chapter it belongs to; null for a transition page, which is never paired.
  final int? chapter;
  final bool wide;
}

/// The page indices shown together, in reading order.
class ReaderSpread {
  const ReaderSpread(this.pages, {this.half = 0});
  final List<int> pages;

  /// Android's "split wide pages": 0 shows the page whole, 1 its first half in reading order, 2 its second.
  final int half;

  int get first => pages.first;
  int get last => pages.last;
  bool contains(int page) => pages.contains(page);

  /// Left to right on screen: right-to-left reading (or inverted pairs) puts the later page on the left.
  List<int> screenOrder({required bool rightToLeft, required bool inverted}) =>
      rightToLeft != inverted ? pages.reversed.toList() : pages;

  @override
  bool operator ==(Object other) => other is ReaderSpread && other.half == half && _same(other.pages, pages);
  @override
  int get hashCode => Object.hash(half, Object.hashAll(pages));
  @override
  String toString() => 'ReaderSpread($pages${half == 0 ? '' : ', half $half'})';

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

abstract final class SpreadLayout {
  static List<ReaderSpread> pair(List<SpreadUnit> units, {required bool shift}) {
    final spreads = <ReaderSpread>[];
    var i = 0;
    while (i < units.length) {
      final unit = units[i];
      final firstOfChapter = i == 0 || units[i - 1].chapter != unit.chapter;
      final chapter = unit.chapter;
      final canPair = chapter != null &&
          !unit.wide &&
          !(shift && firstOfChapter) &&
          i + 1 < units.length &&
          units[i + 1].chapter == chapter &&
          !units[i + 1].wide;
      if (!canPair) {
        spreads.add(ReaderSpread([unit.index]));
        i += 1;
      } else {
        spreads.add(ReaderSpread([unit.index, units[i + 1].index]));
        i += 2;
      }
    }
    return spreads;
  }

  /// [spreads] with every single wide page ([isWide] by its page index) cut into two, first half then second.
  static List<ReaderSpread> splitWide(List<ReaderSpread> spreads, bool Function(int page) isWide) => [
        for (final spread in spreads)
          if (spread.pages.length == 1 && spread.half == 0 && isWide(spread.first)) ...[
            ReaderSpread(spread.pages, half: 1),
            ReaderSpread(spread.pages, half: 2),
          ] else
            spread,
      ];

  static List<ReaderSpread> single(int count) => [for (var i = 0; i < count; i++) ReaderSpread([i])];

  /// The spread that holds [page], or null.
  static int? indexOf(int page, List<ReaderSpread> spreads) {
    for (var i = 0; i < spreads.length; i++) {
      if (spreads[i].contains(page)) return i;
    }
    return null;
  }
}
