import 'package:flutter_test/flutter_test.dart';
import 'package:yorin_torrent/yorin_torrent.dart';

void main() {
  test('parses a hex magnet with name and trackers', () {
    final m = MagnetLink.tryParse(
      'magnet:?xt=urn:btih:ABCDEF0123456789ABCDEF0123456789ABCDEF01&dn=Some%20Show&tr=udp%3A%2F%2Ft.example%3A80',
    )!;
    expect(m.infoHash, 'abcdef0123456789abcdef0123456789abcdef01');
    expect(m.name, 'Some Show');
    expect(m.trackers, ['udp://t.example:80']);
  });

  test('converts a base32 hash to hex', () {
    final m = MagnetLink.tryParse('magnet:?xt=urn:btih:${'A' * 32}')!;
    expect(m.infoHash, '0' * 40);
  });

  test('rejects things that are not magnets', () {
    expect(MagnetLink.tryParse('https://example.com'), isNull);
    expect(MagnetLink.tryParse('magnet:?dn=x'), isNull);
    expect(MagnetLink.tryParse('magnet:?xt=urn:btih:short'), isNull);
  });
}
