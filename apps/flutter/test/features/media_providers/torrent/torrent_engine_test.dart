import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/media_providers/torrent/torrent_engine.dart';

void main() {
  test('a missing library gives no FFI engine', () {
    expect(FfiTorrentEngine.tryOpen(libraryName: 'libdoes_not_exist_yorin.so'), isNull);
  });

  test('the unavailable engine fails starts plainly and reads empty', () async {
    const engine = UnavailableTorrentEngine();
    expect(engine.isAvailable, isFalse);
    await expectLater(engine.open(infoHash: 'a' * 40), throwsA(isA<TorrentEngineException>()));
    expect(await engine.cacheBytes(), 0);
    expect(await engine.status(1), isNull);
  });
}
