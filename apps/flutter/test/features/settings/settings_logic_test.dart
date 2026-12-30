import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/settings/library_sections.dart';
import 'package:yorin/features/settings/settings_format.dart';
import 'package:yorin/features/settings/updater/update_rules.dart';

void main() {
  test('formattedSize uses 1000-based units', () {
    expect(formattedSize(500), '500 bytes');
    expect(formattedSize(12400000), '12.4 MB');
    expect(formattedSize(2000000000), '2 GB');
  });

  test('libraryIntervalTitle', () {
    expect(libraryIntervalTitle(0), 'Manual');
    expect(libraryIntervalTitle(24), 'Daily');
    expect(libraryIntervalTitle(6), 'Every 6 hours');
  });

  test('update tags give builds and versions', () {
    expect(UpdateRules.tag('0.22.20', 87), 'v0.22.20-87');
    expect(UpdateRules.build('v0.22.20-87'), 87);
    expect(UpdateRules.marketingVersion('v0.22.20-87'), '0.22.20');
    expect(UpdateRules.build('nightly-20261209'), 26120901);
    expect(UpdateRules.isNewer('v0.22.20-87', 86), isTrue);
    expect(UpdateRules.isNewer('v0.22.20-87', 87), isFalse);
    expect(UpdateRules.build('junk'), isNull);
  });

  test('parseOrder drops unknown names, keeps order and appends new sections', () {
    final order = LibrarySection.parseOrder('queue,nonsense,summary,queue', social: false);
    expect(order.take(2), [LibrarySection.queue, LibrarySection.summary]);
    expect(order.toSet().length, order.length);
    expect(order, isNot(contains(LibrarySection.league)));
    expect(LibrarySection.parseOrder('', social: true).first, LibrarySection.league);
  });
}
