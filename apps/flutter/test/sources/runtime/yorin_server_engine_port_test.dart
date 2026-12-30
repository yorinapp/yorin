// Native `YorinServerEnginePortTests`: the engine on this iPhone has a port per app.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/runtime/yorin_server/yorin_server_rules.dart';

void main() {
  test('loopback engine addresses', () {
    for (var port = 46104; port <= 46107; port++) {
      expect(YorinServerEnginePort.isEngineLoopback('http://127.0.0.1:$port'), isTrue);
    }
    expect(YorinServerEnginePort.isEngineLoopback('http://localhost:46105/x'), isTrue);
    expect(YorinServerEnginePort.isEngineLoopback('http://192.168.1.5:4610'), isFalse);
    expect(YorinServerEnginePort.isEngineLoopback('http://192.168.1.5:46104'), isFalse);
    expect(YorinServerEnginePort.isEngineLoopback('http://127.0.0.1:4610'), isFalse);
    expect(YorinServerEnginePort.isEngineLoopback('http://127.0.0.1:46108'), isFalse);
  });

  test('retarget moves and is idempotent', () {
    const current = 'http://127.0.0.1:46106';
    expect(YorinServerEnginePort.retarget('http://127.0.0.1:46104', current), current);
    expect(YorinServerEnginePort.retarget(current, current), isNull);
    expect(YorinServerEnginePort.retarget('http://192.168.1.5:4610', current), isNull);
    expect(
      YorinServerEnginePort.retarget('http://127.0.0.1:46104/tok/x/manifest.json', current),
      'http://127.0.0.1:46106/tok/x/manifest.json',
    );
  });

  test('add-ons move with the server id', () {
    final old = YorinServerRules.serverId('http://127.0.0.1:46104');
    final next = YorinServerRules.serverId('http://127.0.0.1:46106');
    final map = {'${YorinServerRules.addonKeyScheme}$old/Foo': 'row1', 'other': 'row2'};
    final out = YorinServerEnginePort.rekeyAddons(map, from: old, to: next);
    expect(out, {'${YorinServerRules.addonKeyScheme}$next/Foo': 'row1', 'other': 'row2'});
    expect(YorinServerEnginePort.rekeyAddons(out, from: old, to: next), out);
  });

  test('each app has its own port', () {
    expect(YorinServerEnginePort.forBundle('app.yorin.ios'), 46104);
    expect(YorinServerEnginePort.forBundle('app.yorin.ios.friends'), 46105);
    expect(YorinServerEnginePort.forBundle('app.yorin.ios.dev.x'), 46106);
    expect(YorinServerEnginePort.forBundle('app.yorin.ios.nightly'), 46107);
  });
}
