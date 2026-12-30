import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/hosted/hosted_sources.dart';
import 'package:yorin/sources/hosted/server_hosted_sources.dart';
import 'package:yorin/sources/mihon/mihon_models.dart';

MihonInstalledExtension _ext(String pkg, {String? format, String? family}) => MihonInstalledExtension.fromJson({
      'pkgName': pkg,
      'name': pkg,
      'versionName': '1',
      'versionCode': 1,
      'libVersion': 1.4,
      'lang': 'en',
      'sources': const <Object?>[],
      'family': ?family,
      'format': ?format,
    });

void main() {
  test('only hosted, non-anime extensions are kept', () {
    final list = [_ext('a', format: 'kotatsu'), _ext('b'), _ext('c', format: 'shosetsu', family: 'anime')];
    expect(hostedOnly(list).map((e) => e.pkgName), ['a']);
  });

  test('an update is a different version of an installed entry', () {
    final entries = [
      HostedRepoEntry.fromJson({'id': 'x', 'pkg': 'shosetsu:x', 'name': 'X', 'version': '2', 'installed': true, 'installedVersion': '1'}),
      HostedRepoEntry.fromJson({'id': 'b', 'pkg': 'b', 'name': 'B', 'version': '1', 'installed': true, 'installedVersion': '1'}),
    ];
    expect(hostedUpdates([_ext('shosetsu:x', format: 'shosetsu'), _ext('b', format: 'ireader')], entries), {'shosetsu:x'});
  });

  test('an extension survives a save and load', () {
    final saved = _ext('a', format: 'kotatsu').toJson();
    final loaded = MihonInstalledExtension.fromJson(saved);
    expect(loaded.pkgName, 'a');
    expect(loaded.format, 'kotatsu');
  });
}
