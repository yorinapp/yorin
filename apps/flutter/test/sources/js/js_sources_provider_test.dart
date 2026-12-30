import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/js/js_sources_provider.dart';
import 'package:yorin/sources/manga_source.dart';

import 'js_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('jsSourcesProvider lists the sources of extensions installed on disk', () async {
    final root = await Directory.systemTemp.createTemp('js-provider');
    addTearDown(() => root.delete(recursive: true));
    final folder = Directory('${root.path}/js-extensions/en.testsource')..createSync(recursive: true);
    File('${jsFixtures.path}/en.testsource/extension.js').copySync('${folder.path}/extension.js');
    final entry = (jsonDecode(File('${jsFixtures.path}/index.json').readAsStringSync()) as List).single;
    File('${folder.path}/extension.json')
        .writeAsStringSync(jsonEncode({'info': entry, 'repository': 'https://repo.test/index.json'}));

    final container = ProviderContainer(
      overrides: [jsStorageDirectoryProvider.overrideWith((ref) async => root)],
    );
    addTearDown(container.dispose);
    final subscription = container.listen(jsSourcesProvider, (_, _) {});
    addTearDown(subscription.close);

    expect(container.read(jsSourcesProvider), isEmpty);
    await container.read(jsExtensionsProvider.future);
    await pumpEventQueue();
    final sources = container.read(jsSourcesProvider);
    expect(sources.single.id, 2128163661150998060);
    expect(sources.single.kind, SourceKind.js);
    expect(sources.single.headers['User-Agent'], isNotEmpty);
  });
}
