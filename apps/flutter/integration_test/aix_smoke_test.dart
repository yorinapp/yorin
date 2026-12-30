// Aidoku on iOS through the real `yorin_aix` plugin (MangaKit's AixRuntime): reads the public Aidoku community list,
// installs one source, lists its popular titles, then removes it. Needs the network.
//
//   flutter run -t integration_test/aix_smoke_test.dart -d "Yorin Test"   (prints "All tests passed!")
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/runtime/aix/method_channel_aix_runtime.dart';

const _list = 'https://aidoku-community.github.io/sources/index.min.json';
const _candidates = ['en.mangapill', 'en.weebcentral', 'multi.mangadex'];

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  const runtime = MethodChannelAixRuntime();

  test('an Aidoku source installs and lists titles', () async {
    final entries = await runtime.fetchList(Uri.parse(_list));
    debugPrint('aix: list has ${entries.length} sources');
    expect(entries, isNotEmpty);
    Object? lastError;
    for (final id in _candidates) {
      final entry = entries.where((e) => e.info.id == id).firstOrNull;
      if (entry == null) continue;
      try {
        final installed = await runtime.install(entry);
        debugPrint('aix: installed ${installed.single.name} v${installed.single.version} (${installed.single.appId})');
        final source = (await runtime.loadInstalled()).firstWhere((s) => s.id == installed.single.appId);
        final page = await source.popular(1);
        debugPrint('aix: ${source.name} popular: ${page.mangas.length} titles, first "${page.mangas.firstOrNull?.title}"');
        expect(page.mangas, isNotEmpty);
        final chapters = await source.chapters(page.mangas.first);
        debugPrint('aix: "${page.mangas.first.title}" has ${chapters.length} chapters');
        await runtime.uninstall(entry.info.id);
        return;
      } catch (error) {
        debugPrint('aix: $id failed: $error');
        lastError = error;
        await runtime.uninstall(entry.info.id);
      }
    }
    fail('No candidate source worked: $lastError');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
