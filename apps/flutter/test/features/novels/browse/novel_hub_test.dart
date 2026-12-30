import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/novels/browse/novel_hub.dart';
import 'package:yorin/sources/novel/novel_models.dart';

void main() {
  group('NovelLoadFailure.from', () {
    test('a browser check carries its address', () {
      final failure = NovelLoadFailure.from(
        const NovelRuntimeException(NovelFailure.challenge, 'Cloudflare', url: 'https://site.test/x'),
        site: 'https://fallback.test',
      );
      expect(failure.challenge, Uri.parse('https://site.test/x'));
      expect(failure.blocked, isNull);
    });

    test('falls back to the site when the error has no address', () {
      final failure = NovelLoadFailure.from(const NovelRuntimeException(NovelFailure.blocked, 'blocked'), site: 'https://fallback.test');
      expect(failure.blocked, Uri.parse('https://fallback.test'));
    });

    test('a plain error is just a message', () {
      final failure = NovelLoadFailure.from('boom');
      expect(failure.message, 'boom');
      expect(failure.challenge, isNull);
    });
  });
}
