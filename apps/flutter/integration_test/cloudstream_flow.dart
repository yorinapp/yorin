// A Yorin server's CloudStream extension used end to end in the real app, on screen (by hand, needs a running server
// with a CloudStream extension installed):
//
//   flutter run -t integration_test/cloudstream_flow.dart -d "Yorin Test" \
//     --dart-define=CS_LINK='yorin://server?url=...&token=...&id=...' [--dart-define=CS_QUERY=...] [--dart-define=CS_TITLE=...]
//
// Connects the server (its extensions become add-ons), searches Movies & TV, opens the title, lists its streams and
// starts one. Each step prints a `[cs-flow]` line; take screenshots between them.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' show LiveWidgetController, find, Finder;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yorin/app/app.dart';
import 'package:yorin/app/bootstrap.dart';
import 'package:yorin/app/router.dart';
import 'package:yorin/features/servers/yorin_server_hub.dart';
import 'package:yorin/features/stremio/data/stremio_hub.dart';
import 'package:yorin/sources/runtime/yorin_server/yorin_server_rules.dart';

const _link = String.fromEnvironment('CS_LINK');
const _query = String.fromEnvironment('CS_QUERY', defaultValue: 'ultrawide big buck bunnies');
const _title = String.fromEnvironment('CS_TITLE', defaultValue: 'ultrawide Big Buck Bunnies');

void _log(String text) => debugPrint('[cs-flow] $text');

Future<void> _wait(int seconds) => Future<void>.delayed(Duration(seconds: seconds));

Future<bool> _waitFor(Finder finder, {int seconds = 30}) async {
  for (var i = 0; i < seconds * 2; i++) {
    if (finder.evaluate().isNotEmpty) return true;
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  return false;
}

void _texts(String label) {
  final texts = <String>{
    for (final e in find.byType(Text).evaluate())
      if ((e.widget as Text).data case final String t when t.trim().isNotEmpty) t.trim(),
  };
  _log('$label texts: ${texts.take(80).join(' | ')}');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('yorin_debug_seed', 'media');
  final result = await bootstrap();
  final container = ProviderContainer(overrides: result.overrides);
  runApp(UncontrolledProviderScope(container: container, child: const YorinApp()));
  await _wait(6);
  final controller = LiveWidgetController(WidgetsBinding.instance);

  final pairing = YorinServerRules.parsePairing(_link);
  if (pairing is! PairingAddress || pairing.token == null) {
    _log('FAIL no usable CS_LINK');
    return;
  }
  final record = await container
      .read(yorinServerHubProvider.notifier)
      .connect(baseUrl: pairing.baseUrl, token: pairing.token!, remoteId: pairing.remoteId);
  final cs = [
    for (final a in container.read(stremioHubProvider).addons)
      if (a.manifest.id.startsWith('app.yorin.cloudstream.')) '${a.name} (${a.key})',
  ];
  _log('1 connected ${record.name}: engines ${record.engines}, add-ons ${record.addons.length}, CloudStream add-ons $cs');

  container.read(routerProvider).go('/search?q=${Uri.encodeQueryComponent(_query)}');
  await _wait(3);
  final moviesChip = find.text('Movies & TV');
  if (moviesChip.evaluate().isNotEmpty) await controller.tap(moviesChip.last);
  final hit = find.text(_title);
  var found = await _waitFor(hit, seconds: 45);
  // The results are a lazy horizontal row: an add-on that answers later is further along it, so drag it into view.
  final card = find.textContaining('Big Buck');
  for (var i = 0; i < 8 && !found && card.evaluate().isNotEmpty; i++) {
    await controller.drag(find.ancestor(of: card.first, matching: find.byType(Scrollable)).first, const Offset(-300, 0));
    await _wait(1);
    found = hit.evaluate().isNotEmpty;
  }
  _texts('2 search');
  _log('2 search "$_query": ${found ? 'found' : 'NOT found'} "$_title"');
  if (!found) return;
  await _wait(3);
  await controller.tap(hit.first);
  await _wait(10);
  _texts('3 title');

  for (final label in ['Play', 'Resume', 'Watch', 'Where to watch', 'Streams', 'Sources']) {
    final button = find.textContaining(RegExp('^$label'));
    if (button.evaluate().isNotEmpty) {
      _log('3 tapping "$label"');
      await controller.tap(button.first);
      break;
    }
  }
  await _wait(10);
  _texts('4 streams');
  final stream = find.textContaining('360p');
  if (await _waitFor(stream, seconds: 20)) {
    await controller.tap(stream.first);
    _log('4 tapped a stream');
  }
  await _wait(15);
  _texts('5 player');
  _log('done');
}
